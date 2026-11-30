package com.core360.core360

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.BroadcastReceiver
import android.net.Uri
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetBackgroundIntent
import java.net.URLEncoder

object WidgetUris {
    fun build(action: String, params: Map<String, String> = emptyMap()): String {
        require(action.matches(Regex("[a-z][a-z0-9/-]*")))
        return "core360://$action" + if (params.isEmpty()) "" else params.entries.joinToString("&", "?") {
            URLEncoder.encode(it.key, "UTF-8") + "=" + URLEncoder.encode(it.value, "UTF-8")
        }
    }
}

class WidgetNoopReceiver : BroadcastReceiver() { override fun onReceive(context: Context, intent: Intent) {} }
fun widgetLaunch(context: Context, uri: String): PendingIntent {
    if (!context.getSharedPreferences("HomeWidgetPreferences", Context.MODE_PRIVATE).getBoolean("widget_active", false))
        return PendingIntent.getBroadcast(context, 0, Intent(context, WidgetNoopReceiver::class.java), PendingIntent.FLAG_IMMUTABLE)
    return HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java, Uri.parse(uri))
}
fun widgetBackground(context: Context, uri: String): PendingIntent =
    HomeWidgetBackgroundIntent.getBroadcast(context, Uri.parse(uri))
