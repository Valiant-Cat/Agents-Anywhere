import asyncio
from contextvars import Context

import pytest
from fastapi import HTTPException

from agent_server.api import sessions
from agent_server.infra.redis_coordinator import RedisCoordinator
from agent_server.infra.repositories.facade import Store
from agent_server.infra.timeline_broker import TimelineBroker
from agent_server.services.session_runtime_state_cache import SessionRuntimeStateCache
from agent_server.services.timeline_write_buffer import TimelineWriteBuffer


@pytest.mark.anyio
@pytest.mark.parametrize("outcome", ["success", "busy", "legacy", "malformed", "timeout", "offline"])
async def test_disable_codex_takeover_requires_confirmed_release(monkeypatch, outcome):
    store = Store()
    await store.create_user(user_id="user_1", password="test-password")
    connector, _, _ = await store.create_connector(name="Codex", user_id="user_1")
    project = await store.create_project(
        user_id="user_1", connector_id=connector.id, name="Codex", workspace_path="/repo",
    )
    session = await store.create_session(
        connector_id=connector.id, project_id=project.id, user_id="user_1",
        runtime="codex", external_session_id="thread_1", title="释放回归", cwd="/repo",
    )
    await store.set_takeover(session.id, True)
    coordinator = RedisCoordinator()
    broker = TimelineBroker(coordinator)
    buffer = TimelineWriteBuffer(store, broker, coordinator)
    calls = []

    async def publish(*args):
        pass

    monkeypatch.setattr(sessions, "_publish_session_protocol_update", publish)

    class Connector:
        async def is_online(self, connector_id):
            return outcome != "offline"

        async def request(self, connector_id, method, params, *, timeout):
            calls.append(method)
            assert method == "session.command.execute"
            assert params["command"] == "release-codex-thread"
            assert params["externalSessionId"] == "thread_1"
            assert not (await store.get_session(session.id)).takeover
            # 独立回调必须可以获取栅栏，不能被原生 RPC 等待阻塞。
            async def callback():
                async with buffer.session_fence(session.id):
                    pass
            await asyncio.wait_for(asyncio.create_task(callback(), context=Context()), 1)
            if outcome == "timeout":
                raise TimeoutError
            return {
                "success": {"ok": True, "result": {"released": True}},
                "busy": {"ok": False, "message": "会话忙碌"},
                "legacy": {
                    "ok": False,
                    "code": "unknown_command",
                    "message": "Unknown Codex command: /release-codex-thread",
                },
                "malformed": {"ok": True, "result": {}},
            }[outcome]

    try:
        kwargs = {
            "session_id": session.id, "user_id": "user_1", "db": store, "broker": broker,
            "manager": Connector(), "runtime_state_cache": SessionRuntimeStateCache(),
            "timeline_write_buffer": buffer,
        }
        if outcome == "success":
            response = await sessions.disable_takeover(**kwargs)
            assert not response.session.takeover
        else:
            with pytest.raises(HTTPException) as raised:
                await sessions.disable_takeover(**kwargs)
            if outcome == "legacy":
                assert "Connector 版本过旧" in raised.value.detail
                assert "release-codex-thread" not in raised.value.detail
        assert (await store.get_session(session.id)).takeover is (outcome != "success")
        assert calls == ([] if outcome == "offline" else ["session.command.execute"])
    finally:
        await buffer.close()
        await store.close()
