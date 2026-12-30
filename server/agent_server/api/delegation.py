from typing import Annotated

from fastapi import APIRouter, Depends, Header, HTTPException, Query

from agent_server.core.delegation import (
    DelegationDirectory,
    DelegationDispatchRequest,
    DelegationDispatchResponse,
    DelegationSettings,
    DelegationSettingsResponse,
    Label,
)
from agent_server.core.models import SessionCreateAndStartRequest
from agent_server.deps import (
    current_user_id,
    get_rpc,
    get_session_run_service,
    get_store,
)
from agent_server.infra.connector_rpc import ConnectorRpcManager
from agent_server.infra.repositories.facade import Store
from agent_server.services.delegation import discover_workers
from agent_server.services.session_run import (
    SessionRunError,
    SessionRunService,
)

router = APIRouter(tags=["delegation"])
UserId = Annotated[str, Depends(current_user_id)]
Database = Annotated[Store, Depends(get_store)]
Presence = Annotated[ConnectorRpcManager, Depends(get_rpc)]
SETTINGS_PATH = "/connectors/{connector_id}/delegation-settings"


async def _dispatch_for_user(
    payload: DelegationDispatchRequest,
    *,
    user_id: str,
    store: Store,
    manager: ConnectorRpcManager,
    run_service: SessionRunService,
) -> DelegationDispatchResponse:
    if payload.parentSessionId is not None:
        try:
            await store.get_session(payload.parentSessionId, user_id=user_id)
        except KeyError:
            raise HTTPException(status_code=404, detail="parent session not found") from None
    existing = await store.get_delegation_task_by_operation(
        payload.clientMessageId, user_id=user_id
    )
    if existing is not None:
        if not existing.get("child_session_id"):
            raise HTTPException(
                status_code=409,
                detail={"code": "delegation_outcome_unknown", "message": "该委派已经发出但尚未确认目标会话，禁止重复执行。"},
            )
        try:
            session = await store.get_session(existing["child_session_id"], user_id=user_id)
        except KeyError:
            raise HTTPException(
                status_code=409,
                detail={"code": "delegation_outcome_unknown", "message": "目标会话状态尚未同步，禁止重复执行。"},
            ) from None
        directory = await discover_workers(store, manager, user_id=user_id)
        selected = next(
            (
                worker for worker in directory.workers
                if worker.connectorId == existing["connector_id"]
                and worker.runtimeId == existing["runtime_id"]
            ),
            None,
        )
        if selected is None:
            raise HTTPException(status_code=409, detail="worker is no longer discoverable")
        return DelegationDispatchResponse(
            status=existing["status"],
            delegationId=existing["id"],
            worker=selected,
            session=session.model_dump(mode="json"),
            connectorResult=existing.get("result") or {},
            result=existing.get("result"),
            error=existing.get("error"),
        )
    directory = await discover_workers(
        store,
        manager,
        user_id=user_id,
        project=payload.project,
        capabilities=payload.capabilities,
        source_connector_id=payload.sourceConnectorId,
    )
    selected = next((worker for worker in directory.workers if worker.available), None)
    if selected is None:
        raise HTTPException(status_code=409, detail={
            "code": "no_delegation_worker",
            "message": "没有满足项目、能力和容量条件的在线 Worker。",
        })
    if payload.parentSessionId is not None:
        parent = await store.get_session(payload.parentSessionId, user_id=user_id)
        if parent.connectorId == selected.connectorId:
            raise HTTPException(status_code=409, detail={
                "code": "delegation_recursion_blocked",
                "message": "父会话所在设备不能再次作为自己的委派目标。",
            })
    reservation_id = await store.reserve_delegation_worker(
        user_id=user_id,
        connector_id=selected.connectorId,
        runtime_id=selected.runtimeId,
        operation_id=payload.clientMessageId,
        slots=selected.slots,
    )
    if reservation_id is None:
        raise HTTPException(status_code=409, detail={
            "code": "delegation_capacity_changed",
            "message": "Worker 容量在派发前发生变化，请重试。",
        })
    task_id: str | None = None
    try:
        task_id = await store.create_delegation_task(
            user_id=user_id,
            operation_id=payload.clientMessageId,
            connector_id=selected.connectorId,
            runtime_id=selected.runtimeId,
            project_key=payload.project,
            capabilities=payload.capabilities,
            content=payload.content,
            parent_session_id=payload.parentSessionId,
        )
        request = SessionCreateAndStartRequest(
            connectorId=selected.connectorId,
            projectId=payload.targetProjectId,
            runtime=selected.runtime,
            runtimeId=selected.runtimeId,
            title=payload.title,
            content=payload.content,
            clientMessageId=payload.clientMessageId,
        )
        result = await run_service.create_and_start_session(request, user_id=user_id)
    except SessionRunError as exc:
        detail = exc.detail if isinstance(exc.detail, dict) else {"message": str(exc.detail)}
        unknown = bool(detail.get("resultUnknown") or detail.get("code") in {"message_outcome_unknown", "connector_timeout"})
        if task_id is not None:
            await store.update_delegation_task(task_id, status="unknown" if unknown else "failed", error=detail)
        await store.release_delegation_reservation(reservation_id)
        raise HTTPException(status_code=exc.status_code, detail=exc.detail) from exc
    except TimeoutError:
        if task_id is not None:
            await store.update_delegation_task(
                task_id, status="unknown",
                error={"code": "connector_timeout", "message": "Connector did not confirm dispatch."},
            )
        await store.release_delegation_reservation(reservation_id)
        raise HTTPException(
            status_code=504,
            detail={"code": "connector_timeout", "message": "Connector did not confirm dispatch; do not retry automatically."},
        ) from None
    except Exception:
        if task_id is None:
            concurrent = await store.get_delegation_task_by_operation(
                payload.clientMessageId, user_id=user_id
            )
            if concurrent is not None:
                raise HTTPException(status_code=409, detail={
                    "code": "delegation_in_progress",
                    "message": "相同委派正在处理，禁止重复执行。",
                }) from None
        if task_id is not None:
            await store.update_delegation_task(
                task_id, status="failed",
                error={"code": "dispatch_failed", "message": "Delegation dispatch failed before confirmation."},
            )
        await store.release_delegation_reservation(reservation_id)
        raise
    child_session = result["session"]
    await store.update_delegation_task(
        task_id, status="dispatched", child_session_id=child_session.id,
        result=result["connectorResult"],
    )
    await store.complete_delegation_reservation(reservation_id, session_id=child_session.id)
    return DelegationDispatchResponse(
        status="dispatched",
        delegationId=task_id,
        worker=selected,
        session=child_session.model_dump(mode="json"),
        connectorResult=result["connectorResult"],
    )

@router.get(SETTINGS_PATH)
async def get_settings(
    connector_id: str, user_id: UserId, store: Database, manager: Presence,
) -> DelegationSettingsResponse:
    try:
        settings, fresh = await store.get_delegation_settings(connector_id, user_id=user_id)
    except KeyError:
        raise HTTPException(status_code=404, detail="connector not found") from None
    online = fresh and (await manager.online_statuses([connector_id])).get(connector_id, False)
    return DelegationSettingsResponse(settings=settings, reporting=online)


@router.put(SETTINGS_PATH)
async def put_settings(
    connector_id: str, payload: DelegationSettings, user_id: UserId, store: Database, manager: Presence,
) -> DelegationSettingsResponse:
    try:
        eligible = {
            item["runtimeId"]
            for item in await store.list_device_runtimes(connector_id, user_id=user_id)
            if item["configured"] and item["runtimeType"] in {"codex", "claude"}
        }
        if any(worker.runtimeId not in eligible for worker in payload.workers):
            raise HTTPException(status_code=422, detail="workers must reference configured Codex or Claude instances on this device")
        await store.save_delegation_settings(connector_id, payload, user_id=user_id)
    except KeyError:
        raise HTTPException(status_code=404, detail="connector not found") from None
    return await get_settings(connector_id, user_id, store, manager)


@router.get("/delegation/workers")
async def list_workers(
    user_id: UserId,
    store: Database,
    manager: Presence,
    project: Annotated[Label | None, Query()] = None,
    capability: Annotated[list[Label] | None, Query(max_length=64)] = None,
    minCpuIdlePercent: Annotated[float, Query(ge=0, le=100)] = 0,
    minMemoryMiB: Annotated[int, Query(ge=0)] = 0,
    sourceConnectorId: Annotated[str | None, Query(max_length=128)] = None,
) -> DelegationDirectory:
    return await discover_workers(
        store, manager, user_id=user_id, project=project, capabilities=capability or (),
        min_memory_mib=minMemoryMiB, min_cpu_idle_percent=minCpuIdlePercent,
        source_connector_id=sourceConnectorId,
    )


@router.post("/delegation/dispatch", response_model=DelegationDispatchResponse)
async def dispatch(
    payload: DelegationDispatchRequest,
    user_id: UserId,
    store: Database,
    manager: Presence,
    run_service: Annotated[SessionRunService, Depends(get_session_run_service)],
) -> DelegationDispatchResponse:
    return await _dispatch_for_user(
        payload, user_id=user_id, store=store, manager=manager, run_service=run_service,
    )


@router.post("/connector/delegation/dispatch", response_model=DelegationDispatchResponse)
async def connector_dispatch(
    payload: DelegationDispatchRequest,
    authorization: Annotated[str | None, Header(alias="Authorization")] ,
    store: Database,
    manager: Presence,
    run_service: Annotated[SessionRunService, Depends(get_session_run_service)],
) -> DelegationDispatchResponse:
    """Dispatch from a local Runtime through its authenticated Connector.

    The Connector credential identifies both the caller and the owning account.
    The Runtime cannot supply or override either value.
    """
    from agent_server.api.connector_ingress import _parse_connector_authorization

    if authorization is None or not authorization.startswith("Connector "):
        raise HTTPException(status_code=401, detail="expected Connector authorization")
    connector_id, connector_token = _parse_connector_authorization(authorization)
    if not await store.verify_connector_token(connector_id, connector_token):
        raise HTTPException(status_code=401, detail="invalid connector credential")
    try:
        parent = await store.get_session(payload.parentSessionId or "", user_id=None)
    except KeyError:
        raise HTTPException(status_code=404, detail="parent session not found") from None
    if parent.connectorId != connector_id:
        raise HTTPException(status_code=403, detail="parent session is not owned by this connector")
    if payload.sourceConnectorId not in (None, connector_id):
        raise HTTPException(status_code=403, detail="source connector mismatch")
    payload = payload.model_copy(update={"sourceConnectorId": connector_id})
    user_id = (await store.get_connector(connector_id)).userId
    return await _dispatch_for_user(
        payload, user_id=user_id, store=store, manager=manager, run_service=run_service,
    )


@router.get("/delegation/tasks")
async def list_tasks(
    user_id: UserId,
    store: Database,
    parentSessionId: Annotated[str | None, Query(max_length=128)] = None,
    limit: Annotated[int, Query(ge=1, le=200)] = 100,
) -> dict:
    return {"tasks": await store.list_delegation_tasks(
        user_id=user_id, parent_session_id=parentSessionId, limit=limit
    )}
