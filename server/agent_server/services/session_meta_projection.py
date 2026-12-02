from __future__ import annotations

import asyncio
from typing import Any, Protocol

from agent_server.core.capabilities import (
    SESSION_RENAME,
    capability_is_usable,
)
from agent_server.core.models import SessionView
from agent_server.core.protocol import ProtocolCapabilitySet
from agent_server.services.connector_presence import (
    ConnectorPresencePort,
    connector_online_statuses,
)
from agent_server.services.effective_capabilities import (
    derive_session_effective_capabilities,
)
from agent_server.services.session_runtime_state_cache import SessionRuntimeStateCache


class SessionCapabilitySource(Protocol):
    async def get_protocol_capabilities(
        self,
        connector_id: str,
        *,
        user_id: str | None = None,
    ) -> dict[str, Any]: ...


async def project_session_meta_for_dashboard(
    presence: ConnectorPresencePort,
    runtime_state_cache: SessionRuntimeStateCache,
    sessions: list[SessionView],
    *,
    capability_store: SessionCapabilitySource | None = None,
    user_id: str | None = None,
) -> list[SessionView]:
    connector_statuses = await connector_online_statuses(
        presence, [session.connectorId for session in sessions]
    )
    runtime_states = await runtime_state_cache.get_many([session.id for session in sessions])
    capability_sets: dict[str, ProtocolCapabilitySet | None] = {}
    if capability_store is not None and sessions:
        connector_ids = sorted({session.connectorId for session in sessions})

        async def read_capabilities(
            connector_id: str,
        ) -> tuple[str, ProtocolCapabilitySet | None]:
            try:
                raw = await capability_store.get_protocol_capabilities(
                    connector_id,
                    user_id=user_id,
                )
                return connector_id, ProtocolCapabilitySet.model_validate(raw)
            except (KeyError, ValueError):
                return connector_id, None

        capability_sets = dict(await asyncio.gather(*(
            read_capabilities(connector_id) for connector_id in connector_ids
        )))

    projected_sessions: list[SessionView] = []
    for session in sessions:
        connector_status = (
            "online" if connector_statuses.get(session.connectorId, False) else "offline"
        )
        projected = session.model_copy(update={"connectorStatus": connector_status})
        runtime_state = runtime_states.get(session.id)
        if runtime_state is not None:
            projected = projected.model_copy(
                update={
                    "externalSessionId": (
                        runtime_state.externalSessionId
                        or projected.externalSessionId
                    ),
                    "status": runtime_state.status,
                }
            )
        capabilities = capability_sets.get(session.connectorId)
        if capabilities is not None:
            effective = derive_session_effective_capabilities(
                session=projected,
                runtime_capabilities=capabilities,
            )
            projected = projected.model_copy(
                update={
                    "canRename": capability_is_usable(effective, SESSION_RENAME),
                }
            )
        projected_sessions.append(projected)
    return projected_sessions
