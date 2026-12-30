from __future__ import annotations

import asyncio
from datetime import timedelta

import pytest
from sqlalchemy import func, update
from test_backend_mvp import auth_headers, make_client
from test_runtime_instances_lifecycle import _v2_discovery

from agent_server.core.delegation import DelegationCapacity, DelegationSettings
from agent_server.core.device_runtime import RuntimeDiscoveryResponse
from agent_server.infra.db.schema import delegation_reports
from agent_server.services.connector_notifications import (
    ConnectorProtocolNotificationHandler,
    NotificationValidationError,
)


def capacity(*, slots: int, memory: int, project: str = "ios-app") -> dict:
    return {
        "version": 2,
        "cpuIdlePercent": 65.0,
        "availableMemoryMiB": memory,
        "runtimes": [{"runtimeId": "codex", "runtime": "codex"}],
    }


def test_directory_scopes_workers_and_prefers_free_capacity(tmp_path, monkeypatch) -> None:
    with make_client(tmp_path) as client:
        headers = auth_headers(client)
        owner_id = client.get("/auth/me", headers=headers).json()["userId"]
        store = client.app.state.store

        async def seed() -> dict[str, str]:
            await store.create_user(user_id="other", password="other-test-password")
            ids = {}
            handler = ConnectorProtocolNotificationHandler(store)
            for name, owner, report, project in (
                ("busy", owner_id, capacity(slots=1, memory=10000), "ios-app"),
                ("free", owner_id, capacity(slots=1, memory=4096), "ios-app"),
                ("offline", owner_id, capacity(slots=4, memory=10000), "ios-app"),
                ("stale", owner_id, capacity(slots=4, memory=10000), "ios-app"),
                ("wrong-project", owner_id, capacity(slots=4, memory=10000), "other"),
                ("other-account", "other", capacity(slots=4, memory=10000), "ios-app"),
            ):
                connector, _, _ = await store.create_connector(name=name, user_id=owner)
                ids[name] = connector.id
                discovery = RuntimeDiscoveryResponse.model_validate(_v2_discovery())
                await store.replace_connector_runtime_types(connector.id, discovery.runtimeTypes)
                await store.create_device_runtime(
                    connector.id, runtime_type="codex", name="iOS review", config={}, active=False,
                    runtime_id="codex",
                )
                await handler.apply(
                    connector_id=connector.id, method="connector.heartbeat",
                    params={"delegation": report},
                )
                await store.save_delegation_settings(
                    ids[name],
                    DelegationSettings.model_validate({"slots": 1, "workers": [{
                        "runtimeId": "codex", "name": "iOS review",
                        "capabilities": ["swift", "review"], "projects": [project],
                    }]}),
                    user_id=owner,
                )
            project = await store.create_project(
                user_id=owner_id, connector_id=ids["busy"], name="Delegation test",
                workspace_path="/tmp/delegation-test",
            )
            session = await store.create_session(
                connector_id=ids["busy"], user_id=owner_id, runtime="codex",
                project_id=project.id, title="Existing run", cwd=None,
                external_session_id=None,
            )
            await store.start_active_run(session_id=session.id, runtime="codex")
            async with store.engine.begin() as connection:
                await connection.execute(update(delegation_reports).where(
                    delegation_reports.c.connector_id == ids["stale"],
                ).values(observed_at=func.now() - timedelta(seconds=61)))
            return ids

        ids = asyncio.run(seed())

        async def online_statuses(connector_ids: list[str]) -> dict[str, bool]:
            assert ids["other-account"] not in connector_ids
            assert ids["stale"] not in connector_ids
            return {connector_id: connector_id != ids["offline"] for connector_id in connector_ids}

        monkeypatch.setattr(client.app.state.rpc, "online_statuses", online_statuses)
        url = "/api/v2/delegation/workers"
        query = [("project", "ios-app"), ("capability", "swift"), ("capability", "review"),
                 ("minMemoryMiB", "2048"), ("sourceConnectorId", ids["busy"])]
        response = client.get(url, headers=headers, params=query)
        assert response.status_code == 200, response.text
        assert [(worker["deviceName"], worker["available"]) for worker in response.json()["workers"]] == [
            ("free", True), ("busy", False),
        ]
        assert client.get(url).status_code == 401
        assert client.get(url, headers=headers, params={"capability": "android"}).json() == {
            "workers": [],
        }
        response = client.get(url, headers=headers, params=[*query, ("minCpuIdlePercent", "80")])
        assert not any(worker["available"] for worker in response.json()["workers"])
        asyncio.run(store.clear_delegation_report(ids["free"]))
        response = client.get(url, headers=headers, params=query)
        assert [worker["deviceName"] for worker in response.json()["workers"]] == ["busy"]


def test_directory_is_available_by_default(tmp_path) -> None:
    with make_client(tmp_path) as client:
        assert client.get("/api/v2/delegation/workers", headers=auth_headers(client)).status_code == 200


def test_report_rejects_duplicate_worker_ids() -> None:
    report = capacity(slots=1, memory=4096)
    report["runtimes"] *= 2
    with pytest.raises(ValueError, match="reported runtime ids"):
        DelegationCapacity.model_validate(report)


def test_heartbeat_ignores_reports_when_disabled_and_rejects_invalid_report() -> None:
    class Store:
        heartbeats = 0
        reports = 0

        async def record_connector_activity(self, connector_id: str) -> None:
            self.heartbeats += 1

        async def save_delegation_report(self, connector_id: str, report: DelegationCapacity) -> None:
            self.reports += 1

    async def check() -> None:
        store = Store()
        disabled = ConnectorProtocolNotificationHandler(store)
        enabled = ConnectorProtocolNotificationHandler(store)
        await disabled.apply(
            connector_id="device", method="connector.heartbeat",
            params={"delegation": {"version": 1}},
        )
        await enabled.apply(connector_id="device", method="connector.heartbeat", params={})
        with pytest.raises(NotificationValidationError, match="invalid delegation capacity"):
            await enabled.apply(
                connector_id="device", method="connector.heartbeat",
                params={"delegation": {"version": 2, "cpuIdlePercent": -1, "availableMemoryMiB": 1, "runtimes": []}},
            )
        assert store.heartbeats == 3
        assert store.reports == 0

    asyncio.run(check())
