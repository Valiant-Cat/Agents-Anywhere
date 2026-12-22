import type { TimelineItem } from "@/features/dashboard/types"

import { timelineClientMessageId } from "./optimistic-timeline"

const STORAGE_PREFIX = "aa.failed-message-dismissals.v1:"
const MAX_IDS_PER_SESSION = 512

export type FailedMessageDismissalStorage = Pick<Storage, "getItem" | "setItem" | "removeItem">

export function isFailedUserMessage(item: TimelineItem): boolean {
  return item.type === "message" && item.role === "user" && item.status === "failed"
}

export function failedMessageDismissalIds(item: TimelineItem): string[] {
  if (!isFailedUserMessage(item)) return []
  const ids = new Set<string>()
  if (item.id.length > 0) ids.add(item.id)
  const clientMessageId = timelineClientMessageId(item)
  if (clientMessageId) ids.add(clientMessageId)
  return Array.from(ids)
}

export function filterDismissedFailedUserMessages(
  items: TimelineItem[],
  dismissed: ReadonlySet<string>,
): TimelineItem[] {
  if (dismissed.size === 0) return items
  let filtered: TimelineItem[] | null = null
  for (let index = 0; index < items.length; index++) {
    const item = items[index]!
    if (isFailedUserMessage(item) && failedMessageDismissalIds(item).some((id) => dismissed.has(id))) {
      if (!filtered) filtered = items.slice(0, index)
      continue
    }
    filtered?.push(item)
  }
  return filtered ?? items
}

export type FailedMessageDismissalStore = {
  read: (sessionId: string) => ReadonlySet<string>
  add: (sessionId: string, messageIds: Iterable<string>) => void
  remove: (sessionId: string, messageIds: Iterable<string>) => void
  move: (fromSessionId: string, toSessionId: string) => void
}

function resolveStorage(
  storage: FailedMessageDismissalStorage | null | undefined,
): FailedMessageDismissalStorage | null {
  if (storage !== undefined) return storage
  if (typeof window === "undefined") return null
  try {
    return window.localStorage
  } catch {
    return null
  }
}

function storageKey(scope: string, sessionId: string): string {
  return `${STORAGE_PREFIX}${encodeURIComponent(scope)}:${encodeURIComponent(sessionId)}`
}

function readStoredIds(
  storage: FailedMessageDismissalStorage | null,
  key: string,
): string[] {
  if (!storage) return []
  try {
    const raw = storage.getItem(key)
    if (!raw) return []
    const parsed: unknown = JSON.parse(raw)
    if (!Array.isArray(parsed)) return []
    return parsed.filter((value): value is string => typeof value === "string" && value.length > 0)
  } catch {
    return []
  }
}

function normalizeIds(messageIds: Iterable<string>): string[] {
  const ids: string[] = []
  for (const messageId of messageIds) {
    if (typeof messageId === "string" && messageId.length > 0) ids.push(messageId)
  }
  return ids
}

/** Persists failed user messages the current account chose to hide on this device. */
export function createFailedMessageDismissalStore(
  scope: string,
  storage?: FailedMessageDismissalStorage | null,
): FailedMessageDismissalStore {
  const selectedStorage = resolveStorage(storage)
  const cache = new Map<string, Set<string>>()

  function load(sessionId: string): Set<string> {
    const cached = cache.get(sessionId)
    if (cached) return new Set(cached)
    const loaded = new Set(readStoredIds(selectedStorage, storageKey(scope, sessionId)))
    cache.set(sessionId, loaded)
    return new Set(loaded)
  }

  function save(sessionId: string, ids: Set<string>): void {
    const bounded = Array.from(ids).slice(-MAX_IDS_PER_SESSION)
    cache.set(sessionId, new Set(bounded))
    if (!selectedStorage) return
    try {
      const key = storageKey(scope, sessionId)
      if (bounded.length === 0) selectedStorage.removeItem(key)
      else selectedStorage.setItem(key, JSON.stringify(bounded))
    } catch {
      // Restricted storage falls back to the in-memory cache for this session.
    }
  }

  return {
    read(sessionId) {
      return load(sessionId)
    },
    add(sessionId, messageIds) {
      const ids = normalizeIds(messageIds)
      if (ids.length === 0) return
      const next = load(sessionId)
      let changed = false
      for (const id of ids) {
        if (next.has(id)) continue
        next.add(id)
        changed = true
      }
      if (changed) save(sessionId, next)
    },
    remove(sessionId, messageIds) {
      const ids = normalizeIds(messageIds)
      if (ids.length === 0) return
      const next = load(sessionId)
      let changed = false
      for (const id of ids) {
        if (next.delete(id)) changed = true
      }
      if (changed) save(sessionId, next)
    },
    move(fromSessionId, toSessionId) {
      if (fromSessionId === toSessionId) return
      const source = load(fromSessionId)
      if (source.size === 0) return
      const target = load(toSessionId)
      for (const id of source) target.add(id)
      save(toSessionId, target)
      save(fromSessionId, new Set())
    },
  }
}
