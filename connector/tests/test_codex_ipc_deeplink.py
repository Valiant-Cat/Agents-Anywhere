"""Deep-link handoff: let the running Codex desktop app own a locked thread."""

from __future__ import annotations

import asyncio
import sys
from dataclasses import replace
from types import SimpleNamespace
from unittest.mock import AsyncMock

import pytest

from connector.logging import logger
from connector.runtime_protocol import RuntimeConfig, RuntimeOperationResult
from connector.runtime_protocol.host import RuntimeHostClient
from connector.runtimes.codex.ipc import (
    CodexIpcOwnerService,
    FollowedThread,
    IpcResponse,
)
from connector.runtimes.codex.ipc import deeplink as ipc_deeplink
from connector.runtimes.codex.runtime import CodexRuntime
from connector.runtimes.codex.sdk.runtime_client import CodexWriterConflict

pytestmark = pytest.mark.skipif(
    sys.platform == "win32", reason="Codex IPC uses Unix sockets"
)

THREAD = "01a12056-2619-7a80-be32-5d90a4721073"


# -- pure helpers ----------------------------------------------------------------


def test_thread_deeplink_accepts_only_thread_ids() -> None:
    assert ipc_deeplink.thread_deeplink(THREAD.upper()) == f"codex://threads/{THREAD}"
    for bad in ("", "thread_1", "../x", f"{THREAD}?ephemeral", "01a12056-2619-7a80"):
        with pytest.raises(ValueError):
            ipc_deeplink.thread_deeplink(bad)


def test_opener_command_per_platform() -> None:
    url = f"codex://threads/{THREAD}"
    assert ipc_deeplink.opener_command(url, "darwin") == ("open", "-g", url)
    assert ipc_deeplink.opener_command(url, "linux") == ("xdg-open", url)
    assert ipc_deeplink.opener_command(url, "win32") is None
    assert ipc_deeplink.deeplink_supported("darwin")
    assert not ipc_deeplink.deeplink_supported("freebsd")


def test_desktop_process_listed_matches_main_process_only() -> None:
    markers = ipc_deeplink.DESKTOP_PROCESS_MARKERS["darwin"]
    listing = (
        "/Applications/ChatGPT.app/Contents/Frameworks/Codex Framework.framework/Helpers/Codex (Renderer)\n"
        "/Applications/ChatGPT.app/Contents/Resources/cua_node/bin/node"
    )
    assert not ipc_deeplink.desktop_process_listed(listing, markers)
    assert ipc_deeplink.desktop_process_listed(
        listing + "\n/Applications/ChatGPT.app/Contents/MacOS/ChatGPT\n", markers
    )


# -- runtime fakes ---------------------------------------------------------------


class _Host(RuntimeHostClient):
    @property
    def connector_id(self) -> str:
        return "conn_test"

    async def session_state_update(self, *a, **k):
        pass

    async def session_capabilities_update(self, c):
        pass


class _Follower:
    """Replays scripted statuses: the owner only appears after the deeplink."""

    def __init__(self, statuses: list[str]) -> None:
        self.statuses = statuses
        self.thread: FollowedThread | None = None
        self.follow_calls: list[int | None] = []

    def get(self, thread_id: str) -> FollowedThread | None:
        return self.thread if self.thread is not None and thread_id == self.thread.thread_id else None

    async def follow(self, thread_id: str, *, discovery_timeout_ms: int | None = None) -> FollowedThread:
        self.follow_calls.append(discovery_timeout_ms)
        status = self.statuses.pop(0) if self.statuses else "following"
        if status == "following":
            self.thread = FollowedThread(thread_id=thread_id, status="following", owner_client_id="desktop-1", revision=1, state={"cwd": "/w", "currentPermissions": {}})
        else:
            self.thread = FollowedThread(thread_id=thread_id, status=status, error="no-client-found")  # type: ignore[arg-type]
        return self.thread


class _LateSnapshotFollower(_Follower):
    """An owner that answers discovery first and sends its snapshot afterwards."""

    def __init__(self, statuses: list[str], *, snapshot: bool = True) -> None:
        super().__init__(statuses)
        self.snapshot = snapshot
        self.state_waits: list[float] = []
        self.resync_calls: list[str] = []

    async def follow(self, thread_id: str, *, discovery_timeout_ms: int | None = None) -> FollowedThread:
        thread = await super().follow(thread_id, discovery_timeout_ms=discovery_timeout_ms)
        self.thread = replace(thread, state=None)
        return self.thread

    async def wait_until_state(self, thread_id: str, *, timeout: float) -> FollowedThread | None:
        self.state_waits.append(timeout)
        if self.thread is None or not self.snapshot:
            return None
        self.thread = replace(self.thread, state={"cwd": "/w", "currentPermissions": {}})
        return self.thread

    async def resync(self, thread_id: str) -> None:
        self.resync_calls.append(thread_id)


class _Service:
    def __init__(self, follower: _Follower, held: bool = True) -> None:
        self.follower = follower
        self.held = held

    async def start(self) -> None: ...

    async def stop(self) -> None: ...

    def thread_is_held(self, thread_id: str) -> bool:
        return self.held


class _Client:
    client_id = "self"
    initialized = True

    def __init__(self) -> None:
        self.calls: list[str] = []

    async def request(self, method, params, *, target_client_id=None, host_id=None, timeout_ms=None):
        self.calls.append(method)
        return IpcResponse(request_id="r", result_type="success", method=method, handled_by_client_id=target_client_id, result={"result": {"turn": {"id": "t"}}})

    async def start(self) -> None: ...

    async def stop(self) -> None: ...


class _Desktop:
    """Stands in for the OS: records deeplinks and reports whether the app runs."""

    def __init__(self, running: bool | None = True, opens: bool = True) -> None:
        self.running = running
        self.opens = opens
        self.opened: list[str] = []

    def install(self, monkeypatch: pytest.MonkeyPatch) -> None:
        async def open_deeplink(url: str, *, timeout: float = 5.0) -> bool:
            self.opened.append(url)
            return self.opens

        async def desktop_app_running(*, timeout: float = 5.0) -> bool | None:
            return self.running

        monkeypatch.setattr(ipc_deeplink, "open_deeplink", open_deeplink)
        monkeypatch.setattr(ipc_deeplink, "desktop_app_running", desktop_app_running)
        monkeypatch.setattr(ipc_deeplink, "deeplink_supported", lambda platform=None: True)


def _runtime(follower: _Follower, client: _Client, *, held: bool = True, **kwargs) -> CodexRuntime:
    return CodexRuntime(
        config=RuntimeConfig(runtime="codex", revision=3, values={"codexHome": "/x"}),
        host=_Host(),
        client=None,
        ipc=client,  # type: ignore[arg-type]
        ipc_service=_Service(follower, held=held),  # type: ignore[arg-type]
        **kwargs,
    )


# -- automatic handoff before writing ----------------------------------------------


@pytest.mark.parametrize("ipc_error", [None, "request-timeout"])
def test_shared_daemon_rejection_routes_to_private_desktop_owner_once(monkeypatch, ipc_error):
    desktop = _Desktop()
    desktop.install(monkeypatch)

    async def run():
        follower = _Follower(["no_owner", "following"])
        ipc = _Client()
        if ipc_error:
            ipc.request = AsyncMock(return_value=IpcResponse(
                request_id="r", result_type="error", error=ipc_error,
            ))
        runtime = _runtime(follower, ipc, safe_ipc_write_routing=True)
        runtime.client = SimpleNamespace(uses_shared_app_server=True)
        sdk_write = AsyncMock(side_effect=CodexWriterConflict("another writer"))
        monkeypatch.setattr(type(runtime._turns), "start_turn", sdk_write)
        monkeypatch.setattr(
            "connector.runtimes.codex.ipc.control.START_TURN_CONFIRM_TIMEOUT", 0
        )
        result = await runtime.start_turn("sess_1", THREAD, "hi", client_message_id="mobile-id")

        sdk_write.assert_awaited_once()
        assert desktop.opened == [f"codex://threads/{THREAD}"]
        if ipc_error:
            assert result.result["executionState"] == "unknown"
            ipc.request.assert_awaited_once()
        else:
            assert result.ok and result.result["transport"] == "ipc"
            assert ipc.calls == ["thread-follower-start-turn"]
        route = await runtime._ipc_route_for_write("sess_1", THREAD)
        assert route.kind == "followed"

    asyncio.run(run())


def test_shared_daemon_rejection_does_not_retry_while_private_writer_is_unreachable(monkeypatch):
    desktop = _Desktop(running=False)
    desktop.install(monkeypatch)

    async def run():
        follower = _Follower(["no_owner"])
        ipc = _Client()
        runtime = _runtime(follower, ipc, safe_ipc_write_routing=True)
        runtime.client = SimpleNamespace(uses_shared_app_server=True)
        sdk_write = AsyncMock(side_effect=CodexWriterConflict("another writer"))
        monkeypatch.setattr(type(runtime._turns), "start_turn", sdk_write)
        result = await runtime.start_turn("sess_1", THREAD, "hi", client_message_id="mobile-id")

        sdk_write.assert_awaited_once()
        assert not result.ok and result.code == "codex_ipc_owner_unreachable"
        assert result.result["executionState"] == "rejected"
        assert ipc.calls == []
        assert desktop.opened == []

    asyncio.run(run())


@pytest.mark.parametrize("outcome", ["receipt", "lost", "unsupported"])
def test_native_queue_fallback_persists_delivery_across_restarts(monkeypatch, tmp_path, outcome):
    from connector.core.json_kv import JsonKeyValueStore

    _Desktop(running=False).install(monkeypatch)
    sdk_write = AsyncMock(side_effect=CodexWriterConflict("another writer"))
    enqueue = AsyncMock(
        return_value="native-receipt" if outcome == "receipt" else None,
        side_effect=TimeoutError if outcome == "lost" else None,
    )

    def build():
        runtime = _runtime(
            _Follower(["no_owner"]), _Client(), safe_ipc_write_routing=True,
            client_message_kv=JsonKeyValueStore(tmp_path / "kv.json"),
        )
        runtime.client = SimpleNamespace(
            uses_shared_app_server=True, enqueue_native_message=enqueue,
        )
        monkeypatch.setattr(type(runtime._turns), "start_turn", sdk_write)
        return runtime

    async def run():
        result = await build().start_turn("sess_1", THREAD, "hi", client_message_id="mobile-id")
        if outcome == "unsupported":
            assert result.result["executionState"] == "rejected"
        else:
            state = "accepted" if outcome == "receipt" else "unknown"
            assert result.result["executionState"] == state
            replay = await build().start_turn("sess_1", THREAD, "hi", client_message_id="mobile-id")
            assert replay == result
        sdk_write.assert_awaited_once()
        enqueue.assert_awaited_once_with(THREAD, "hi", "mobile-id")

    asyncio.run(run())


@pytest.mark.parametrize("content,selections", [
    ("/plan something", None),
    ("hi", {"model": "explicit-model"}),
    ("  ", None),
])
def test_native_queue_does_not_change_message_semantics(
    monkeypatch, tmp_path, content, selections,
):
    from connector.core.json_kv import JsonKeyValueStore

    _Desktop(running=False).install(monkeypatch)
    runtime = _runtime(
        _Follower(["no_owner"]), _Client(), safe_ipc_write_routing=True,
        client_message_kv=JsonKeyValueStore(tmp_path / "kv.json"),
    )
    enqueue = AsyncMock()
    runtime.client = SimpleNamespace(
        uses_shared_app_server=True, enqueue_native_message=enqueue,
    )
    monkeypatch.setattr(
        type(runtime._turns), "start_turn", AsyncMock(side_effect=CodexWriterConflict("held")),
    )
    result = asyncio.run(runtime.start_turn(
        "sess_1", THREAD, content, selections, client_message_id="mobile-id",
    ))
    assert result.result["executionState"] == "rejected"
    enqueue.assert_not_awaited()


@pytest.mark.parametrize("released", [False, True])
def test_shared_daemon_retries_disconnected_ipc_owner_only_after_unlock(monkeypatch, released):
    async def run():
        class VanishingOwner(_Follower):
            async def owner_unavailable(self, thread):
                self.thread = None
                runtime.ipc_service.held = not released

        ipc = _Client()
        ipc.request = AsyncMock(return_value=IpcResponse(
            request_id="gone", result_type="error", error="no-client-found",
        ))
        runtime = _runtime(VanishingOwner(["following"]), ipc, safe_ipc_write_routing=True)
        runtime.client = SimpleNamespace(uses_shared_app_server=True)
        sdk_write = AsyncMock(side_effect=[
            CodexWriterConflict("another writer"),
            RuntimeOperationResult(ok=True, result={"transport": "sdk"}),
        ])
        monkeypatch.setattr(type(runtime._turns), "start_turn", sdk_write)

        result = await runtime.start_turn("sess_1", THREAD, "hi", client_message_id="mobile-id")

        ipc.request.assert_awaited_once()
        assert sdk_write.await_count == (2 if released else 1)
        assert all(call.kwargs["client_message_id"] == "mobile-id" for call in sdk_write.await_args_list)
        assert result.ok == released
        if not released:
            assert result.code == "codex_ipc_no_client_found"

    asyncio.run(run())

def test_start_turn_hands_locked_ownerless_thread_to_desktop(monkeypatch: pytest.MonkeyPatch) -> None:
    desktop = _Desktop()
    desktop.install(monkeypatch)

    async def run() -> None:
        follower = _Follower(["unreachable", "following"])
        client = _Client()
        runtime = _runtime(follower, client)
        result = await runtime.start_turn("sess_1", THREAD, "hi")
        assert result.ok and result.result["transport"] == "ipc"
        assert desktop.opened == [f"codex://threads/{THREAD}"]
        assert follower.follow_calls == [3000, 3000]
        assert client.calls == ["thread-follower-start-turn"]

    asyncio.run(run())


@pytest.mark.parametrize("running", [False, None])
def test_no_handoff_when_desktop_app_is_absent_or_unknown(monkeypatch: pytest.MonkeyPatch, running: bool | None) -> None:
    desktop = _Desktop(running=running)
    desktop.install(monkeypatch)

    async def run() -> None:
        follower = _Follower(["no_owner", "following"])
        runtime = _runtime(follower, _Client())
        with pytest.raises(Exception):  # noqa: B017 - SDK path is unavailable without a client
            await runtime.start_turn("sess_1", THREAD, "hi")
        assert desktop.opened == []
        assert follower.follow_calls == [3000]

    asyncio.run(run())


def test_handoff_can_be_disabled_and_skips_unlocked_threads(monkeypatch: pytest.MonkeyPatch) -> None:
    desktop = _Desktop()
    desktop.install(monkeypatch)

    async def run() -> None:
        follower = _Follower(["no_owner", "following"])
        runtime = _runtime(follower, _Client(), ipc_deeplink_handoff=False)
        with pytest.raises(Exception):  # noqa: B017
            await runtime.start_turn("sess_1", THREAD, "hi")
        assert desktop.opened == [] and follower.follow_calls == [3000]

        follower2 = _Follower(["no_owner", "following"])
        runtime2 = _runtime(follower2, _Client(), held=False)
        with pytest.raises(Exception):  # noqa: B017
            await runtime2.start_turn("sess_2", THREAD, "hi")
        assert desktop.opened == [] and follower2.follow_calls == []

    asyncio.run(run())


def test_handoff_falls_back_to_sdk_when_owner_never_appears(monkeypatch: pytest.MonkeyPatch) -> None:
    desktop = _Desktop()
    desktop.install(monkeypatch)

    async def run() -> None:
        follower = _Follower(["unreachable"] * 10)
        runtime = _runtime(follower, _Client(), ipc_handoff_timeout_ms=150)
        with pytest.raises(Exception):  # noqa: B017
            await runtime.start_turn("sess_1", THREAD, "hi")
        assert len(desktop.opened) == 1
        assert follower.follow_calls[0] == 3000
        assert len(follower.follow_calls) >= 2

    asyncio.run(run())


def test_handoff_retries_until_desktop_registers_owner(monkeypatch: pytest.MonkeyPatch) -> None:
    desktop = _Desktop()
    desktop.install(monkeypatch)

    async def run() -> None:
        follower = _Follower(["no_owner", "no_owner", "following"])
        runtime = _runtime(follower, _Client())
        result = await runtime.start_turn("sess_1", THREAD, "hi")
        assert result.ok and result.result["transport"] == "ipc"
        assert desktop.opened == [f"codex://threads/{THREAD}"]
        assert len(follower.follow_calls) == 3

    asyncio.run(run())


@pytest.mark.parametrize(("is_router", "role"), [(True, "self"), (False, "external")])
def test_blocked_write_logs_router_role_and_discovery_error(
    monkeypatch: pytest.MonkeyPatch, is_router: bool, role: str
) -> None:
    _Desktop(running=False).install(monkeypatch)
    messages: list[str] = []

    async def run() -> None:
        client = _Client()
        client.is_router = is_router  # type: ignore[attr-defined]
        runtime = _runtime(_Follower(["no_owner"]), client, safe_ipc_write_routing=True)
        result = await runtime.start_turn("sess_1", THREAD, "hi")
        assert not result.ok and result.code == "codex_ipc_owner_unreachable"

    sink = logger.add(lambda message: messages.append(message.record["message"]), level="WARNING")
    try:
        asyncio.run(run())
    finally:
        logger.remove(sink)
    blocked = [message for message in messages if message.startswith("codex ipc write route blocked")]
    assert len(blocked) == 1
    assert f"ipc_router={role}" in blocked[0]
    assert "detail=no-client-found" in blocked[0]


def test_safe_write_route_hands_locked_ownerless_thread_to_desktop(monkeypatch: pytest.MonkeyPatch) -> None:
    desktop = _Desktop()
    desktop.install(monkeypatch)

    async def run() -> None:
        follower = _LateSnapshotFollower(["unreachable", "following"])
        client = _Client()
        runtime = _runtime(follower, client, safe_ipc_write_routing=True)
        result = await runtime.start_turn("sess_1", THREAD, "hi")
        assert result.ok and result.result["transport"] == "ipc"
        assert desktop.opened == [f"codex://threads/{THREAD}"]
        assert follower.follow_calls == [3000, 3000]
        # The app answers discovery before its first snapshot arrives.
        assert len(follower.state_waits) == 1 and 0 < follower.state_waits[0] <= 5
        assert client.calls == ["thread-follower-start-turn"]

    asyncio.run(run())


@pytest.mark.parametrize("release_at", [1, 2])
def test_safe_write_route_rechecks_lock_during_discovery_and_handoff(
    monkeypatch: pytest.MonkeyPatch, release_at: int
) -> None:
    desktop = _Desktop()
    desktop.install(monkeypatch)

    async def run() -> None:
        follower = _Follower(["no_owner", "unreachable"])
        client = _Client()
        runtime = _runtime(follower, client, safe_ipc_write_routing=True)
        service = runtime.ipc_service
        assert isinstance(service, _Service)
        follow = follower.follow

        async def release_lock(*args, **kwargs):
            thread = await follow(*args, **kwargs)
            if len(follower.follow_calls) == release_at:
                service.held = False
            return thread

        monkeypatch.setattr(follower, "follow", release_lock)
        send = AsyncMock(return_value=RuntimeOperationResult(ok=True, result={}))
        monkeypatch.setattr(type(runtime._turns), "start_turn", send)
        result = await runtime.start_turn("sess_1", THREAD, "hi")
        assert result.ok
        send.assert_awaited_once()
        assert client.calls == []
        assert len(desktop.opened) == release_at - 1

    asyncio.run(run())


def test_safe_write_route_retries_timed_out_handoff_discovery(monkeypatch: pytest.MonkeyPatch) -> None:
    desktop = _Desktop()
    desktop.install(monkeypatch)

    async def run() -> None:
        follower = _Follower(["no_owner", "unreachable", "following"])
        client = _Client()
        runtime = _runtime(follower, client, safe_ipc_write_routing=True)
        result = await runtime.start_turn("sess_1", THREAD, "hi")
        assert result.ok
        assert desktop.opened == [f"codex://threads/{THREAD}"]
        assert len(follower.follow_calls) == 3
        assert follower.follow_calls[1:] == [3000, 3000]
        assert client.calls == ["thread-follower-start-turn"]

    asyncio.run(run())


def test_safe_write_route_blocks_when_desktop_never_takes_over(monkeypatch: pytest.MonkeyPatch) -> None:
    desktop = _Desktop()
    desktop.install(monkeypatch)

    async def run() -> None:
        follower = _Follower(["unreachable"] * 10)
        client = _Client()
        runtime = _runtime(follower, client, safe_ipc_write_routing=True, ipc_handoff_timeout_ms=150)
        # Without an SDK client a local resume would raise: the write is refused instead.
        result = await runtime.start_turn("sess_1", THREAD, "hi")
        assert not result.ok and result.code == "codex_ipc_owner_unreachable"
        assert desktop.opened == [f"codex://threads/{THREAD}"]
        assert len(follower.follow_calls) >= 3
        assert client.calls == []

    asyncio.run(run())


@pytest.mark.parametrize(("running", "handoff"), [(False, True), (None, True), (True, False)])
def test_safe_write_route_blocks_without_handoff(
    monkeypatch: pytest.MonkeyPatch, running: bool | None, handoff: bool
) -> None:
    desktop = _Desktop(running=running)
    desktop.install(monkeypatch)

    async def run() -> None:
        follower = _Follower(["no_owner", "following"])
        runtime = _runtime(
            follower, _Client(), safe_ipc_write_routing=True, ipc_deeplink_handoff=handoff
        )
        result = await runtime.start_turn("sess_1", THREAD, "hi")
        assert not result.ok and result.code == "codex_ipc_owner_unreachable"
        assert desktop.opened == [] and follower.follow_calls == [3000]

    asyncio.run(run())


def test_slow_desktop_owner_recovers_missing_snapshot(monkeypatch: pytest.MonkeyPatch) -> None:
    desktop = _Desktop()
    desktop.install(monkeypatch)

    async def run() -> None:
        class SlowOwner(_LateSnapshotFollower):
            async def follow(self, thread_id, *, discovery_timeout_ms=None):
                if self.follow_calls:
                    # A 1 s per-attempt cap makes every discovery miss this owner.
                    assert discovery_timeout_ms is not None and discovery_timeout_ms > 1200
                    await asyncio.sleep(1.2)
                return await super().follow(thread_id, discovery_timeout_ms=discovery_timeout_ms)

            async def resync(self, thread_id):
                await super().resync(thread_id)
                self.snapshot = True

        follower = SlowOwner(["unreachable", "following"], snapshot=False)
        client = _Client()
        runtime = _runtime(follower, client, safe_ipc_write_routing=True)
        result = await runtime.start_turn("sess_1", THREAD, "hi", client_message_id="mobile-id")
        assert result.ok and result.result["transport"] == "ipc"
        assert desktop.opened == [f"codex://threads/{THREAD}"]
        assert follower.resync_calls == [THREAD]
        assert len(follower.state_waits) == 2
        assert client.calls == ["thread-follower-start-turn"]

    asyncio.run(run())


def test_safe_write_route_never_hands_off_a_thread_with_a_reachable_owner(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    desktop = _Desktop()
    desktop.install(monkeypatch)

    async def run() -> None:
        follower = _LateSnapshotFollower(["following"], snapshot=False)
        runtime = _runtime(follower, _Client(), safe_ipc_write_routing=True)
        result = await runtime.start_turn("sess_1", THREAD, "hi")
        assert not result.ok and result.code == "codex_ipc_owner_unreachable"
        assert desktop.opened == [] and follower.follow_calls == [3000]
        assert follower.resync_calls == [THREAD]

    asyncio.run(run())


# -- explicit command --------------------------------------------------------------


def test_catalog_offers_open_in_codex_app_only_with_ipc(monkeypatch: pytest.MonkeyPatch) -> None:
    _Desktop().install(monkeypatch)

    async def run() -> None:
        runtime = _runtime(_Follower([]), _Client())
        catalog = {c.id: c for c in await runtime.list_commands("sess_1", THREAD)}
        assert set(catalog) == {"compact", "open-in-codex-app", "kill-chatgpt"}
        command = catalog["open-in-codex-app"]
        assert command.enabled and "running" in command.metadata["ui"]["allowedStatuses"]
        assert set(command.aliases) == {"open-in-codex", "codex-app"}
        # compact is disabled because there is no SDK client in this fixture
        assert not catalog["compact"].enabled
        assert [c.id for c in await runtime.list_commands("sess_1", THREAD, "codex app")] == ["open-in-codex-app"]
        unloaded = {c.id: c for c in await runtime.list_commands("sess_1", None)}
        assert unloaded["open-in-codex-app"].disabled_reason == "session_unloaded"

        plain = CodexRuntime(config=RuntimeConfig(runtime="codex", revision=3, values={"codexHome": "/x"}), host=_Host(), client=None)
        assert [c.id for c in await plain.list_commands("sess_1", THREAD)] == ["compact", "kill-chatgpt"]

    asyncio.run(run())


def test_open_in_codex_app_command_opens_deeplink_and_follows(monkeypatch: pytest.MonkeyPatch) -> None:
    desktop = _Desktop()
    desktop.install(monkeypatch)

    async def run() -> None:
        follower = _Follower(["following"])
        runtime = _runtime(follower, _Client())
        result = await runtime.execute_command("sess_1", "/open-in-codex-app", THREAD, "/open-in-codex-app")
        assert result.ok and result.result == {
            "deeplink": f"codex://threads/{THREAD}",
            "attached": True,
            "ownerClientId": "desktop-1",
            "executionState": "completed",
        }
        assert desktop.opened == [f"codex://threads/{THREAD}"]
        assert follower.follow_calls == [3000]

        # aliases resolve, arguments are rejected
        alias = await runtime.execute_command("sess_1", "codex-app", THREAD)
        assert alias.ok and alias.command == "open-in-codex-app"
        with_args = await runtime.execute_command("sess_1", "open-in-codex-app", THREAD, "/open-in-codex-app now")
        assert not with_args.ok and with_args.code == "invalid_command"

        # no thread id yet
        unloaded = await runtime.execute_command("sess_9", "open-in-codex-app", None)
        assert not unloaded.ok and unloaded.code == "command_unavailable"
        assert unloaded.message == "session_unloaded"

        # other commands still go through the native controller
        other = await runtime.execute_command("sess_1", "compact", THREAD)
        assert not other.ok and other.code == "command_unavailable"

    asyncio.run(run())


def test_open_in_codex_app_reports_missing_app(monkeypatch: pytest.MonkeyPatch) -> None:
    desktop = _Desktop(running=False)
    desktop.install(monkeypatch)

    async def run() -> None:
        runtime = _runtime(_Follower([]), _Client())
        result = await runtime.execute_command("sess_1", "open-in-codex-app", THREAD)
        assert not result.ok and result.code == "command_unavailable"
        assert result.message == "codex_app_not_running"
        assert desktop.opened == []

    asyncio.run(run())


def test_open_in_codex_app_reports_opener_failure(monkeypatch: pytest.MonkeyPatch) -> None:
    desktop = _Desktop(opens=False)
    desktop.install(monkeypatch)

    async def run() -> None:
        runtime = _runtime(_Follower(["unreachable"]), _Client())
        result = await runtime.execute_command("sess_1", "open-in-codex-app", THREAD)
        assert not result.ok and result.code == "command_error"
        assert desktop.opened == [f"codex://threads/{THREAD}"] * 2

    asyncio.run(run())


# -- kill-chatgpt ------------------------------------------------------------------


def test_desktop_pids_from_listing_requires_pid_and_main_process() -> None:
    from connector.runtimes.codex.ipc import desktop_app

    markers = desktop_app.DESKTOP_PROCESS_MARKERS["darwin"]
    listing = (
        " 3553 /Applications/ChatGPT.app/Contents/Frameworks/Codex Framework.framework/Helpers/Codex (Renderer)\n"
        "90583 /Applications/ChatGPT.app/Contents/MacOS/ChatGPT\n"
        "  123 /Applications/Codex.app/Contents/MacOS/Codex\n"
    )
    assert desktop_app.desktop_pids_from_listing(listing, markers) == (90583, 123)
    assert desktop_app.desktop_pids_from_listing("", markers) == ()


def test_quit_desktop_app_terminates_then_kills(monkeypatch: pytest.MonkeyPatch) -> None:
    import os
    import signal
    import subprocess

    from connector.runtimes.codex.ipc import desktop_app

    # Two stand-in "desktop" processes: one exits on SIGTERM, one ignores it.
    polite = subprocess.Popen([sys.executable, "-c", "import time; time.sleep(60)"])
    stubborn = subprocess.Popen(
        [sys.executable, "-c", "import signal, time; signal.signal(signal.SIGTERM, signal.SIG_IGN); time.sleep(60)"]
    )
    try:
        import time

        time.sleep(0.5)  # let the stubborn child install its handler

        async def fake_pids(*, timeout: float = 5.0):
            return (polite.pid, stubborn.pid)

        monkeypatch.setattr(desktop_app, "desktop_app_pids", fake_pids)
        result = asyncio.run(desktop_app.quit_desktop_app(grace_period=1.0))
        assert result.ok and result.found
        assert result.terminated == (polite.pid,)
        assert result.killed == (stubborn.pid,)
        # quit_desktop_app may have reaped the children already; either way they are gone.
        for proc in (polite, stubborn):
            try:
                proc.wait(timeout=5)
            except ChildProcessError:
                pass
        assert not desktop_app._alive(polite.pid) and not desktop_app._alive(stubborn.pid)
    finally:
        for proc in (polite, stubborn):
            if proc.poll() is None:
                os.kill(proc.pid, signal.SIGKILL)
                proc.wait()


def test_kill_chatgpt_command_stops_app_and_unfollows(monkeypatch: pytest.MonkeyPatch) -> None:
    from connector.runtimes.codex.ipc import desktop_app

    calls: list[str] = []

    async def quit_desktop_app(*, grace_period: float = 5.0, timeout: float = 5.0):
        calls.append("quit")
        return desktop_app.DesktopAppShutdown(terminated=(90583,), details={"found": True})

    monkeypatch.setattr(desktop_app, "quit_desktop_app", quit_desktop_app)
    monkeypatch.setattr(desktop_app, "supported", lambda platform=None: True)

    class _UnfollowingFollower(_Follower):
        def __init__(self) -> None:
            super().__init__([])
            self.unfollowed: list[str] = []

        async def unfollow(self, thread_id: str) -> None:
            self.unfollowed.append(thread_id)
            self.thread = None

    async def run() -> None:
        follower = _UnfollowingFollower()
        follower.thread = FollowedThread(thread_id=THREAD, status="following", owner_client_id="desktop-1", revision=1, state={"cwd": "/w"})
        runtime = _runtime(follower, _Client())
        catalog = {c.id: c for c in await runtime.list_commands("sess_1", THREAD)}
        assert catalog["kill-chatgpt"].enabled
        assert set(catalog["kill-chatgpt"].aliases) == {"kill-codex-app", "quit-chatgpt"}
        result = await runtime.execute_command("sess_1", "/kill-chatgpt", THREAD, "/kill-chatgpt")
        assert result.ok and result.result == {
            "terminated": [90583],
            "killed": [],
            "survivors": [],
            "executionState": "completed",
        }
        assert calls == ["quit"] and follower.unfollowed == [THREAD]
        assert runtime._ipc_attached_thread("sess_1", THREAD) is None

        with_args = await runtime.execute_command("sess_1", "quit-chatgpt", THREAD, "/quit-chatgpt now")
        assert not with_args.ok and with_args.code == "invalid_command"

        # Works without IPC too.
        plain = CodexRuntime(config=RuntimeConfig(runtime="codex", revision=3, values={"codexHome": "/x"}), host=_Host(), client=None)
        again = await plain.execute_command("sess_1", "kill-chatgpt", THREAD)
        assert again.ok and calls == ["quit", "quit"]

    asyncio.run(run())


def test_kill_chatgpt_reports_missing_app_and_survivors(monkeypatch: pytest.MonkeyPatch) -> None:
    from connector.runtimes.codex.ipc import desktop_app

    outcomes = [
        desktop_app.DesktopAppShutdown(details={"found": False}),
        desktop_app.DesktopAppShutdown(terminated=(1,), survivors=(2,), details={"found": True}),
    ]

    async def quit_desktop_app(*, grace_period: float = 5.0, timeout: float = 5.0):
        return outcomes.pop(0)

    monkeypatch.setattr(desktop_app, "quit_desktop_app", quit_desktop_app)
    monkeypatch.setattr(desktop_app, "supported", lambda platform=None: True)

    async def run() -> None:
        runtime = _runtime(_Follower([]), _Client())
        missing = await runtime.execute_command("sess_1", "kill-chatgpt", THREAD)
        assert not missing.ok and missing.code == "command_unavailable"
        assert missing.message == "codex_app_not_running"
        partial = await runtime.execute_command("sess_1", "kill-chatgpt", THREAD)
        assert not partial.ok and partial.code == "command_error"
        assert partial.result["survivors"] == [2]

    asyncio.run(run())


def test_service_scans_once_without_periodic_rescan() -> None:
    from connector.runtimes.codex.ipc import CodexIpcService

    class _Client:
        client_id = "x"
        initialized = True

        def add_broadcast_handler(self, *a, **k):
            return lambda: None

        def add_any_broadcast_handler(self, *a, **k):
            return lambda: None

        async def wait_until_initialized(self, timeout=None):
            return None

    async def run() -> None:
        import tempfile
        from pathlib import Path

        home = Path(tempfile.mkdtemp(prefix="aa-ipcs-", dir="/tmp"))
        scans: list[int] = []

        async def on_event(event) -> None:
            pass

        class _CountingService(CodexIpcService):
            async def scan_once(self) -> None:
                scans.append(1)
                self._scan_count += 1

        service = _CountingService(client=_Client(), codex_home=home, on_event=on_event)  # type: ignore[arg-type]
        assert service.scan_interval is None
        await service.start()
        for _ in range(50):
            if service.scan_count >= 1:
                break
            await asyncio.sleep(0.01)
        await asyncio.sleep(0.3)
        assert service.scan_count == 1  # no timer-driven rescans
        service.request_scan()
        for _ in range(50):
            if service.scan_count >= 2:
                break
            await asyncio.sleep(0.01)
        assert service.scan_count == 2  # events still trigger a scan
        await service.stop()

    asyncio.run(run())


class _Sdk:
    def __init__(self, loaded: tuple[str, ...] = ()) -> None:
        self.loaded = set(loaded)

    def thread_loaded(self, thread_id: str) -> bool:
        return thread_id in self.loaded


def test_safe_write_route_follows_a_window_held_thread_that_aa_only_read(monkeypatch: pytest.MonkeyPatch) -> None:
    desktop = _Desktop()
    desktop.install(monkeypatch)

    async def run() -> None:
        follower = _Follower(["following"])
        client = _Client()
        runtime = _runtime(follower, client, safe_ipc_write_routing=True)
        runtime.ipc_owner = CodexIpcOwnerService(
            client=client,  # type: ignore[arg-type]
            sdk=_Sdk(),  # type: ignore[arg-type]
            session_states=runtime._session_states,
            notices=runtime._notices,
            active_turn_ids={},
            session_id_for=lambda thread_id: "sess_1",
        )
        # A state AA read or synced is not ownership; the window holds the lock.
        await runtime._session_states.update(
            "sess_1", THREAD, status="idle", metadata={"source": "codex.thread/read.state"}
        )

        result = await runtime.start_turn("sess_1", THREAD, "hi")

        assert result.ok and result.result["transport"] == "ipc"
        assert client.calls == ["thread-follower-start-turn"]
        assert desktop.opened == []

    asyncio.run(run())
