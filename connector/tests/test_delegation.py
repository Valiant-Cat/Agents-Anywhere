from types import SimpleNamespace

from connector.server.delegation import sample_capacity


def test_reports_only_running_codex_and_claude_runtimes(monkeypatch) -> None:
    monkeypatch.setattr("connector.server.delegation.psutil.cpu_percent", lambda: 32.0)
    monkeypatch.setattr(
        "connector.server.delegation.psutil.virtual_memory",
        lambda: SimpleNamespace(available=2 * 1024**3),
    )
    entries = {
        "running": SimpleNamespace(status="running", runtime_type="codex"),
        "stopped": SimpleNamespace(status="stopped", runtime_type="codex"),
        "wrong-type": SimpleNamespace(status="running", runtime_type="claude"),
        "dsh": SimpleNamespace(status="running", runtime_type="dsh"),
    }
    report = sample_capacity(SimpleNamespace(runtimes=tuple(entries), entry_or_none=entries.get))
    assert report["version"] == 2
    assert report["cpuIdlePercent"] == 68.0
    assert report["availableMemoryMiB"] == 2048
    assert [worker["runtimeId"] for worker in report["runtimes"]] == ["running", "wrong-type"]

    entries.clear()
    report = sample_capacity(SimpleNamespace(runtimes=(), entry_or_none=entries.get))
    assert report["runtimes"] == []
