package com.core360.core360

import android.appwidget.AppWidgetManager
import android.app.PendingIntent
import android.content.Intent
import android.view.KeyEvent
import com.ryanheise.audioservice.MediaButtonReceiver
import android.content.Context
import android.content.SharedPreferences
import android.net.Uri
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

/** Values are written by the Flutter app (lib/features/home_widgets/home_widget_sync.dart). */
private fun SharedPreferences.text(key: String, fallback: String) = getString(key, null)?.takeIf { it.isNotBlank() } ?: fallback

private fun launch(context: Context, uri: String) = widgetLaunch(context, uri)

/** 4x2 "Today" widget: recovery streak, tasks, savings pace and spending. */
class TodayWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray, widgetData: SharedPreferences) {
        for (id in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.widget_today).apply {
                setTextViewText(R.id.today_streak, widgetData.text("streak_line", "Open Core360 to start your streak"))
                setTextViewText(R.id.today_tasks, widgetData.text("tasks_line", "No tasks due today"))
                setTextViewText(R.id.today_savings, widgetData.text("savings_line", "Add a savings goal"))
                setTextViewText(R.id.today_money, widgetData.text("money_line", "No spending recorded this month"))
                setTextViewText(R.id.today_updated, widgetData.text("updated_line", ""))
                // Optional shift-worker lines: hidden while their feature is not in use.
                for ((view, key) in listOf(R.id.today_signals to "signals_line", R.id.today_drafts to "drafts_line", R.id.today_safe to "safe_line", R.id.today_workout to "workout_line")) {
                    val line = widgetData.getString(key, null).orEmpty()
                    setTextViewText(view, line)
                    setViewVisibility(view, if (line.isBlank()) View.GONE else View.VISIBLE)
                }
                setOnClickPendingIntent(R.id.today_drafts, launch(context, "core360://finance/drafts"))
                setOnClickPendingIntent(R.id.today_safe, launch(context, "core360://finance/safe-to-spend"))
                setOnClickPendingIntent(R.id.today_workout, launch(context, "core360://life/fitness"))
                val media = if (widgetData.getBoolean("widget_hidden", false) || !widgetData.getBoolean("widget_active", false)) "" else widgetData.getString("media_line", "").orEmpty()
                setTextViewText(R.id.today_media, media)
                setViewVisibility(R.id.today_media_row, if (media.isBlank()) View.GONE else View.VISIBLE)
                setOnClickPendingIntent(R.id.today_media, launch(context, "core360://life/media/playing"))
                val pause = Intent(context, MediaButtonReceiver::class.java).apply {
                    action = Intent.ACTION_MEDIA_BUTTON
                    putExtra(Intent.EXTRA_KEY_EVENT, KeyEvent(KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_MEDIA_PAUSE))
                }
                setOnClickPendingIntent(R.id.today_media_pause, PendingIntent.getBroadcast(context, 7411, pause, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE))
                setOnClickPendingIntent(R.id.today_root, launch(context, "core360://home"))
                setOnClickPendingIntent(R.id.today_sos, launch(context, "core360://recovery/sos"))
                setOnClickPendingIntent(R.id.today_add, launch(context, "core360://quickadd"))
                setOnClickPendingIntent(R.id.today_closeout, launch(context, "core360://closeout"))
                setOnClickPendingIntent(R.id.today_energy, launch(context, "core360://checkin"))
            }
            appWidgetManager.updateAppWidget(id, views)
        }
    }
}

/** 2x2 streak widget with a one-tap SOS for urges. */
class StreakWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray, widgetData: SharedPreferences) {
        for (id in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.widget_streak).apply {
                setTextViewText(R.id.streak_days, widgetData.text("streak_days", "0"))
                setTextViewText(R.id.streak_caption, widgetData.text("streak_caption", "clean days"))
                setOnClickPendingIntent(R.id.streak_root, launch(context, "core360://recovery"))
                setOnClickPendingIntent(R.id.streak_sos, launch(context, "core360://recovery/sos"))
            }
            appWidgetManager.updateAppWidget(id, views)
        }
    }
}
