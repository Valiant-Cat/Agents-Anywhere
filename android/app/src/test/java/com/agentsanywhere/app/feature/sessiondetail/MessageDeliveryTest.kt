package com.agentsanywhere.app.feature.sessiondetail

import com.agentsanywhere.app.api.ApiException
import java.io.IOException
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
}
