"""Opt-in cross-process test with the installed Codex and a disposable thread."""

from __future__ import annotations

import asyncio
import json
import os
import sys
import tempfile
import uuid
from contextlib import asynccontextmanager
from pathlib import Path

import pytest
from openai_codex import AsyncCodex, CodexConfig

from connector.runtimes.codex.sdk.client import CodexSdkClient


class _AppServer:
    def __init__(self, process):
        self.process = process
        self.request_id = 0

    async def receive(self):
        line = await self.process.stdout.readline()
        assert line, "Codex app-server closed its output"
        return json.loads(line)

    async def request(self, method, params):
        self.request_id += 1
        self.process.stdin.write((json.dumps({
            "id": self.request_id, "method": method, "params": params,
        }) + "\n").encode())
        await self.process.stdin.drain()
        async with asyncio.timeout(30):
            while True:
                message = await self.receive()
                if message.get("id") == self.request_id:
                    assert "error" not in message, message
                    return message["result"]

    async def completed_turn(self):
        async with asyncio.timeout(90):
            while True:
                message = await self.receive()
                if message.get("method") == "turn/completed":
                    turn = message["params"]["turn"]
                    assert turn["status"] == "completed", turn
                    return turn["id"]


@asynccontextmanager
async def _server():
    process = await asyncio.create_subprocess_exec(
        os.environ["CODEX_NATIVE_QUEUE_TEST_BIN"], "app-server",
        stdin=asyncio.subprocess.PIPE, stdout=asyncio.subprocess.PIPE,
        stderr=asyncio.subprocess.DEVNULL,
    )
    client = _AppServer(process)
    try:
        await client.request("initialize", {
            "clientInfo": {"name": "aa_native_queue_test", "version": "1"},
            "capabilities": {"experimentalApi": True},
        })
        process.stdin.write(b'{"method":"initialized"}\n')
        await process.stdin.drain()
        yield client
    finally:
        if process.returncode is None:
            process.terminate()
            await process.wait()


@asynccontextmanager
async def _queue_sender(path):
    process = await asyncio.create_subprocess_exec(
        os.environ["CODEX_NATIVE_QUEUE_TEST_BIN"],
        "app-server", "--listen", f"unix://{path}",
        stdout=asyncio.subprocess.DEVNULL, stderr=asyncio.subprocess.DEVNULL,
    )
    try:
        async with asyncio.timeout(10):
            while not path.exists():
                assert process.returncode is None, "Queue app-server exited before listening"
                await asyncio.sleep(0.05)
        native = AsyncCodex(CodexConfig(
            client_name="aa_native_queue_sender", experimental_api=True,
            launch_args_override=(
                sys.executable, "-m", "connector.runtimes.codex.sdk.shared_transport", str(path),
            ),
        ))
        async with native:
            yield CodexSdkClient(native)
    finally:
        if process.returncode is None:
            process.terminate()
            await process.wait()


@pytest.mark.skipif(
    not os.environ.get("CODEX_NATIVE_QUEUE_TEST_BIN"),
    reason="Requires an explicit Codex executable with local credentials",
)
def test_private_owner_consumes_native_queue_across_processes():
    asyncio.run(_run())


async def _run():
    with tempfile.TemporaryDirectory(dir="/tmp", prefix="aa-queue-") as cwd:
        async with _server() as owner:
            result = await owner.request("thread/start", {"cwd": cwd})
            thread_id = result["thread"]["id"]
            read = {"threadId": thread_id, "includeTurns": True}
            message_id = str(uuid.uuid4())
            try:
                await owner.request("turn/start", {
                    "threadId": thread_id, "input": [{
                        "type": "text", "text": "Reply only READY. Do not use tools.",
                    }],
                })
                await owner.completed_turn()

                async with _queue_sender(Path(cwd) / "queue.sock") as sender:
                    receipt = await sender.enqueue_native_message(
                        thread_id, "Reply only QUEUE_OK. Do not use tools.", message_id,
                    )
                    assert receipt
                    print("Second process received a native queue receipt", flush=True)
                turn_id = await owner.completed_turn()
                print("Original process consumed the message and completed the turn", flush=True)

                async with _server() as reconnected:
                    other_view = await reconnected.request("thread/read", read)
                    owner_view = await owner.request("thread/read", read)
                    for view in (owner_view, other_view):
                        assert len(view["thread"]["turns"]) == 2
                        turn = view["thread"]["turns"][-1]
                        assert turn["id"] == turn_id
                        assert any(
                            item.get("type") == "agentMessage" and "QUEUE_OK" in item.get("text", "")
                            for item in turn["items"]
                        )
                    await owner.request("turn/start", {
                        "threadId": thread_id, "input": [{
                            "type": "text", "text": "Reply only STILL_READY. Do not use tools.",
                        }],
                    })
                    await owner.completed_turn()
                    assert len((await reconnected.request("thread/read", read))["thread"]["turns"]) == 3
            finally:
                await owner.request("thread/archive", {"threadId": thread_id})
