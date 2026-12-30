"""Opt-in real Codex test: CODEX_SHARED_TEST_BIN=/path/to/codex pytest -s ..."""

from __future__ import annotations

import asyncio
import json
import os
import sys
import tempfile
from pathlib import Path

import pytest
from websockets.asyncio.client import unix_connect


@pytest.mark.skipif(
    not os.environ.get("CODEX_SHARED_TEST_BIN") or sys.platform == "win32",
    reason="Requires an explicit real Codex binary and local credentials",
)
def test_real_two_clients_share_one_thread_and_bridge_shutdown_is_safe():
    asyncio.run(_run())


async def _run():
    with tempfile.TemporaryDirectory(dir="/tmp", prefix="aa-live-") as directory:
        path = Path(directory) / "control.sock"
        server = await asyncio.create_subprocess_exec(
            os.environ["CODEX_SHARED_TEST_BIN"],
            "app-server", "--listen", f"unix://{path}",
            stdout=asyncio.subprocess.DEVNULL,
            stderr=asyncio.subprocess.DEVNULL,
        )
        bridge = None
        thread_id = None
        try:
            for _ in range(200):
                if path.exists():
                    break
                if server.returncode is not None:
                    raise RuntimeError("Test app-server exited before listening")
                await asyncio.sleep(0.05)
            async with unix_connect(
                str(path), uri="ws://localhost/rpc", max_size=None
            ) as desktop:
                async def request(request_id, method, params):
                    await desktop.send(json.dumps({
                        "id": request_id, "method": method, "params": params,
                    }))
                    while True:
                        message = json.loads(
                            await asyncio.wait_for(desktop.recv(), 30)
                        )
                        if message.get("id") == request_id:
                            assert "error" not in message, message
                            return message["result"]

                initialize = {
                    "clientInfo": {"name": "aa_shared_test", "version": "1"},
                    "capabilities": {"experimentalApi": True},
                }
                await request(1, "initialize", initialize)
                result = await request(2, "thread/start", {
                    "cwd": directory, "approvalPolicy": "never",
                })
                thread_id = result["thread"]["id"]
                await request(6, "turn/start", {
                    "threadId": thread_id,
                    "input": [{
                        "type": "text",
                        "text": "Reply only READY. Do not use tools or change files.",
                    }],
                })
                async with asyncio.timeout(120):
                    while True:
                        message = json.loads(await desktop.recv())
                        if message.get("method") == "turn/completed":
                            assert message["params"]["turn"]["status"] == "completed", message
                            break
                async def open_bridge():
                    return await asyncio.create_subprocess_exec(
                        sys.executable, "-m",
                        "connector.runtimes.codex.sdk.shared_transport", str(path),
                        stdin=asyncio.subprocess.PIPE,
                        stdout=asyncio.subprocess.PIPE,
                        stderr=asyncio.subprocess.PIPE,
                    )

                bridge = await open_bridge()

                async def bridge_request(request_id, method, params):
                    bridge.stdin.write((json.dumps({
                        "id": request_id, "method": method, "params": params,
                    }) + "\n").encode())
                    await bridge.stdin.drain()
                    while True:
                        line = await asyncio.wait_for(
                            bridge.stdout.readline(), 30
                        )
                        assert line, "Bridge closed before response"
                        message = json.loads(line)
                        if message.get("id") == request_id:
                            assert "error" not in message, message
                            return message["result"]

                await bridge_request(1, "initialize", initialize)
                result = await bridge_request(2, "thread/resume", {
                    "threadId": thread_id,
                })
                assert result["thread"]["id"] == thread_id
                print("Two clients resumed the same thread without writer conflict")
                result = await bridge_request(3, "turn/start", {
                    "threadId": thread_id,
                    "input": [{
                        "type": "text",
                        "text": "Reply only OK. Do not use tools or change files.",
                    }],
                })
                turn_id = result["turn"]["id"]
                async with asyncio.timeout(120):
                    while True:
                        message = json.loads(await bridge.stdout.readline())
                        if (
                            message.get("method") == "turn/completed"
                            and message["params"]["turn"]["id"] == turn_id
                        ):
                            assert message["params"]["turn"]["status"] == "completed", message
                            break
                print("Second client sent a real turn and received completion")
                result = await request(3, "thread/read", {
                    "threadId": thread_id, "includeTurns": True,
                })
                assert any(
                    turn["id"] == turn_id
                    for turn in result["thread"]["turns"]
                )
                print("First client sees the second client's turn")
                bridge.terminate()
                await bridge.wait()
                bridge = None
                bridge = await open_bridge()
                await bridge_request(1, "initialize", initialize)
                result = await bridge_request(2, "thread/resume", {
                    "threadId": thread_id, "excludeTurns": True,
                })
                assert result["thread"]["id"] == thread_id
                result = await request(4, "thread/read", {
                    "threadId": thread_id, "includeTurns": True,
                })
                assert len(result["thread"]["turns"]) == 2
                assert sum(turn["id"] == turn_id for turn in result["thread"]["turns"]) == 1
                result = await request(7, "turn/start", {
                    "threadId": thread_id,
                    "input": [{
                        "type": "text",
                        "text": "Reply only STILL READY. Do not use tools or change files.",
                    }],
                })
                desktop_turn_id = result["turn"]["id"]
                async with asyncio.timeout(120):
                    while True:
                        message = json.loads(await desktop.recv())
                        if (
                            message.get("method") == "turn/completed"
                            and message["params"]["turn"]["id"] == desktop_turn_id
                        ):
                            assert message["params"]["turn"]["status"] == "completed", message
                            break
                result = await bridge_request(4, "thread/read", {
                    "threadId": thread_id, "includeTurns": True,
                })
                assert len(result["thread"]["turns"]) == 3
                assert result["thread"]["turns"][-1]["id"] == desktop_turn_id
                print("Bridge reconnect preserved one turn; the first client could write again")
                await request(5, "thread/archive", {"threadId": thread_id})
        finally:
            if bridge is not None and bridge.returncode is None:
                bridge.terminate()
                await bridge.wait()
            if server.returncode is None:
                server.terminate()
                await server.wait()
