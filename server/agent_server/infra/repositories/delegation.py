import hashlib
from datetime import UTC, datetime, timedelta
from uuid import uuid4

from sqlalchemy import delete, func, select, update
from sqlalchemy.dialects.postgresql import insert

from agent_server.core.delegation import (
    REPORT_TTL_SECONDS,
    DelegationCapacity,
    DelegationSettings,
)
from agent_server.infra.db.schema import (
    connectors,
    delegation_reports,
    delegation_reservations,
    delegation_tasks,
    device_runtimes,
    session_active_runs,
    sessions,
)


class DelegationRepositoryMixin:
    async def get_delegation_task_by_operation(
        self, operation_id: str, *, user_id: str
    ) -> dict | None:
        async with self._engine.connect() as conn:
            row = (
                await conn.execute(
                    select(delegation_tasks)
                    .where(
                        delegation_tasks.c.operation_id == operation_id,
                        delegation_tasks.c.user_id == user_id,
                    )
                )
            ).mappings().one_or_none()
        return dict(row) if row is not None else None

    async def create_delegation_task(
        self,
        *,
        user_id: str,
        operation_id: str,
        connector_id: str,
        runtime_id: str,
        project_key: str,
        capabilities: list[str],
        content: str,
        parent_session_id: str | None = None,
    ) -> str:
        task_id = f"del_{uuid4().hex}"
        now = datetime.now(UTC)
        async with self._engine.begin() as conn:
            await conn.execute(
                delegation_tasks.insert().values(
                    id=task_id,
                    user_id=user_id,
                    parent_session_id=parent_session_id,
                    operation_id=operation_id,
                    connector_id=connector_id,
                    runtime_id=runtime_id,
                    project_key=project_key,
                    capabilities=capabilities,
                    content_hash=hashlib.sha256(content.encode("utf-8")).hexdigest(),
                    status="reserved",
                    created_at=now,
                    updated_at=now,
                )
            )
        return task_id

    async def update_delegation_task(
        self,
        task_id: str,
        *,
        status: str,
        child_session_id: str | None = None,
        result: dict | None = None,
        error: dict | None = None,
    ) -> None:
        values: dict = {"status": status, "updated_at": func.now()}
        if child_session_id is not None:
            values["child_session_id"] = child_session_id
        if result is not None:
            values["result"] = result
        if error is not None:
            values["error"] = error
        if status in {"succeeded", "failed", "timeout", "unknown", "cancelled"}:
            values["completed_at"] = func.now()
        async with self._engine.begin() as conn:
            await conn.execute(
                update(delegation_tasks)
                .where(delegation_tasks.c.id == task_id)
                .values(**values)
            )

    async def update_delegation_task_for_child(
        self,
        *,
        child_session_id: str,
        status: str,
        result: dict | None = None,
        error: dict | None = None,
    ) -> dict | None:
        async with self._engine.begin() as conn:
            row = (
                await conn.execute(
                    select(delegation_tasks)
                    .where(delegation_tasks.c.child_session_id == child_session_id)
                    .with_for_update()
                )
            ).mappings().one_or_none()
            if row is None:
                return None
            values: dict = {"status": status, "updated_at": func.now()}
            if result is not None:
                values["result"] = result
            if error is not None:
                values["error"] = error
            if status in {"succeeded", "failed", "timeout", "unknown", "cancelled"}:
                values["completed_at"] = func.now()
            await conn.execute(
                update(delegation_tasks)
                .where(delegation_tasks.c.id == row["id"])
                .values(**values)
            )
            return dict(row)

    async def list_delegation_tasks(
        self,
        *,
        user_id: str,
        parent_session_id: str | None = None,
        limit: int = 100,
    ) -> list[dict]:
        conditions = [delegation_tasks.c.user_id == user_id]
        if parent_session_id is not None:
            conditions.append(delegation_tasks.c.parent_session_id == parent_session_id)
        async with self._engine.connect() as conn:
            rows = (
                await conn.execute(
                    select(delegation_tasks)
                    .where(*conditions)
                    .order_by(delegation_tasks.c.created_at.desc())
                    .limit(limit)
                )
            ).mappings().all()
        return [dict(row) for row in rows]

    async def reserve_delegation_worker(
        self,
        *,
        user_id: str,
        connector_id: str,
        runtime_id: str,
        operation_id: str,
        slots: int,
    ) -> str | None:
        reservation_id = f"dres_{uuid4().hex}"
        now = datetime.now(UTC)
        expires = now + timedelta(seconds=90)
        async with self._engine.begin() as conn:
            connector = (
                await conn.execute(
                    select(connectors.c.id)
                    .where(
                        connectors.c.id == connector_id,
                        connectors.c.user_id == user_id,
                        connectors.c.revoked == 0,
                    )
                    .with_for_update()
                )
            ).first()
            if connector is None:
                return None
            await conn.execute(
                delete(delegation_reservations).where(
                    delegation_reservations.c.expires_at <= func.now(),
                    delegation_reservations.c.status == "reserved",
                )
            )
            existing = (await conn.execute(
                select(delegation_reservations.c.id, delegation_reservations.c.status)
                .where(delegation_reservations.c.operation_id == operation_id)
            )).first()
            if existing is not None:
                return str(existing.id) if existing.status == "reserved" else None
            active_runs = await conn.scalar(
                select(func.count())
                .select_from(session_active_runs)
                .join(sessions, sessions.c.id == session_active_runs.c.session_id)
                .where(sessions.c.connector_id == connector_id)
            )
            reservations = await conn.scalar(
                select(func.count()).select_from(delegation_reservations).where(
                    delegation_reservations.c.connector_id == connector_id,
                    delegation_reservations.c.status == "reserved",
                    delegation_reservations.c.expires_at > func.now(),
                )
            )
            if int(active_runs or 0) + int(reservations or 0) >= slots:
                return None
            await conn.execute(delegation_reservations.insert().values(
                id=reservation_id, user_id=user_id, connector_id=connector_id,
                runtime_id=runtime_id, operation_id=operation_id, status="reserved",
                created_at=now, expires_at=expires, updated_at=now,
            ))
        return reservation_id

    async def complete_delegation_reservation(
        self, reservation_id: str, *, session_id: str
    ) -> None:
        async with self._engine.begin() as conn:
            await conn.execute(
                update(delegation_reservations)
                .where(
                    delegation_reservations.c.id == reservation_id,
                    delegation_reservations.c.status == "reserved",
                )
                .values(status="dispatched", session_id=session_id, updated_at=func.now())
            )

    async def release_delegation_reservation(self, reservation_id: str) -> None:
        async with self._engine.begin() as conn:
            await conn.execute(
                update(delegation_reservations)
                .where(delegation_reservations.c.id == reservation_id, delegation_reservations.c.status == "reserved")
                .values(status="released", updated_at=func.now())
            )

    async def get_delegation_settings(
        self, connector_id: str, *, user_id: str
    ) -> tuple[DelegationSettings, bool]:
        async with self._engine.connect() as conn:
            row = (await conn.execute(
                select(connectors.c.delegation_settings, delegation_reports.c.report)
                .outerjoin(delegation_reports, (
                    (delegation_reports.c.connector_id == connectors.c.id)
                    & (delegation_reports.c.observed_at > func.now() - timedelta(seconds=REPORT_TTL_SECONDS))
                ))
                .where(connectors.c.id == connector_id, connectors.c.user_id == user_id, connectors.c.revoked == 0)
            )).one_or_none()
        if row is None:
            raise KeyError(connector_id)
        settings, report = row
        return DelegationSettings.model_validate(settings or {"slots": 1, "workers": []}), bool(
            report and report.get("version") == 2
        )

    async def save_delegation_settings(
        self, connector_id: str, settings: DelegationSettings, *, user_id: str
    ) -> None:
        async with self._engine.begin() as conn:
            result = await conn.execute(
                update(connectors)
                .where(connectors.c.id == connector_id, connectors.c.user_id == user_id, connectors.c.revoked == 0)
                .values(delegation_settings=settings.model_dump(mode="json"))
            )
            if not result.rowcount:
                raise KeyError(connector_id)

    async def save_delegation_report(
        self, connector_id: str, report: DelegationCapacity
    ) -> None:
        async with self._engine.begin() as conn:
            statement = insert(delegation_reports).values(
                connector_id=connector_id, report=report.model_dump(mode="json"),
                observed_at=func.now(),
            )
            await conn.execute(statement.on_conflict_do_update(
                index_elements=[delegation_reports.c.connector_id],
                set_={"report": statement.excluded.report, "observed_at": func.now()},
            ))

    async def clear_delegation_report(self, connector_id: str) -> None:
        async with self._engine.begin() as conn:
            await conn.execute(delete(delegation_reports).where(
                delegation_reports.c.connector_id == connector_id,
            ))

    async def list_delegation_reports(
        self, user_id: str
    ) -> list[tuple[str, str, DelegationCapacity, DelegationSettings, int]]:
        active_runs = (
            select(sessions.c.connector_id, func.count().label("count"))
            .join(session_active_runs, session_active_runs.c.session_id == sessions.c.id)
            .join(connectors, connectors.c.id == sessions.c.connector_id)
            .where(connectors.c.user_id == user_id)
            .group_by(sessions.c.connector_id)
            .subquery()
        )
        active_reservations = (
            select(
                delegation_reservations.c.connector_id,
                func.count().label("count"),
            )
            .where(
                delegation_reservations.c.status == "reserved",
                delegation_reservations.c.expires_at > func.now(),
            )
            .group_by(delegation_reservations.c.connector_id)
            .subquery()
        )
        async with self._engine.connect() as conn:
            rows = (await conn.execute(
                select(
                    connectors.c.id, connectors.c.name, delegation_reports.c.report,
                    connectors.c.delegation_settings,
                    (
                        func.coalesce(active_runs.c.count, 0)
                        + func.coalesce(active_reservations.c.count, 0)
                    ).label("busy_count"),
                )
                .join(delegation_reports, delegation_reports.c.connector_id == connectors.c.id)
                .outerjoin(active_runs, active_runs.c.connector_id == connectors.c.id)
                .outerjoin(
                    active_reservations,
                    active_reservations.c.connector_id == connectors.c.id,
                )
                .where(
                    connectors.c.user_id == user_id,
                    connectors.c.revoked == 0,
                    connectors.c.delegation_settings.is_not(None),
                    delegation_reports.c.observed_at
                    > func.now() - timedelta(seconds=REPORT_TTL_SECONDS),
                )
            )).all()
            compatible = [row for row in rows if row.report.get("version") == 2]
            if not compatible:
                return []
            runtime_rows = (await conn.execute(
                select(device_runtimes.c.connector_id, device_runtimes.c.runtime_id, device_runtimes.c.runtime_type)
                .where(
                    device_runtimes.c.connector_id.in_([row.id for row in compatible]),
                    device_runtimes.c.config_json.is_not(None),
                )
            )).all()
        configured = {(connector_id, runtime_id): runtime_type for connector_id, runtime_id, runtime_type in runtime_rows}
        return [
            (
                connector_id, name,
                DelegationCapacity.model_validate({
                    **report,
                    "runtimes": [
                        entry for entry in report["runtimes"]
                        if configured.get((connector_id, entry["runtimeId"])) == entry["runtime"]
                    ],
                }),
                DelegationSettings.model_validate(settings),
                busy_count,
            )
            for connector_id, name, report, settings, busy_count in compatible
        ]
