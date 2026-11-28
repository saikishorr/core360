package com.core360.core360.signals

import android.app.Activity
import android.content.ComponentName
import android.provider.Settings

object NotificationCapture {
    const val available = true
    fun hasAccess(activity: Activity): Boolean {
        val enabled = Settings.Secure.getString(activity.contentResolver, "enabled_notification_listeners") ?: return false
        val me = ComponentName(activity, PaymentNotificationListener::class.java).flattenToString()
        return enabled.split(':').any { it == me }
    }
}
