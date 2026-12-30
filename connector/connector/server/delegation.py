import psutil

from connector.runtime_protocol.supervisor import RuntimeSupervisor


def sample_capacity(supervisor: RuntimeSupervisor) -> dict:
    runtimes = [
        {"runtimeId": runtime_id, "runtime": entry.runtime_type}
        for runtime_id in supervisor.runtimes
        if (entry := supervisor.entry_or_none(runtime_id)) is not None
        and entry.status == "running"
        and entry.runtime_type in {"codex", "claude"}
    ]
    return {
        "version": 2,
        "cpuIdlePercent": 100.0 - psutil.cpu_percent(),
        "availableMemoryMiB": psutil.virtual_memory().available // (1024 * 1024),
        "runtimes": runtimes[:64],
    }
