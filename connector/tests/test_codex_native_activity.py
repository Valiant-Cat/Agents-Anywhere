from __future__ import annotations

import pytest

from connector.runtime_protocol.models import SessionState
from connector.runtimes.codex.sessions import history_index
from connector.runtimes.codex.sessions.history_index import NativeThreadActivity
from connector.runtimes.codex.sessions.reader import reconcile_native_activity


@pytest.mark.parametrize("event,status", [("task_complete", "completed"), ("turn_aborted", "interrupted")])
def test_rollout_fallback_never_ends_a_newer_turn(tmp_path, monkeypatch, event, status):
    import json

    path = tmp_path / "history.jsonl"
    rows = [{"type": "session_meta", "payload": {"id": "thread", "history_base": {"thread_id": "parent"}}},
            {"type": "event_msg", "payload": {"type": event, "turn_id": "ended"}}]
    path.write_text("\n".join(json.dumps(r) for r in rows) + "\n")
    thread = {"id": "thread", "path": str(path)}
    assert history_index.read_thread_activity(thread) == NativeThreadActivity("idle", "ended", status, "terminal")
    with path.open("a") as stream:
        stream.write(json.dumps({"type": "event_msg", "payload": {"type": "task_started", "turn_id": "new"}}) + "\n")
        stream.write(json.dumps({"type": "response_item", "payload": "x" * (300 * 1024)}) + "\n")
    monkeypatch.setattr(history_index, "_source_is_open_by_codex", lambda _: True)
    assert history_index.read_thread_activity(thread) == NativeThreadActivity("running", "new", "inProgress", "owner")
    monkeypatch.setattr(history_index, "_source_is_open_by_codex", lambda _: False)
    assert history_index.read_thread_activity(thread) == NativeThreadActivity("running", "new", "inProgress", "recent")
    monkeypatch.setattr(history_index, "_source_is_recent", lambda _: False)
    assert history_index.read_thread_activity(thread) is None
    monkeypatch.setattr(history_index, "_ROLLOUT_ACTIVITY_TAIL_BYTES", 512 * 1024)
    assert history_index.read_thread_activity(thread) == NativeThreadActivity("idle", "new", "inProgress", "stale")
    assert history_index.read_thread_activity({**thread, "id": "another"}) is None


@pytest.mark.parametrize("status", ["waiting", "waiting_approval", "blocked"])
def test_native_running_promotes_current_interaction(status: str) -> None:
    cached = SessionState(
        session_id="session",
        external_session_id="thread",
        runtime="codex",
        status=status,
        metadata={"turn_id": "current", "notice_id": "interaction"},
    )

    result = reconcile_native_activity(
        session_id="session",
        external_session_id="thread",
        cached=cached,
        native_activity=NativeThreadActivity("running", "current", "inProgress", "owner"),
    )

    assert result is not None
    assert result.status == "running"
    assert result.metadata["turn_id"] == "current"


@pytest.mark.parametrize("status", ["running", "waiting", "waiting_approval", "blocked"])
@pytest.mark.parametrize(
    "native",
    [
        NativeThreadActivity("running", "previous", "inProgress", "owner"),
        NativeThreadActivity("idle", "previous", "inProgress", "stale"),
        NativeThreadActivity("idle", "previous", "completed", "terminal"),
    ],
)
def test_previous_native_turn_cannot_replace_current_turn(
    status: str, native: NativeThreadActivity
) -> None:
    cached = SessionState(
        session_id="session",
        external_session_id="thread",
        runtime="codex",
        status=status,
        metadata={"turn_id": "current", "source": "codex.turn/started"},
    )

    result = reconcile_native_activity(
        session_id="session",
        external_session_id="thread",
        cached=cached,
        native_activity=native,
    )

    # None means the public reader falls back to its cached state.
    effective = result if result is not None else cached
    assert effective.status == status
    assert effective.metadata["turn_id"] == "current"


@pytest.mark.parametrize("evidence", ["stale", "terminal"])
def test_current_native_turn_can_end_running_state(evidence: str) -> None:
    result = reconcile_native_activity(
        session_id="session",
        external_session_id="thread",
        cached=SessionState(
            session_id="session",
            external_session_id="thread",
            runtime="codex",
            status="running",
            metadata={"turn_id": "current"},
        ),
        native_activity=NativeThreadActivity("idle", "current", "completed", evidence),
    )

    assert result is not None
    assert result.status == "idle"
    assert result.metadata["turn_id"] == "current"


def test_new_native_turn_can_promote_idle_cached_state() -> None:
    result = reconcile_native_activity(
        session_id="session",
        external_session_id="thread",
        cached=SessionState(
            session_id="session",
            external_session_id="thread",
            runtime="codex",
            status="idle",
            metadata={"turn_id": "previous"},
        ),
        native_activity=NativeThreadActivity("running", "current", "inProgress", "owner"),
    )

    assert result is not None
    assert result.status == "running"
    assert result.metadata["turn_id"] == "current"
