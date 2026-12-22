"""``anywhere-cli rpc``: a Connector controlled over its local Router.

The parent process reads one ready line from stdout, then talks to
``aa.local.v2.Control`` and ``aa.local.v2.Logs`` over MeshCall with the
``host`` key it carries. Closing stdin shuts the Connector, and with it the
Router, down; nothing else is ever written to stdout.
"""

from __future__ import annotations

import asyncio
import contextlib
import faulthandler
import json
import sys
import threading
import time
from pathlib import Path
from typing import Any

from connector.control import ConnectorController
from connector.core import runtime_owner
from connector.logging import install_rpc_log_sink, logger
from connector.mesh.control import ControlEvents, ControlService
from connector.mesh.hub import HOST_ROLE, LocalHub, set_local_hub
from connector.mesh.logs import LogsService, open_log_hub

READY_KIND = "connector.ready"
READY_VERSION = 1
MAIN_LOOP_HEARTBEAT_SECONDS = 2.0
MAIN_LOOP_STALL_SECONDS = 8.0


class MainLoopWatchdog:
    """Dump Python thread stacks when the Connector event loop stops making progress."""

    def __init__(
        self,
        *,
        stall_seconds: float = MAIN_LOOP_STALL_SECONDS,
        output: Any = None,
    ) -> None:
        self._stall_seconds = stall_seconds
        self._output = output if output is not None else sys.stderr
        self._condition = threading.Condition()
        self._last_beat = time.monotonic()
        self._last_dump_at: float | None = None
        self._stopped = False
        self._thread = threading.Thread(
            target=self._run,
            name="connector-loop-watchdog",
            daemon=True,
        )

    def start(self) -> None:
        with self._condition:
            self._last_beat = time.monotonic()
        self._thread.start()

    def beat(self) -> None:
        with self._condition:
            self._last_beat = time.monotonic()
            self._condition.notify_all()

    def stop(self) -> None:
        with self._condition:
            self._stopped = True
            self._condition.notify_all()
        if self._thread.is_alive() and threading.current_thread() is not self._thread:
            self._thread.join(timeout=1.0)

    def _run(self) -> None:
        while True:
            with self._condition:
                while not self._stopped:
                    now = time.monotonic()
                    silent_for = now - self._last_beat
                    if silent_for >= self._stall_seconds:
                        if (
                            self._last_dump_at is not None
                            and now - self._last_dump_at < self._stall_seconds
                        ):
                            self._condition.wait(
                                self._last_dump_at + self._stall_seconds - now
                            )
                            continue
                        self._last_dump_at = now
                        break
                    self._condition.wait(self._stall_seconds - silent_for)
                else:
                    return
            try:
                self._output.write(
                    f"Connector main loop stalled for {silent_for:.1f}s; "
                    "dumping Python thread stacks\n"
                )
                self._output.flush()
                faulthandler.dump_traceback(file=self._output, all_threads=True)
                self._output.flush()
            except (AttributeError, OSError, RuntimeError, ValueError):
                return


async def _watchdog_heartbeat(watchdog: MainLoopWatchdog) -> None:
    while True:
        watchdog.beat()
        await asyncio.sleep(MAIN_LOOP_HEARTBEAT_SECONDS)


async def mount_host_services(hub: LocalHub, *services: object) -> None:
    """Mount the DSH bridge with ``services`` in one go, then publish the bridge.

    MeshCall freezes its service list when serving starts, and mounting more
    later stops and restarts serving, which cancels the Desktop's Control/Logs
    streams. So the DSH Sync service is mounted up front, whether or not DSH is
    in use: whether DSH is installed, running or enabled is checked when it
    connects and when its runtime starts. A single mount leaves no state in which
    the Router serves without the bridge and refuses to add it. The rendezvous is
    published last, once the services it points to are served.
    """

    from connector.runtimes.dsh.bridge.host import host_for

    dsh_host = None
    bridge: tuple[object, ...] = ()
    try:
        dsh_host = host_for(hub)
        bridge = (dsh_host.service(),)
    except Exception as exc:  # noqa: BLE001 - DSH is optional; control/logs still start
        logger.warning(
            "DSH bridge could not be prepared error_type={} error={}",
            type(exc).__name__,
            exc,
        )
    await hub.mount(*bridge, *services)
    if dsh_host is not None and dsh_host.mounted:
        try:
            dsh_host.publish()
        except Exception as exc:  # noqa: BLE001 - DSH must not block the control plane
            # Starting the DSH runtime or probing for it publishes again.
            logger.warning(
                "DSH bridge rendezvous could not be published error_type={} error={}",
                type(exc).__name__,
                exc,
            )


def ready_message(hub: LocalHub) -> dict[str, Any]:
    return {"kind": READY_KIND, "version": READY_VERSION, **hub.descriptor(HOST_ROLE)}


async def wait_for_stdin_eof(stream: Any = None) -> None:
    """Resolve once the parent closes our stdin (or exits)."""
    loop = asyncio.get_running_loop()
    closed = loop.create_future()
    source = stream if stream is not None else sys.stdin.buffer

    def read() -> None:
        try:
            while source.read(65536):
                pass
        except (OSError, ValueError):
            pass
        def close() -> None:
            if not closed.done():
                closed.set_result(None)

        with contextlib.suppress(RuntimeError):  # the loop already closed during shutdown
            loop.call_soon_threadsafe(close)

    threading.Thread(target=read, name="connector-stdin-watch", daemon=True).start()
    await closed


async def serve_host(
    *,
    config_path: str | Path | None,
    debug: bool = False,
    stdin: Any = None,
    stdout: Any = None,
) -> None:
    loop = asyncio.get_running_loop()
    hub = LocalHub()
    watchdog = MainLoopWatchdog()
    watchdog.start()
    heartbeat_task = asyncio.create_task(_watchdog_heartbeat(watchdog))
    logs = None
    log_sink = None
    controller = None
    try:
        events = ControlEvents()
        logs = open_log_hub(runtime_owner.system_home() / ".agents-anywhere" / "logs")
        controller = ConnectorController(
            config_path=config_path,
            notifier=events.notify,
        )
        log_sink = install_rpc_log_sink(
            logs.notify,
            level="DEBUG" if debug else "INFO",
            remove_default_sink=True,
        )
        set_local_hub(hub)
        try:
            await hub.start()
            await mount_host_services(
                hub,
                ControlService(controller, events, loop),
                LogsService(logs),
            )
            output = stdout if stdout is not None else sys.stdout
            output.write(json.dumps(ready_message(hub)) + "\n")
            output.flush()
            await wait_for_stdin_eof(stdin)
        finally:
            set_local_hub(None)
            try:
                if controller is not None:
                    await controller.shutdown()
            finally:
                try:
                    await hub.stop()
                finally:
                    if log_sink is not None:
                        await log_sink.close()
                    if logs is not None:
                        logs.close()
    finally:
        heartbeat_task.cancel()
        with contextlib.suppress(asyncio.CancelledError):
            await heartbeat_task
        watchdog.stop()
