import asyncio

import pytest
from test_codex_runtime import FakeCodexClient, FakeHost, _config
from test_codex_thread_settings import _sdk_client_with_thread

from connector.runtimes.codex.runtime import CodexRuntime
from connector.runtimes.codex.sdk.runtime_client import CodexStartTurnRequest


class ReleaseClient(FakeCodexClient):
    def __init__(self, loaded=True, error=None):
        super().__init__()
        self.loaded = loaded
        self.error = error
        self.releases = []

    def thread_loaded(self, thread_id):
        return self.loaded

    async def release_thread(self, thread_id):
        self.releases.append(thread_id)
        if self.error:
            raise self.error
        self.loaded = False


@pytest.mark.parametrize("status", ["idle", "error"])
def test_release_owned_thread_is_idempotent(status):
    async def run():
        client = ReleaseClient()
        runtime = CodexRuntime(config=_config(), host=FakeHost(), client=client)
        await runtime._session_states.update("sess_1", "thread_1", status=status)
        for _ in range(2):
            result = await runtime.execute_command("sess_1", "release-codex-thread", "thread_1")
            assert result.ok and result.result == {"released": True}
        assert client.releases == ["thread_1"]
        assert client.requests == []
    asyncio.run(run())


@pytest.mark.parametrize("status", ["running", "waiting", "waiting_approval", "blocked", "unknown"])
def test_release_does_not_interrupt_owned_busy_thread(status):
    async def run():
        client = ReleaseClient()
        runtime = CodexRuntime(config=_config(), host=FakeHost(), client=client)
        await runtime._session_states.update("sess_1", "thread_1", status=status)
        result = await runtime.execute_command("sess_1", "release-codex-thread", "thread_1")
        assert not result.ok and result.code == "session_busy"
        assert client.releases == []
    asyncio.run(run())


def test_release_leaves_desktop_owned_running_thread_alone():
    async def run():
        client = ReleaseClient(loaded=False)
        runtime = CodexRuntime(config=_config(), host=FakeHost(), client=client)
        await runtime._session_states.update("sess_1", "thread_1", status="running")
        result = await runtime.execute_command("sess_1", "release-codex-thread", "thread_1")
        assert result.ok
        assert client.releases == []
    asyncio.run(run())


def test_release_failure_does_not_claim_success():
    async def run():
        client = ReleaseClient(error=TimeoutError("释放超时"))
        runtime = CodexRuntime(config=_config(), host=FakeHost(), client=client)
        await runtime._session_states.update("sess_1", "thread_1", status="idle")
        result = await runtime.execute_command("sess_1", "release-codex-thread", "thread_1")
        assert not result.ok and result.code == "ownership_release_failed"
        assert client.loaded
    asyncio.run(run())


def test_sdk_release_waits_for_unload_and_checks_all_pages():
    async def run():
        client, native = await _sdk_client_with_thread()
        calls = []
        responses = iter([
            {"status": "unsubscribed"},
            {"data": ["another"], "nextCursor": "page2"},
            {"data": ["thread_low"]},
            {"data": []},
        ])

        async def request(method, params, *, response_model):
            calls.append((method, params))
            assert client.thread_loaded("thread_low")
            return response_model.model_validate(next(responses))

        native.low_level.request = request
        try:
            await client.release_thread("thread_low")
            assert not client.thread_loaded("thread_low")
            await client.release_thread("thread_low")
            await client.release_thread("desktop_thread")
            assert calls == [
                ("thread/unsubscribe", {"threadId": "thread_low"}),
                ("thread/loaded/list", {}),
                ("thread/loaded/list", {"cursor": "page2"}),
                ("thread/loaded/list", {}),
            ]
        finally:
            await client.stop()
    asyncio.run(run())


def test_sdk_release_keeps_ownership_on_invalid_response():
    async def run():
        client, native = await _sdk_client_with_thread()

        async def request(method, params, *, response_model):
            return response_model.model_validate(
                {"status": "unsubscribed"} if method == "thread/unsubscribe" else {}
            )
        native.low_level.request = request
        try:
            with pytest.raises(ValueError):
                await client.release_thread("thread_low")
            assert client.thread_loaded("thread_low")
        finally:
            await client.stop()
    asyncio.run(run())


def test_sdk_release_blocks_concurrent_writes():
    async def run():
        client, native = await _sdk_client_with_thread()
        entered = asyncio.Event()
        finish = asyncio.Event()

        async def request(method, params, *, response_model):
            if method == "thread/unsubscribe":
                entered.set()
                await finish.wait()
                return response_model.model_validate({"status": "unsubscribed"})
            return response_model.model_validate({"data": []})

        native.low_level.request = request
        try:
            task = asyncio.create_task(client.release_thread("thread_low"))
            await entered.wait()
            for operation in (
                client.start_turn(CodexStartTurnRequest(thread_id="thread_low", content="测试")),
                client.compact_thread("thread_low"),
                client.planning_settings("thread_low"),
            ):
                with pytest.raises(Exception, match="正在释放"):
                    await operation
            finish.set()
            await task
        finally:
            finish.set()
            await client.stop()
    asyncio.run(run())


def test_sdk_release_rejects_pending_write_and_active_turn():
    async def run():
        client, _ = await _sdk_client_with_thread()
        try:
            client._thread_writes["thread_low"] = 1
            with pytest.raises(Exception, match="正在执行"):
                await client.release_thread("thread_low")
            client._thread_writes.clear()
            client._announced_turns.add(("thread_low", "turn_1"))
            with pytest.raises(Exception, match="运行中的回合"):
                await client.release_thread("thread_low")
            assert client.thread_loaded("thread_low")
        finally:
            await client.stop()
    asyncio.run(run())
