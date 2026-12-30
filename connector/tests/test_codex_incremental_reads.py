"""Exercise native SQLite guards, RPC paging and durable Connector checkpoints."""
import asyncio
import copy
import hashlib
import json
import os
import sqlite3
from dataclasses import asdict
from unittest.mock import AsyncMock

import pytest
from test_codex_runtime import FakeCodexClient, _config

from connector.runtime_protocol import RuntimeInvalidRequestError, SessionState
from connector.runtimes.codex.runtime import CodexRuntime
from connector.runtimes.codex.sdk.runtime_client import CodexThreadTurnsPage
from connector.runtimes.codex.sessions import history_index as codex_history_index
from connector.runtimes.codex.sessions.history_index import read_history_index
from connector.runtimes.codex.sessions.reader import (
    _snapshot_contains_assistant_for_turn,
)
from connector.server.runtime_host import ConnectorRuntimeHost
from connector.server.sync_state import JsonSyncStateStore


class NativeHistory(FakeCodexClient):
    def __init__(self, root, count=240):
        super().__init__()
        self.path = root / "sessions/2026/09/17/thread.jsonl"
        self.path.parent.mkdir(parents=True)
        self.path.write_text(json.dumps({"type": "session_meta", "payload": {
            "id": "thread_1", "history_mode": "paginated"}}) + "\n")
        self.db_path = root / "thread_history_1.sqlite"
        with sqlite3.connect(self.db_path) as db:
            db.executescript("""
                CREATE TABLE thread_history_projection_state (thread_id TEXT, next_rollout_byte_offset INTEGER);
                CREATE TABLE thread_turns (thread_id TEXT, turn_id TEXT, rollout_ordinal INTEGER, status TEXT,
                    error_json TEXT, started_at INTEGER, completed_at INTEGER, duration_ms INTEGER,
                    first_user_item_id TEXT, final_agent_item_id TEXT, rollout_byte_offset INTEGER,
                    rollout_end_ordinal INTEGER, rollout_end_byte_offset INTEGER, root_turn_id TEXT);
                CREATE TABLE thread_items (thread_id TEXT, turn_id TEXT, item_id TEXT, rollout_ordinal INTEGER,
                    created_at_ms INTEGER, item_json TEXT NOT NULL, item_type TEXT NOT NULL DEFAULT '',
                    updated_at_ordinal INTEGER NOT NULL DEFAULT 0, started_at_ms INTEGER, completed_at_ms INTEGER);
            """)
        self.turns = [self.turn(n) for n in range(count)]
        self.revisions = {}
        self.pages = []
        self.on_page = None
        self.persist()

    @staticmethod
    def turn(n):
        return {"id": f"turn_{n}", "status": "completed", "items": [
            {"id": f"item_{n}", "type": "agentMessage", "text": f"answer {n}"}]}

    def persist(self):
        with self.path.open("a") as stream:
            stream.write(json.dumps({"type": "event_msg", "payload": {"type": "test_projection_update"}}) + "\n")
        with sqlite3.connect(self.db_path) as db:
            db.execute("DELETE FROM thread_turns")
            db.execute("DELETE FROM thread_items")
            db.execute("DELETE FROM thread_history_projection_state")
            db.execute("INSERT INTO thread_history_projection_state VALUES (?, ?)", ("thread_1", self.path.stat().st_size))
            for n, turn in enumerate(self.turns):
                db.execute(
                    "INSERT INTO thread_turns "
                    "(thread_id, turn_id, rollout_ordinal, status, started_at, "
                    "completed_at, duration_ms, root_turn_id) "
                    "VALUES (?, ?, ?, ?, 1, 2, 1000, ?)",
                    ("thread_1", turn["id"], n * 100, turn["status"], turn["id"]),
                )
                for pos, item in enumerate(turn["items"]):
                    db.execute(
                        "INSERT INTO thread_items "
                        "(thread_id, turn_id, item_id, rollout_ordinal, "
                        "created_at_ms, item_json, item_type, updated_at_ordinal, "
                        "started_at_ms, completed_at_ms) "
                        "VALUES (?, ?, ?, ?, 1, ?, ?, ?, 1, 2)",
                        (
                            "thread_1",
                            turn["id"],
                            item["id"],
                            n * 100 + pos + 1,
                            json.dumps(item),
                            item["type"],
                            self.revisions.get(item["id"], n * 100 + pos + 1),
                        ),
                    )
        self.ref = {"id": "thread_1", "path": str(self.path), "updatedAt": 1, "historyMode": "paginated"}
        self.results["thread/list"] = {"threads": [self.ref]}
        self.results["thread/read"] = {"thread": {**self.ref, "turns": self.turns}}

    async def list_thread_turns_page(self, thread_id, cursor=None, limit=20):
        self.pages.append(cursor)
        start = int(cursor or 0)
        turns = copy.deepcopy(list(reversed(self.turns))[start:start + limit])
        if self.on_page:
            callback, self.on_page = self.on_page, None
            callback()
        return CodexThreadTurnsPage(tuple(turns), str(start + limit) if start + limit < len(self.turns) else None)


def boot(path, client):
    store = JsonSyncStateStore(path)
    host = ConnectorRuntimeHost("conn_test", AsyncMock(), AsyncMock(), store)
    return CodexRuntime(config=_config(), host=host, client=client), host, store


async def prepare(runtime):
    session = (await runtime.list_sessions())[0]
    return await runtime.prepare_session_timeline_sync(session.session_id, "thread_1")


def test_bounded_snapshot_reads_only_latest_five_turns(tmp_path):
    async def run():
        client = NativeHistory(tmp_path / "native")
        client.list_thread_turns = AsyncMock(
            side_effect=AssertionError("Bounded reads must not hydrate full history")
        )
        runtime, _host, _store = boot(tmp_path / "checkpoint.json", client)
        snapshot = await runtime.get_session_snapshot("session", "thread_1", limit=100)
        assert len(snapshot.items) == 5
        assert client.pages == [None]
        assert [item.content["text"] for item in snapshot.items] == [
            f"answer {n}" for n in range(235, 240)
        ]
        client.list_thread_turns.assert_not_awaited()
    asyncio.run(run())


def test_restart_reads_zero_history_and_append_reads_one_page_with_retry(tmp_path):
    async def run():
        client = NativeHistory(tmp_path / "native")
        runtime, _host, store = boot(tmp_path / "checkpoint.json", client)
        initial = await prepare(runtime)
        assert len(initial.snapshot.items) == 240
        assert len(client.pages) == 48
        await initial.commit()
        store.flush()
        runtime, _host, store = boot(tmp_path / "checkpoint.json", client)
        client.pages.clear()
        unchanged = await prepare(runtime)
        assert unchanged.snapshot is None
        assert client.pages == []
        assert not any(method == "thread/read" for method, _ in client.requests)
        client.turns.append(client.turn(240))
        client.persist()
        added = await prepare(runtime)
        assert len(client.pages) == 1
        assert len(added.snapshot.items) == 1
        assert added.snapshot.items[0].order_seq == 240
        assert added.snapshot.complete is False
        # No ingestion ACK: the durable checkpoint must still describe the old history.
        retry = await prepare(runtime)
        assert retry.snapshot.items == added.snapshot.items
        await retry.commit()
        store.flush()
        runtime, _host, _ = boot(tmp_path / "checkpoint.json", client)
        client.pages.clear()
        assert (await prepare(runtime)).snapshot is None
        assert client.pages == []
    asyncio.run(run())


def test_owned_native_in_progress_turn_is_exposed_as_running_when_index_lags(
    tmp_path,
    monkeypatch,
):
    async def run():
        client = NativeHistory(tmp_path / "native", count=2)
        client.turns[-1]["status"] = "inProgress"
        client.persist()
        with client.path.open("a") as stream:
            stream.write("{}\n")
        os.utime(client.path, (1, 1))
        monkeypatch.setattr(
            codex_history_index,
            "_source_is_open_by_codex",
            lambda _source: True,
        )
        assert read_history_index(client.ref) is None

        runtime, _, _ = boot(tmp_path / "checkpoint.json", client)
        session = (await runtime.list_sessions())[0]
        state = await runtime.get_session_state(
            session.session_id,
            external_session_id="thread_1",
        )

        assert state is not None
        assert state.status == "running"
        assert state.metadata["source"] == "codex.thread_history.state"
        assert state.metadata["turn_id"] == "turn_1"
        assert state.metadata["native_activity_evidence"] == "owner"

    asyncio.run(run())


@pytest.mark.parametrize("stage", ["native_activity", "selections"])
def test_cold_state_read_keeps_a_live_update_that_arrives_while_reading(
    tmp_path,
    monkeypatch,
    stage,
):
    async def run():
        client = NativeHistory(tmp_path / "native", count=1)
        runtime, _, _ = boot(tmp_path / "checkpoint.json", client)
        reader = runtime._session_reader
        session_id = "sess_live"
        external_session_id = "thread_1"
        if stage == "native_activity":
            await reader.session_states.update(
                session_id,
                external_session_id,
                status="idle",
            )

        async def record_live_state() -> None:
            await reader.session_states.update(
                session_id,
                external_session_id,
                status="running",
                metadata={"turn_id": "turn_live"},
            )

        async def read_native_activity(_reader, _external_session_id):
            if stage == "native_activity":
                await record_live_state()

        async def read_session_selections(_reader, _external_session_id):
            await record_live_state()
            return {}

        monkeypatch.setattr(
            type(reader),
            "_read_native_activity",
            read_native_activity,
        )
        monkeypatch.setattr(
            type(reader),
            "_read_session_selections",
            read_session_selections,
        )

        state = await reader.get_session_state(
            session_id,
            external_session_id,
        )

        assert state is not None
        assert state == SessionState(
            session_id=session_id,
            external_session_id=external_session_id,
            runtime="codex",
            status="running",
            metadata={"turn_id": "turn_live"},
        )

    asyncio.run(run())


def test_stale_unowned_native_in_progress_turn_is_exposed_as_idle(tmp_path):
    async def run():
        client = NativeHistory(tmp_path / "native", count=2)
        client.turns[-1]["status"] = "inProgress"
        client.persist()
        os.utime(client.path, (1, 1))

        runtime, _, _ = boot(tmp_path / "checkpoint.json", client)
        session = (await runtime.list_sessions())[0]
        state = await runtime.get_session_state(
            session.session_id,
            external_session_id="thread_1",
        )

        assert state is not None
        assert state.status == "idle"
        assert state.metadata["source"] == "codex.thread_history.state"
        assert state.metadata["turn_id"] == "turn_1"
        assert state.metadata["native_status"] == "inProgress"

    asyncio.run(run())


@pytest.mark.parametrize("mutation", ["old_edit", "old_tool_edit", "delete_turn", "delete_item", "reorder", "unfinished", "invalid_checkpoint"])
def test_incremental_checkpoint_matches_full_projection_after_mutation(tmp_path, mutation):
    async def run():
        client = NativeHistory(tmp_path / "native", count=65)
        if mutation in {"old_tool_edit", "delete_item"}:
            client.turns[5]["items"].append({"id": "tool", "type": "commandExecution", "command": "echo hi", "status": "completed", "aggregatedOutput": "hi"})
        if mutation == "unfinished":
            client.turns[-1]["status"] = "inProgress"
        client.persist()
        runtime, host, store = boot(tmp_path / "checkpoint.json", client)
        initial = await prepare(runtime)
        await initial.commit()
        store.flush()
        runtime, host, _ = boot(tmp_path / "checkpoint.json", client)
        client.pages.clear()
        if mutation == "old_edit":
            client.turns[5]["items"][0]["text"] = "edited old response"
            client.revisions["item_5"] = 99999
        elif mutation == "old_tool_edit":
            client.turns[5]["items"][-1]["aggregatedOutput"] = "changed old tool output"
            client.revisions["tool"] = 99999
        elif mutation == "delete_turn":
            client.turns.pop(5)
        elif mutation == "delete_item":
            client.turns[5]["items"].pop()
        elif mutation == "reorder":
            client.turns[3], client.turns[4] = client.turns[4], client.turns[3]
        elif mutation == "unfinished":
            client.turns[-1]["items"][0]["text"] = "finished"
            client.turns[-1]["status"] = "completed"
            client.revisions["item_64"] = 99999
        else:
            checkpoint = await host.sync_state_read("codex/timeline-sync/thread_1")
            checkpoint["readState"]["counts"] = {}
            await host.sync_state_write("codex/timeline-sync/thread_1", checkpoint)
        client.persist()
        delta = await prepare(runtime)
        if mutation.startswith("delete"):
            assert delta.snapshot.complete is True
        await delta.commit()
        session = (await runtime.list_sessions())[0]
        full = await runtime.get_session_snapshot(session.session_id, "thread_1")
        expected = {item.id: hashlib.sha256(json.dumps(asdict(item), sort_keys=True, ensure_ascii=False, separators=(",", ":")).encode()).hexdigest()
                    for item in full.items if item.type not in {"turn.start", "turn.end"}}
        assert (await host.sync_state_read("codex/timeline-sync/thread_1"))["items"] == expected
        if mutation in {"old_edit", "old_tool_edit"}:
            assert len(client.pages) > 1, "a tail-only heuristic missed an older mutation"
    asyncio.run(run())


@pytest.mark.parametrize("problem", ["schema", "lag", "fork", "missing_file"])
def test_unknown_or_stale_native_index_falls_back_to_full_rpc(tmp_path, problem):
    async def run():
        client = NativeHistory(tmp_path / "native", count=5)
        if problem == "schema":
            with sqlite3.connect(client.db_path) as db:
                db.execute("DROP TABLE thread_items")
        elif problem == "lag":
            with client.path.open("a") as stream:
                stream.write("{}\n")
        elif problem == "fork":
            client.path.write_text(json.dumps({"type": "session_meta", "payload": {
                "id": "thread_1", "history_mode": "paginated", "history_base": {"source_thread_id": "parent"}}}) + "\n")
            client.persist()
        else:
            client.path.unlink()
        assert read_history_index(client.ref) is None
        runtime, _, _ = boot(tmp_path / "checkpoint.json", client)
        result = await prepare(runtime)
        assert len(result.snapshot.items) == 5
        assert client.pages == []
        assert any(method == "thread/read" for method, _ in client.requests)
    asyncio.run(run())


def test_unsupported_paginated_history_read_uses_native_sqlite(tmp_path):
    async def run():
        client = NativeHistory(tmp_path / "native", count=3)
        original_read = client.read_thread

        async def read_thread(thread_id, include_turns=True):
            if include_turns:
                raise RuntimeInvalidRequestError(
                    "Codex app-server does not support full thread history for this thread"
                )
            return await original_read(thread_id, include_turns=include_turns)

        async def list_thread_turns_page(thread_id, cursor=None, limit=20):
            raise RuntimeInvalidRequestError(
                "Codex app-server does not support thread/turns/list"
            )

        client.read_thread = read_thread
        client.list_thread_turns_page = list_thread_turns_page
        runtime, _, _ = boot(tmp_path / "checkpoint.json", client)

        result = await prepare(runtime)

        assert result.snapshot is not None
        assert result.snapshot.metadata == {
            "source": "codex.thread_history.sqlite"
        }
        assert [
            item.content["text"]
            for item in result.snapshot.items
            if item.type == "message" and item.role == "assistant"
        ] == ["answer 0", "answer 1", "answer 2"]

    asyncio.run(run())


def test_history_changing_between_pages_does_not_commit_checkpoint(tmp_path):
    async def run():
        client = NativeHistory(tmp_path / "native")
        runtime, host, _ = boot(tmp_path / "checkpoint.json", client)
        client.on_page = lambda: client.persist()
        with pytest.raises(RuntimeError, match="changed while reading"):
            await prepare(runtime)
        assert await host.sync_state_read("codex/timeline-sync/thread_1") is None
        result = await prepare(runtime)
        assert len(result.snapshot.items) == 240
    asyncio.run(run())


def test_active_turn_without_assistant_output_does_not_look_complete(tmp_path):
    async def run():
        client = NativeHistory(tmp_path / "native", count=2)
        client.turns[-1]["status"] = "inProgress"
        client.turns[-1]["items"] = [
            {
                "id": "user_1",
                "type": "userMessage",
                "role": "user",
                "text": "pending",
            }
        ]
        client.persist()

        runtime, host, _ = boot(tmp_path / "checkpoint.json", client)
        await runtime.list_sessions()
        prepared = await prepare(runtime)

        assert prepared.snapshot is not None
        assert not _snapshot_contains_assistant_for_turn(
            prepared.snapshot,
            "turn_1",
        )
        await prepared.commit()
        assert await host.sync_state_read("codex/timeline-sync/thread_1") is None

    asyncio.run(run())


def test_active_turn_checkpoint_is_committed_after_assistant_output_arrives(tmp_path):
    async def run():
        client = NativeHistory(tmp_path / "native", count=2)
        client.turns[-1]["status"] = "inProgress"
        client.turns[-1]["items"] = [
            {
                "id": "user_1",
                "type": "userMessage",
                "role": "user",
                "text": "pending",
            }
        ]
        client.persist()

        runtime, host, _ = boot(tmp_path / "checkpoint.json", client)
        await runtime.list_sessions()
        pending = await prepare(runtime)
        await pending.commit()
        assert await host.sync_state_read("codex/timeline-sync/thread_1") is None

        client.turns[-1]["items"].append(
            {
                "id": "assistant_1",
                "type": "agentMessage",
                "role": "assistant",
                "text": "done",
            }
        )
        client.turns[-1]["status"] = "completed"
        client.persist()

        completed = await prepare(runtime)
        assert completed.snapshot is not None
        assert any(item.role == "assistant" for item in completed.snapshot.items)
        await completed.commit()
        checkpoint = await host.sync_state_read("codex/timeline-sync/thread_1")
        assert checkpoint is not None
        assistant_item = next(
            item for item in completed.snapshot.items if item.role == "assistant"
        )
        assert assistant_item.id in checkpoint["items"]

    asyncio.run(run())
