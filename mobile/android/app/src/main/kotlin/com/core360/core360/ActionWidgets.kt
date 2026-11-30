package com.core360.core360

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.os.Bundle
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetProvider
import org.json.JSONArray

abstract class ActionWidgetProvider : HomeWidgetProvider() {
    abstract val kind: String
    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: Bundle) {
        onUpdate(context, manager, intArrayOf(id), context.getSharedPreferences("HomeWidgetPreferences", Context.MODE_PRIVATE))
    }
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray, data: SharedPreferences) {
        val active = data.getBoolean("widget_active", false)
        val hidden = data.getBoolean("widget_hidden", false)
        for (id in ids) {
            val views = RemoteViews(context.packageName, R.layout.widget_actions)
            val buttons = mutableListOf<Triple<String, String, Boolean>>()
            val title = if (!active) "Sign in to Core360" else when (kind) {
                "water" -> {
                    buttons.add(Triple("+250 ml", WidgetUris.build("water-add", mapOf("ml" to "250")), true))
                    buttons.add(Triple("+500 ml", WidgetUris.build("water-add", mapOf("ml" to "500")), true))
                    buttons.add(Triple("Undo", WidgetUris.build("water-undo"), true))
                    "Water: " + if (hidden) "Hidden" else data.getString("widget_water", "Open Core360")
                }
                "energy" -> {
                    for (level in 1..5) buttons.add(Triple("$level", WidgetUris.build("energy-save", mapOf("level" to "$level")), true))
                    "Energy: 1 low - 5 high"
                }
                "radio" -> {
                    val enabled = data.getBoolean("widget_radio_enabled", false)
                    if (enabled) {
                        buttons.add(Triple(if (data.getBoolean("media_radio", false) && data.getBoolean("media_playing", false)) "Pause" else "Play", WidgetUris.build("widget-radio", mapOf("action" to "toggle")), false))
                        buttons.add(Triple("Next favourite", WidgetUris.build("widget-radio", mapOf("action" to "next")), false))
                    } else buttons.add(Triple("Turn on live radio", WidgetUris.build("widget-radio"), false))
                    if (!enabled) "Turn on live radio" else if (hidden) "Radio: Hidden" else if (data.getBoolean("media_radio", false)) "LIVE: ${data.getString("media_artist", "")} - ${data.getString("media_title", "")}" else "Live radio"
                }
                else -> {
                    val tiles = try { JSONArray(data.getString("widget_tiles", "[]")) } catch (_: Exception) { JSONArray() }
                    for (i in 0 until minOf(8, tiles.length())) {
                        val tile = tiles.optString(i)
                        val label = tileLabels[tile] ?: continue
                        buttons.add(Triple(label, "core360://$tile", tile.startsWith("water-add")))
                    }
                    "Quick actions: Configure"
                }
            }
            views.setTextViewText(R.id.action_title, title)
            views.setContentDescription(R.id.action_title, title)
            if (active && kind == "quick") views.setOnClickPendingIntent(R.id.action_title, widgetLaunch(context, "core360://settings/widgets"))
            views.removeAllViews(R.id.action_rows)
            val columns = if (kind == "energy") 5 else if (kind == "water") { if (manager.getAppWidgetOptions(id).getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH) < 110) 1 else 3 } else 2
            for (chunk in buttons.chunked(columns)) {
                val row = RemoteViews(context.packageName, R.layout.widget_action_row)
                for ((label, uri, background) in chunk) {
                    val button = RemoteViews(context.packageName, R.layout.widget_action_button)
                    button.setTextViewText(R.id.action_button, label)
                    button.setContentDescription(R.id.action_button, if (kind == "energy") "Save energy level $label of 5" else label)
                    button.setOnClickPendingIntent(R.id.action_button, if (background) widgetBackground(context, uri) else widgetLaunch(context, uri))
                    row.addView(R.id.action_pair, button)
                }
                views.addView(R.id.action_rows, row)
            }
            manager.updateAppWidget(id, views)
        }
    }
    companion object {
        val tileLabels = mapOf("water-add?ml=250" to "Water +250", "life/fitness" to "Start workout", "widget-radio?action=play" to "Play radio", "quickadd" to "Quick add", "widget-expense" to "Log expense", "checkin" to "Energy check-in", "widget-focus" to "Start focus", "recovery/sos" to "SOS", "closeout" to "Close-out")
    }
}
class WaterWidgetProvider : ActionWidgetProvider() { override val kind = "water" }
class EnergyWidgetProvider : ActionWidgetProvider() { override val kind = "energy" }
class RadioWidgetProvider : ActionWidgetProvider() { override val kind = "radio" }
class QuickActionsWidgetProvider : ActionWidgetProvider() { override val kind = "quick" }
