# Agent delegation: worker discovery
This contract covers discovery only. It does not grant permission to start a
turn, access a checkout, or send conversation contents to another device.

A Connector may include a version `2` `delegation` object in
`connector.heartbeat` with `cpuIdlePercent` (0-100), `availableMemoryMiB`
(nonnegative integer), and `runtimes` (up to 64 running Codex or Claude
instances, each with a unique `runtimeId` and a `runtime` type). Do not send
checkout paths, environment variables, or credentials. Reports expire 60
seconds after receipt. Connectors without version 2 telemetry are not eligible.

Device owners use `GET` and `PUT /api/v2/connectors/{connectorId}/delegation-settings`.
`PUT` replaces `{slots, workers}`. `slots` is the configured device concurrency
budget (1-64, default 1). Each entry in `workers` contains `runtimeId`, `name`,
`capabilities` (optional tags), and `projects` (one or more explicit,
account-local cross-device project keys). The server validates that each
instance is configured and belongs to the device, and derives its type.
There can be at most one worker per instance; an empty list disables discovery.
Both methods return `{settings, reporting}`, with `reporting` indicating
whether the online device has a fresh compatible report. Settings can be saved
while offline and take effect without restarting the Connector. Previous
environment-based preview registrations are not used.

Authenticated clients can call
`GET /api/v2/delegation/workers` with optional `project`, repeated `capability`,
`minMemoryMiB`, `minCpuIdlePercent`, and `sourceConnectorId` query parameters. All required tags must
match. Only live workers on the authenticated account with fresh reports are
returned; workers with no free slots or insufficient CPU or memory remain visible
but are marked `available: false`. The server returns `workers`, each including
the registered fields plus `id` (equal to `runtimeId`), `runtime`,
`connectorId`, `deviceName`, and reported capacity. The server matches the
registered instances to the report and subtracts known active AA runs from
each device's configured slots.
Sort available workers first, then by free slots, available memory, idle CPU,
source-device preference, connector ID, and worker ID. The directory is advisory:
capacity can change after discovery and does not reserve a slot.

Authenticated callers may use `POST /api/v2/delegation/dispatch` with an
explicit `targetProjectId`, `project`, required `capabilities`, task `content`,
and idempotent `clientMessageId`. The server rechecks the directory, reserves
one device slot, creates a session on the selected Runtime, and sends the task
once. A changed capacity returns `409 delegation_capacity_changed`; automatic
retry is intentionally not performed. The response contains the remote
session and Connector acknowledgement. Every dispatch is persisted as a task
with a stable `delegationId`. Repeating the same `clientMessageId` returns the
existing task and never starts another session. Connector timeout is recorded
as `unknown` and is not retried.

`parentSessionId` is optional. When present, it must belong to the authenticated
account. The child session's terminal state is recorded and a bounded system
timeline item is written to the parent session. A child task cannot use the
parent's connector as its target.

`GET /api/v2/delegation/tasks` returns the authenticated user's task records;
`parentSessionId` filters tasks for one parent session.
