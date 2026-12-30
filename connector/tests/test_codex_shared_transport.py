from __future__ import annotations

import asyncio
import json
import socket
import sys
import tempfile
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import AsyncMock

import pytest

from connector.runtimes.codex.runtime import CodexRuntime
from connector.runtimes.codex.sdk import client as sdk_client
from connector.runtimes.codex.sdk.client import (
    CodexSdkClient,
    codex_thread_resume_params,
)
from connector.runtimes.codex.sdk.runtime_client import CodexResumeThreadRequest
from connector.runtimes.codex.sdk.shared_transport import shared_control_socket


@pytest.mark.skipif(sys.platform == "win32", reason="Unix control socket")
def test_shared_socket_requires_enabled_ipc_and_no_private_configuration():
    # macOS limits Unix socket paths to 104 bytes; pytest's base path is longer.
    with tempfile.TemporaryDirectory(dir="/tmp", prefix="aa-") as directory:
        path = Path(directory) / "app-server-control" / "app-server-control.sock"
        path.parent.mkdir()
        with socket.socket(socket.AF_UNIX) as listener:
            listener.bind(str(path))
            assert shared_control_socket(
                directory, ipc_enabled=True, private_runtime=False
            ) == path
            assert shared_control_socket(
                directory, ipc_enabled=False, private_runtime=False
            ) is None
            assert shared_control_socket(
                directory, ipc_enabled=True, private_runtime=True
            ) is None
        path.unlink()
        path.touch()
        assert shared_control_socket(
            directory, ipc_enabled=True, private_runtime=False
        ) is None


def test_shared_client_uses_daemon_when_no_ipc_owner_is_attached():
    native = SimpleNamespace(
        config=SimpleNamespace(
            launch_args_override=(
                sys.executable, "-m",
                "connector.runtimes.codex.sdk.shared_transport",
                "/tmp/control.sock",
            )
        )
    )
    client = CodexSdkClient(SimpleNamespace(_client=SimpleNamespace(_sync=native)))
    assert client.uses_shared_app_server
    runtime = SimpleNamespace(client=client, _ipc_attached_thread=lambda *_: None)
    route = asyncio.run(CodexRuntime._ipc_route_for_write(runtime, "session", "thread"))
    assert route.kind == "local"


def test_private_client_still_uses_legacy_routing():
    assert not CodexSdkClient(SimpleNamespace()).uses_shared_app_server


def test_shared_client_starts_existing_desktop_ipc_services():
    ipc = SimpleNamespace(start=AsyncMock())
    service = SimpleNamespace(start=AsyncMock())
    runtime = SimpleNamespace(
        ipc_enabled=True,
        config=SimpleNamespace(values={"codexHome": "/unused"}),
        client=SimpleNamespace(uses_shared_app_server=True),
        ipc=ipc,
        ipc_service=service,
        ipc_owner=SimpleNamespace(attach=lambda: None),
    )
    asyncio.run(CodexRuntime._start_ipc(runtime))
    ipc.start.assert_awaited_once()
    service.start.assert_awaited_once()


def test_resume_does_not_hydrate_the_entire_history():
    params = codex_thread_resume_params(CodexResumeThreadRequest(thread_id="thread"))
    assert params.model_dump(by_alias=True)["excludeTurns"] is True


def test_shared_writer_conflict_rejects_when_ipc_is_unavailable():
    runtime = SimpleNamespace(
        client=SimpleNamespace(uses_shared_app_server=True),
        _ipc_controller=lambda: None,
        ipc_service=None,
    )
    route = asyncio.run(CodexRuntime._recover_after_writer_conflict(
        runtime, session_id="session", external_session_id="thread"
    ))
    assert route.kind == "blocked"
    assert route.code == "codex_ipc_owner_unreachable"
    result = CodexRuntime._ipc_blocked_operation(route, "thread")
    assert not result.ok
    assert result.result["executionState"] == "rejected"


@pytest.mark.skipif(sys.platform == "win32", reason="Unix control socket")
def test_large_local_response_does_not_disconnect_other_requests():
    from websockets.asyncio.server import unix_serve

    async def run():
        with tempfile.TemporaryDirectory(dir="/tmp", prefix="aa-size-") as directory:
            path = str(Path(directory) / "control.sock")

            async def respond(connection):
                async for message in connection:
                    request = json.loads(message)
                    payload = "x" * (65 * 1024 * 1024) if request["id"] == 1 else "ok"
                    await connection.send(json.dumps({"id": request["id"], "result": payload}))

            async with unix_serve(respond, path):
                bridge = await asyncio.create_subprocess_exec(
                    sys.executable, "-m", "connector.runtimes.codex.sdk.shared_transport", path,
                    stdin=asyncio.subprocess.PIPE,
                    stdout=asyncio.subprocess.PIPE,
                    stderr=asyncio.subprocess.PIPE,
                    limit=70 * 1024 * 1024,
                )
                try:
                    for request_id in (1, 2):
                        bridge.stdin.write((json.dumps({"id": request_id}) + "\n").encode())
                        await bridge.stdin.drain()
                        line = await asyncio.wait_for(bridge.stdout.readline(), 30)
                        response = json.loads(line)
                        assert response["id"] == request_id
                        assert len(response["result"]) == (
                            65 * 1024 * 1024 if request_id == 1 else 2
                        )
                finally:
                    bridge.terminate()
                    await bridge.wait()

    asyncio.run(run())


def test_recovery_keeps_the_original_transport_configuration(monkeypatch):
    configurations = []

    def async_codex(configuration):
        configurations.append(configuration)
        return SimpleNamespace()

    configuration = object()
    sdk = SimpleNamespace(AsyncCodex=async_codex)
    monkeypatch.setattr(sdk_client, "_load_codex_sdk", lambda: sdk)
    monkeypatch.setattr(sdk_client, "_sdk_config", lambda *args: configuration)
    adapter = sdk_client.sdk_client_from_config(
        SimpleNamespace(values={})
    )
    monkeypatch.setattr(
        sdk_client, "_sdk_config",
        lambda *args: pytest.fail("Recovery must not rediscover the transport"),
    )
    adapter._client_factory()
    assert configurations == [configuration, configuration]
