import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import test from "node:test"

for (const path of [
  "../src/components/session-detail.tsx",
  "../../desktop-workbench/renderer/src/components/session-detail.tsx",
]) {
  test(`${path}：窄屏隐藏接收提示，保留执行提示`, () => {
    const source = readFileSync(new URL(path, import.meta.url), "utf8")
    const status = source.slice(
      source.indexOf('{!creationFailed && (runtimeStatus === "waiting"'),
      source.indexOf("{showScrollBottom ?"),
    )
    assert.match(status, /runtimeStatus === "running" \? "flex" : "hidden md:flex"/)
    assert.match(status, /tSession\("runtimePending", \{ runtime: takeoverAgent \}\)/)
    assert.match(status, /tSession\("runtimeWorking", \{ runtime: takeoverAgent \}\)/)
    assert.match(status, /<RuntimeWorkingStatus runtime=\{takeoverAgent\} startedAt=\{runtimeElapsedStartedAt\} \/>/)
  })
}

for (const path of [
  "../src/components/session/session-timeline-entry.tsx",
  "../../desktop-workbench/renderer/src/components/session/session-timeline-entry.tsx",
]) {
  test(`${path}：用户消息发送状态只显示在气泡左侧`, () => {
    const source = readFileSync(new URL(path, import.meta.url), "utf8")
    assert.match(source, /const deliveryIndicator/)
    assert.match(source, /\{deliveryIndicator\}/)
    assert.doesNotMatch(source, /messageSent/)
    assert.doesNotMatch(source, /role="status" className=\{cn\("flex items-center gap-1 text-xs/)
  })
}
