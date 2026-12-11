package com.agentsanywhere.app.feature.sessiondetail

import com.agentsanywhere.app.api.ApiException
import java.io.IOException
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class MessageDeliveryTest {
    @Test
    fun 网络超时与未知结果不能证明消息未接收() {
        assertTrue(messageDeliveryIsUncertain(IOException("超时")))
        assertTrue(messageDeliveryIsUncertain(ApiException("超时", statusCode = 408)))
        assertTrue(messageDeliveryIsUncertain(ApiException("服务异常", statusCode = 503)))
        assertTrue(messageDeliveryIsUncertain(ApiException("结果未知", statusCode = 409, errorCode = "message_outcome_unknown")))
        assertTrue(messageDeliveryIsUncertain(SteerRejected("结果未知", "steer_outcome_unknown")))
        assertFalse(messageDeliveryIsUncertain(ApiException("拒收", statusCode = 409)))
        assertFalse(messageDeliveryIsUncertain(SteerRejected("回合已结束", "turn_ended")))
    }

    @Test
    fun 用户消息交付状态映射到气泡左侧图标() {
        assertEquals(UserMessageDeliveryVisual.Sending, message("pending", optimistic = true).userMessageDeliveryVisual())
        assertEquals(UserMessageDeliveryVisual.Uncertain, message("uncertain", optimistic = true).userMessageDeliveryVisual())
        assertEquals(UserMessageDeliveryVisual.Failed, message("failed", optimistic = true).userMessageDeliveryVisual())
        assertEquals(UserMessageDeliveryVisual.Failed, message("failed").userMessageDeliveryVisual())
        assertEquals(UserMessageDeliveryVisual.Sent, message("done").userMessageDeliveryVisual())
    }

    private fun message(status: String, optimistic: Boolean = false) = TimelineMessage(
        id = "message",
        author = MessageAuthor.User,
        text = "测试消息",
        status = status,
        optimistic = optimistic,
    )
}
