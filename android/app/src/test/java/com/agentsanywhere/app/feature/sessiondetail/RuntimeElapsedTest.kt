package com.agentsanywhere.app.feature.sessiondetail

import org.junit.Assert.assertEquals
import org.junit.Test

class RuntimeElapsedTest {
    @Test
    fun 运行用时不会出现负数并按分钟小时格式化() {
        assertEquals(0L, runtimeElapsedSeconds(2_000L, 1_000L))
        assertEquals(4L, runtimeElapsedSeconds(1_000L, 5_900L))
        assertEquals("1:05", formatRuntimeElapsedClock(65L))
        assertEquals("1:02:05", formatRuntimeElapsedClock(3_725L))
    }

    @Test
    fun 当前任务从最近一条已接收用户消息开始计时() {
        val messages = listOf(
            message("first", MessageAuthor.User, "2026-01-01T00:00:00Z"),
            message("reply", MessageAuthor.Agent, "2026-01-01T00:00:02Z"),
            message("second", MessageAuthor.User, "2026-01-01T00:00:05Z"),
            message("queued", MessageAuthor.User, "2026-01-01T00:00:07Z", optimistic = true),
        )

        assertEquals(1_767_225_605_000L, latestUserMessageStartedAtMillis(messages))
        assertEquals(null, latestUserMessageStartedAtMillis(messages.filterNot { it.author == MessageAuthor.User }))
    }

    private fun message(
        id: String,
        author: MessageAuthor,
        createdAt: String,
        optimistic: Boolean = false,
    ) = TimelineMessage(
        id = id,
        author = author,
        text = id,
        createdAt = createdAt,
        optimistic = optimistic,
    )
}
