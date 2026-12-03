package com.agentsanywhere.app.feature.sessiondetail

import com.agentsanywhere.app.api.ApiException
import java.io.IOException

internal fun messageDeliveryIsUncertain(error: Throwable): Boolean {
    if (error is SteerRejected) return error.code?.endsWith("_outcome_unknown") == true
    if (error is ApiException) {
        val status = error.statusCode
        return error.errorCode?.endsWith("_outcome_unknown") == true ||
            status == 408 || (status != null && status >= 500) ||
            (status == null && error.cause is IOException)
    }
    return error is IOException
}
