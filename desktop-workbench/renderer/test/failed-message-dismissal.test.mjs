import assert from "node:assert/strict"
import test from "node:test"
import { registerSource } from "./helpers/onboarding-source.mjs"

const hooks = registerSource()
const {
  createFailedMessageDismissalStore,
  failedMessageDismissalIds,
  filterDismissedFailedUserMessages,
} = await import("../src/components/session/failed-message-dismissal.ts")
const {
  buildOptimisticUserMessage,
  markOptimisticItemFailed,
} = await import("../src/components/session/optimistic-timeline.ts")

function memoryStorage() {
  const values = new Map()
  return {
    values,
    getItem(key) { return values.get(key) ?? null },
    setItem(key, value) { values.set(key, String(value)) },
    removeItem(key) { values.delete(key) },
  }
}

function message({
  id = "server-failed",
  role = "user",
  status = "failed",
  clientMessageId = "client-1",
  error = "session is running",
} = {}) {
  return {
    id,
    sessionId: "session-a",
    type: "message",
    status,
    role,
    content: { text: "hello", error },
    source: clientMessageId ? { runtime: "codex", clientMessageId } : { runtime: "codex" },
    orderSeq: 1,
    revision: 1,
    contentHash: id,
    updatedSeq: 1,
    createdAt: "2026-12-22T00:00:00Z",
    updatedAt: "2026-12-22T00:00:00Z",
    completedAt: null,
  }
}

test("仅隐藏匹配的失败用户消息，不影响成功消息、助手消息或其他失败", () => {
  const failed = message()
  const sameAttempt = message({ id: "server-failed-2", clientMessageId: "client-1" })
  const assistantFailed = message({ id: "assistant-failed", role: "assistant", clientMessageId: "client-1" })
  const successful = message({ id: "successful", status: "done", clientMessageId: "client-1" })
  const unrelated = message({ id: "unrelated", clientMessageId: "client-2" })
  const items = [failed, sameAttempt, assistantFailed, successful, unrelated]

  assert.equal(filterDismissedFailedUserMessages(items, new Set()), items)
  assert.deepEqual(
    filterDismissedFailedUserMessages(items, new Set(["server-failed"])).map((item) => item.id),
    ["server-failed-2", "assistant-failed", "successful", "unrelated"],
  )
  assert.deepEqual(
    filterDismissedFailedUserMessages(items, new Set(["client-1"])).map((item) => item.id),
    ["assistant-failed", "successful", "unrelated"],
  )
})

test("本机失败发送同时记录乐观消息 ID 和 clientMessageId", () => {
  const pending = buildOptimisticUserMessage({
    sessionId: "session-a",
    clientMessageId: "client-1",
    text: "hello",
    attachments: [],
    items: [],
    nextSeq: 0,
  })
  const failed = markOptimisticItemFailed(pending, "network unavailable")
  assert.deepEqual(failedMessageDismissalIds(failed), [failed.id, "client-1"])
  assert.deepEqual(failedMessageDismissalIds(message({ status: "done" })), [])
})

test("隐藏记录按账号作用域和会话隔离，并可跨实例恢复", () => {
  const storage = memoryStorage()
  const scopeA = JSON.stringify(["https://server-a.example", "user-a"])
  const scopeB = JSON.stringify(["https://server-a.example", "user-b"])
  const store = createFailedMessageDismissalStore(scopeA, storage)
  store.add("session-a", ["server-failed", "client-1"])

  const reopened = createFailedMessageDismissalStore(scopeA, storage)
  assert.deepEqual([...reopened.read("session-a")].sort(), ["client-1", "server-failed"])
  assert.equal(reopened.read("session-b").size, 0)
  assert.equal(createFailedMessageDismissalStore(scopeB, storage).read("session-a").size, 0)

  reopened.remove("session-a", ["server-failed"])
  assert.deepEqual([...reopened.read("session-a")], ["client-1"])
})

test("本地会话绑定为服务端会话时迁移隐藏记录", () => {
  const storage = memoryStorage()
  const store = createFailedMessageDismissalStore("scope", storage)
  store.add("local-session", ["client-1"])
  store.move("local-session", "server-session")

  assert.equal(store.read("local-session").size, 0)
  assert.deepEqual([...store.read("server-session")], ["client-1"])
})

test("存储不可用时仍可在当前进程内隐藏和恢复消息", () => {
  const unavailable = {
    getItem() { throw new Error("blocked") },
    setItem() { throw new Error("blocked") },
    removeItem() { throw new Error("blocked") },
  }
  const store = createFailedMessageDismissalStore("scope", unavailable)
  store.add("session-a", ["client-1"])
  assert.deepEqual([...store.read("session-a")], ["client-1"])
  store.remove("session-a", ["client-1"])
  assert.equal(store.read("session-a").size, 0)
})

test.after(() => hooks.deregister())
