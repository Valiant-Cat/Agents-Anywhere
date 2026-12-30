from __future__ import annotations

from collections.abc import Collection
from typing import Protocol

from agent_server.core.delegation import (
    DelegationCapacity,
    DelegationDirectory,
    DelegationSettings,
    DiscoveredWorker,
)


class DelegationDirectoryRepository(Protocol):
    async def list_delegation_reports(
        self, user_id: str
    ) -> list[tuple[str, str, DelegationCapacity, DelegationSettings, int]]: ...


class DelegationPresence(Protocol):
    async def online_statuses(self, connector_ids: list[str]) -> dict[str, bool]: ...


async def discover_workers(
    repository: DelegationDirectoryRepository,
    presence: DelegationPresence,
    *,
    user_id: str,
    project: str | None = None,
    capabilities: Collection[str] = (),
    min_memory_mib: int = 0,
    min_cpu_idle_percent: float = 0,
    source_connector_id: str | None = None,
) -> DelegationDirectory:
    reports = await repository.list_delegation_reports(user_id)
    online = await presence.online_statuses([connector_id for connector_id, *_ in reports])
    required = set(capabilities)
    candidates = [
        DiscoveredWorker(
            id=worker.runtimeId,
                runtimeId=worker.runtimeId,
            name=worker.name,
            runtime=runtime.runtime,
            capabilities=worker.capabilities,
            projects=worker.projects,
            connectorId=connector_id,
            deviceName=device_name,
            cpuIdlePercent=report.cpuIdlePercent,
            availableMemoryMiB=report.availableMemoryMiB,
            freeSlots=free_slots,
            slots=settings.slots,
            available=(
                free_slots > 0
                and report.availableMemoryMiB >= min_memory_mib
                and report.cpuIdlePercent >= min_cpu_idle_percent
            ),
        )
        for connector_id, device_name, report, settings, busy_count in reports
        if online.get(connector_id)
        for free_slots in (max(0, settings.slots - busy_count),)
        for worker in settings.workers
        for runtime in report.runtimes
        if runtime.runtimeId == worker.runtimeId
        and (project is None or project in worker.projects)
        and required.issubset(worker.capabilities)
    ]
    candidates.sort(key=lambda worker: (
        not worker.available,
        -worker.freeSlots,
        -worker.availableMemoryMiB,
        -worker.cpuIdlePercent,
        worker.connectorId != source_connector_id,
        worker.connectorId,
        worker.id,
    ))
    return DelegationDirectory(workers=candidates)
