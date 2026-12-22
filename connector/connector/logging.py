from __future__ import annotations

import asyncio
import inspect
import json
import queue
import sys
import threading
import traceback
from collections.abc import Awaitable, Callable
from typing import Any

from loguru import logger

# Connector logging is queued so callers never wait for the durable journal or
# a slow RPC notifier.
RpcLogNotifier = Callable[[str, Any], Awaitable[None] | None]
DEFAULT_LOG_FORMAT = (
    "<green>{time:YYYY-MM-DD HH:mm:ss.SSS}</green> | "
    "<level>{level: <8}</level> | "
    "<cyan>{name}</cyan>:<cyan>{function}</cyan>:<cyan>{line}</cyan> - "
    "<level>{message}</level>"
)


def configure_connector_logging(*, debug: bool = False) -> None:
    level = "DEBUG" if debug else "INFO"
    logger.remove()
    logger.add(sys.stderr, level=level, format=DEFAULT_LOG_FORMAT, diagnose=False)


class RpcLogSink:
    def __init__(self, notifier: RpcLogNotifier) -> None:
        self.notifier = notifier
        self._sink_id: int | None = None
        self._queue: queue.SimpleQueue[Any] = queue.SimpleQueue()
        self._state_lock = threading.Lock()
        self._closed = False
        try:
            self._loop: asyncio.AbstractEventLoop | None = asyncio.get_running_loop()
        except RuntimeError:
            self._loop = None
        self._writer = threading.Thread(
            target=self._drain,
            name="connector-rpc-log",
            daemon=True,
        )

    def install(
        self,
        *,
        level: str = "INFO",
        remove_default_sink: bool = False,
    ) -> RpcLogSink:
        if remove_default_sink:
            logger.remove()
        self._sink_id = logger.add(self._write, level=level, format="{message}", diagnose=False,
                                   filter=lambda record: record["extra"].get("meshcall_service") != "aa.local.v2.Logs"
                                   and not record["message"].startswith("RPC call aa.local.v2.Logs."))
        self._writer.start()
        return self

    async def close(self) -> None:
        if self._sink_id is not None:
            logger.remove(self._sink_id)
            self._sink_id = None
        with self._state_lock:
            if not self._closed:
                self._closed = True
                self._queue.put(None)
        if self._writer.is_alive():
            await asyncio.to_thread(self._writer.join)

    def _write(self, message: Any) -> None:
        record = message.record
        payload = {
            "time": _clip(record["time"].isoformat(), 80),
            "level": _clip(record["level"].name, 20),
            "name": _clip(record["name"] or "", 200),
            "message": _clip(record["message"], 16000),
        }
        extra = {key.removeprefix("meshcall_"): value for key, value in record["extra"].items()
                 if key in {"meshcall_service", "meshcall_method", "meshcall_call_id"}}
        if extra:
            payload["details"] = _clip(json.dumps(extra, default=str), 16000)
        exception = record.get("exception")
        if exception is not None:
            payload["exception"] = _clip(_format_exception(exception), 16000)

        with self._state_lock:
            if not self._closed:
                self._queue.put(("connector/log", payload))

    def _drain(self) -> None:
        while True:
            item = self._queue.get()
            if item is None:
                return
            method, payload = item
            try:
                result = self.notifier(method, payload)
                if not inspect.isawaitable(result):
                    continue
                loop = self._loop
                if loop is not None and loop.is_running():
                    asyncio.run_coroutine_threadsafe(
                        _await_notifier_result(result),
                        loop,
                    ).result()
                else:
                    asyncio.run(result)
            except Exception:  # noqa: BLE001 - logger failure must not stop the sink
                # A logger must not report its own failure through Loguru.
                traceback.print_exc(file=sys.stderr)


async def _await_notifier_result(result: Awaitable[Any]) -> None:
    await result


def install_rpc_log_sink(
    notifier: RpcLogNotifier,
    *,
    level: str = "INFO",
    remove_default_sink: bool = False,
) -> RpcLogSink:
    return RpcLogSink(notifier).install(
        level=level,
        remove_default_sink=remove_default_sink,
    )


def _format_exception(exception: Any) -> str:
    """The traceback text, not the repr of Loguru's (type, value, traceback) record."""
    kind, value, trace = (getattr(exception, name, None) for name in ("type", "value", "traceback"))
    if kind is None and value is None:
        return str(exception)
    # Keep the end of a long chain: the frame that raised matters most.
    return "".join(traceback.format_exception(kind, value, trace))[-16000:]


def _clip(value: Any, limit: int) -> str:
    """Keep records inside the log service's field limits instead of dropping them."""
    text = str(value)
    return text if len(text) <= limit else text[: limit - 1] + "…"
