import assert from "node:assert/strict"
import test from "node:test"

import {
  latestUserMessageStartedAt,
  runtimeElapsedParts,
} from "../src/components/session/session-runtime-elapsed.ts"
import {
  latestUserMessageStartedAt as latestDesktopUserMessageStartedAt,
} from "../../desktop-workbench/renderer/src/components/session/session-runtime-elapsed.ts"

test("运行用时从最近一条用户消息开始，并忽略无效时间", () => {
  const items = [
    { type: "message", role: "user", createdAt: "2026-01-01T00:00:00Z" },
    { type: "message", role: "assistant", createdAt: "2026-01-01T00:00:02Z" },
    { type: "message", role: "user", createdAt: "2026-01-01T00:00:05Z" },
    { id: "optimistic-message:queued", type: "message", role: "user", createdAt: "2026-01-01T00:00:07Z", source: {} },
    { type: "tool", role: "tool", createdAt: "2026-01-01T00:00:06Z" },
  ]
  assert.equal(latestUserMessageStartedAt(items), Date.parse("2026-01-01T00:00:05Z"))
  assert.equal(latestDesktopUserMessageStartedAt(items), Date.parse("2026-01-01T00:00:05Z"))
  assert.equal(latestUserMessageStartedAt([{ type: "message", role: "user", createdAt: "invalid" }]), null)
})

test("运行用时按秒、分、小时拆分且不会出现负数", () => {
  assert.deepEqual(runtimeElapsedParts(-5_000), { hours: 0, minutes: 0, seconds: 0 })
  assert.deepEqual(runtimeElapsedParts(4_900), { hours: 0, minutes: 0, seconds: 4 })
  assert.deepEqual(runtimeElapsedParts(65_000), { hours: 0, minutes: 1, seconds: 5 })
  assert.deepEqual(runtimeElapsedParts(3_725_000), { hours: 1, minutes: 2, seconds: 5 })
})
