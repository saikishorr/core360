package com.core360.core360.signals

import android.app.Activity

object NotificationCapture {
    const val available = false
    fun hasAccess(activity: Activity): Boolean {
        return false
    }
}
