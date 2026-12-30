from __future__ import annotations

from typing import Annotated, Literal

from pydantic import BaseModel, ConfigDict, Field, model_validator

REPORT_TTL_SECONDS = 60

Label = Annotated[str, Field(min_length=1, max_length=128, pattern=r"^[a-zA-Z0-9._:-]+$")]


class ReportedRuntime(BaseModel):
    model_config = ConfigDict(extra="forbid")

    runtimeId: Label
    runtime: Literal["codex", "claude"]


class WorkerRegistration(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)

    runtimeId: Label
    name: str = Field(min_length=1, max_length=128)
    capabilities: list[Label] = Field(default_factory=list, max_length=64)
    projects: list[Label] = Field(min_length=1, max_length=64)


class DelegationSettings(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)

    slots: int = Field(default=1, ge=1, le=64)
    workers: list[WorkerRegistration] = Field(default_factory=list, max_length=64)

    @model_validator(mode="after")
    def unique_runtime_ids(self) -> DelegationSettings:
        if len({worker.runtimeId for worker in self.workers}) != len(self.workers):
            raise ValueError("worker runtime ids must be unique on a device")
        return self


class DelegationSettingsResponse(BaseModel):
    settings: DelegationSettings
    reporting: bool


class DelegationCapacity(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)

    version: Literal[2]
    cpuIdlePercent: float = Field(ge=0, le=100)
    availableMemoryMiB: int = Field(ge=0)
    runtimes: list[ReportedRuntime] = Field(max_length=64)

    @model_validator(mode="after")
    def unique_runtime_ids(self) -> DelegationCapacity:
        if len({entry.runtimeId for entry in self.runtimes}) != len(self.runtimes):
            raise ValueError("reported runtime ids must be unique on a device")
        return self


class DiscoveredWorker(WorkerRegistration):
    id: Label
    runtimeId: Label
    runtime: Literal["codex", "claude"]
    connectorId: str
    deviceName: str
    cpuIdlePercent: float
    availableMemoryMiB: int
    freeSlots: int
    slots: int
    available: bool


class DelegationDirectory(BaseModel):
    workers: list[DiscoveredWorker]


class DelegationDispatchRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    sourceConnectorId: str | None = None
    project: Label
    capabilities: list[Label] = Field(default_factory=list, max_length=64)
    targetProjectId: str = Field(min_length=1, max_length=128)
    content: str = Field(min_length=1, max_length=100_000)
    title: str | None = Field(default=None, max_length=512)
    clientMessageId: str = Field(min_length=1, max_length=256)
    parentSessionId: str | None = Field(default=None, max_length=128)


class DelegationDispatchResponse(BaseModel):
    status: Literal[
        "reserved",
        "dispatched",
        "running",
        "succeeded",
        "failed",
        "timeout",
        "unknown",
        "cancelled",
    ]
    delegationId: str
    worker: DiscoveredWorker
    session: dict
    connectorResult: dict
    result: dict | None = None
    error: dict | None = None
