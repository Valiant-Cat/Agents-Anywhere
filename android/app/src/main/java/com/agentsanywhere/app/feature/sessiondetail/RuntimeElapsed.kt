package com.agentsanywhere.app.feature.sessiondetail

import java.util.Locale

internal fun runtimeElapsedSeconds(startedAtMillis: Long, nowMillis: Long): Long =
    ((nowMillis - startedAtMillis).coerceAtLeast(0L)) / 1000L

internal fun latestUserMessageStartedAtMillis(messages: List<TimelineMessage>): Long? =
    messages.asReversed()
        .firstOrNull { it.author == MessageAuthor.User && !it.optimistic }
        ?.createdAt
        ?.let(::parseInstant)
        ?.toEpochMilli()

internal fun formatRuntimeElapsedClock(totalSeconds: Long): String {
    val safeSeconds = totalSeconds.coerceAtLeast(0L)
    val hours = safeSeconds / 3600L
    val minutes = (safeSeconds % 3600L) / 60L
    val seconds = safeSeconds % 60L
    return if (hours > 0) {
        String.format(Locale.ROOT, "%d:%02d:%02d", hours, minutes, seconds)
    } else {
        String.format(Locale.ROOT, "%d:%02d", minutes, seconds)
    }
}
