from __future__ import annotations

from dataclasses import dataclass

from connector.runtime_protocol import RuntimeTimelineItem, RuntimeTimelineSnapshot
from connector.runtime_protocol.host import RuntimeHostClient
from connector.runtimes.claude.sessions.cache import ClaudeSessionStore


@dataclass(slots=True)
class ClaudeTimelineActivityHandler:
    host: RuntimeHostClient
    session_store: ClaudeSessionStore

    async def timeline_item_upsert(self, item: RuntimeTimelineItem) -> None:
        self.session_store.record_timeline_item(item)
        session = self.session_store.get(item.session_id)
        revision = session.timeline_revision if session is not None else None
        await self.host.timeline_item_upsert(item)
        self.session_store.mark_synced(item.session_id, revision=revision)

    async def timeline_sync(
        self,
        snapshot: RuntimeTimelineSnapshot,
        *,
        source: str,
    ) -> None:
        await self.host.timeline_sync(
            session_id=snapshot.session_id,
            runtime=snapshot.runtime,
            external_session_id=snapshot.external_session_id,
            items=snapshot.items,
            complete=snapshot.complete,
            metadata={
                **dict(snapshot.metadata),
                "source": source,
            },
        )
