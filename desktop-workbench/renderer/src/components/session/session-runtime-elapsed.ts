import type { TimelineItem } from "@/features/dashboard/types"

export type RuntimeElapsedParts = {
  hours: number
  minutes: number
  seconds: number
}

function isOptimisticTimelineItem(item: TimelineItem): boolean {
  return item.id?.startsWith("optimistic-message:") === true || item.source?.optimistic === true
}

export function latestUserMessageStartedAt(items: readonly TimelineItem[]): number | null {
  for (let index = items.length - 1; index >= 0; index -= 1) {
    const item = items[index]
    if (!item || item.type !== "message" || item.role !== "user" || isOptimisticTimelineItem(item)) continue
    const value = Date.parse(item.createdAt)
    if (Number.isFinite(value)) return value
  }
  return null
}

export function runtimeElapsedParts(elapsedMs: number): RuntimeElapsedParts {
  const totalSeconds = Math.max(0, Math.floor(elapsedMs / 1000))
  return {
    hours: Math.floor(totalSeconds / 3600),
    minutes: Math.floor((totalSeconds % 3600) / 60),
    seconds: totalSeconds % 60,
  }
}
