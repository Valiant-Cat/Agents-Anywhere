package com.agentsanywhere.app.feature.sessiondetail

internal enum class UserMessageDeliveryVisual {
    Sent,
    Sending,
    Uncertain,
    Failed,
}

internal fun TimelineMessage.userMessageDeliveryVisual(): UserMessageDeliveryVisual = when {
    isFailedLocalSend || status == "failed" -> UserMessageDeliveryVisual.Failed
    status == "uncertain" -> UserMessageDeliveryVisual.Uncertain
    optimistic && status == "pending" -> UserMessageDeliveryVisual.Sending
    else -> UserMessageDeliveryVisual.Sent
}
