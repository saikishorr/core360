package com.core360.core360

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.graphics.BitmapFactory
import android.net.Uri
import android.view.KeyEvent
import android.view.View
import android.widget.RemoteViews
import com.ryanheise.audioservice.MediaButtonReceiver
import es.antonborri.home_widget.HomeWidgetBackgroundIntent
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider
import org.json.JSONArray
import java.util.concurrent.Executors

private fun open(context: Context, uri: String) =
    widgetLaunch(context, uri)

private fun mediaButton(context: Context, code: Int): PendingIntent {
    val intent = Intent(context, MediaButtonReceiver::class.java).apply {
        action = Intent.ACTION_MEDIA_BUTTON
        putExtra(Intent.EXTRA_KEY_EVENT, KeyEvent(KeyEvent.ACTION_DOWN, code))
    }
    return PendingIntent.getBroadcast(context, code, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
}

private fun SharedPreferences.rows(key: String): JSONArray =
    try { JSONArray(getString(key, "[]")) } catch (_: Exception) { JSONArray() }

class TasksWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray, widgetData: SharedPreferences) {
        for (id in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.widget_tasks)
            views.setOnClickPendingIntent(R.id.widget_header, open(context, "core360://life/tasks"))
            val tasks = widgetData.rows("widget_tasks")
            views.removeAllViews(R.id.widget_rows)
            if (tasks.length() == 0) addRow(context, views, "No tasks due today", "core360://life/tasks")
            for (i in 0 until minOf(5, tasks.length())) {
                val task = tasks.getJSONObject(i)
                addRow(context, views, task.optString("title"), "core360://edit/TaskItem?id=${Uri.encode(task.optString("id"))}")
            }
            appWidgetManager.updateAppWidget(id, views)
        }
    }

    private fun addRow(context: Context, views: RemoteViews, title: String, uri: String) {
        val row = RemoteViews(context.packageName, R.layout.widget_task_row)
        row.setTextViewText(R.id.row_name, title)
        row.setOnClickPendingIntent(R.id.row_name, open(context, uri))
        views.addView(R.id.widget_rows, row)
    }
}

class FinanceWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray, widgetData: SharedPreferences) {
        for (id in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.widget_finance)
            views.setTextViewText(R.id.finance_safe, widgetData.getString("widget_safe", "Open Core360"))
            views.setTextViewText(R.id.finance_worth, widgetData.getString("widget_worth", "—"))
            views.setOnClickPendingIntent(R.id.widget_root, open(context, "core360://finance"))
            appWidgetManager.updateAppWidget(id, views)
        }
    }
}

class HabitWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray, widgetData: SharedPreferences) {
        for (id in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.widget_habits)
            views.setOnClickPendingIntent(R.id.widget_header, open(context, "core360://life/habits"))
            views.removeAllViews(R.id.widget_rows)
            val habits = widgetData.rows("widget_habits")
            views.setViewVisibility(R.id.widget_empty, if (habits.length() == 0) View.VISIBLE else View.GONE)
            var pair = RemoteViews(context.packageName, R.layout.widget_habit_pair)
            for (i in 0 until minOf(6, habits.length())) {
                if (i % 2 == 0) pair = RemoteViews(context.packageName, R.layout.widget_habit_pair)
                val h = habits.getJSONObject(i)
                val row = RemoteViews(context.packageName, R.layout.widget_habit_row)
                val done = h.optBoolean("done")
                row.setTextViewText(R.id.row_name, "${h.optString("icon", "●")} ${h.optString("name")} · ${h.optInt("streak")}d")
                row.setTextViewText(R.id.habit_check, if (done) "✓" else "○")
                row.setContentDescription(R.id.habit_check, "${h.optString("name")}: ${if (done) "done" else "mark done"}")
                val uri = Uri.Builder().scheme("core360").authority("habit-check")
                    .appendQueryParameter("id", h.optString("id")).appendQueryParameter("date", h.optString("date")).build()
                row.setOnClickPendingIntent(R.id.habit_check, HomeWidgetBackgroundIntent.getBroadcast(context, uri))
                row.setOnClickPendingIntent(R.id.row_name, open(context, "core360://life/habits"))
                pair.addView(if (i % 2 == 0) R.id.habit_left else R.id.habit_right, row)
                if (i % 2 == 1 || i == minOf(6, habits.length()) - 1) views.addView(R.id.widget_rows, pair)
            }
            appWidgetManager.updateAppWidget(id, views)
        }
    }
}

class FitnessWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray, widgetData: SharedPreferences) {
        for (id in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.widget_fitness)
            views.setTextViewText(R.id.fitness_title, widgetData.getString("widget_fitness", "Open Fitness to plan a workout"))
            views.setContentDescription(R.id.fitness_start, widgetData.getString("widget_fitness_action", "Open Fitness"))
            views.setTextViewText(R.id.fitness_start, widgetData.getString("widget_fitness_action", "Open Fitness"))
            views.setOnClickPendingIntent(R.id.fitness_start, open(context, widgetData.getString("widget_fitness_uri", null) ?: "core360://life/fitness"))
            views.setOnClickPendingIntent(R.id.widget_root, open(context, "core360://life/fitness"))
            appWidgetManager.updateAppWidget(id, views)
        }
    }
}

class NowPlayingWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray, widgetData: SharedPreferences) {
        val pending = goAsync()
        artworkExecutor.execute {
            try {
                val hidden = widgetData.getBoolean("widget_hidden", false) || !widgetData.getBoolean("widget_active", false)
                val title = if (hidden) "" else widgetData.getString("media_title", "").orEmpty()
                val art = if (hidden) "" else widgetData.getString("media_art", "").orEmpty()
                val playing = widgetData.getBoolean("media_playing", false)
                // Decode directly into bounded memory; never persist a media copy.
                val bitmap = try {
                    val uri = Uri.parse(art)
                    if (uri.scheme != "content" || uri.authority != "media") null
                    else context.contentResolver.openFileDescriptor(uri, "r")?.use { fd ->
                        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                        BitmapFactory.decodeFileDescriptor(fd.fileDescriptor, null, bounds)
                        BitmapFactory.decodeFileDescriptor(fd.fileDescriptor, null, BitmapFactory.Options().apply {
                            inSampleSize = mediaSampleSize(bounds.outWidth, bounds.outHeight, 160)
                        })
                    }
                } catch (_: Exception) { null }
                for (id in appWidgetIds) {
                    val views = RemoteViews(context.packageName, R.layout.widget_now_playing)
                    views.setViewVisibility(R.id.media_content, if (title.isEmpty()) View.GONE else View.VISIBLE)
                    views.setViewVisibility(R.id.media_open, if (title.isEmpty()) View.VISIBLE else View.GONE)
                    views.setTextViewText(R.id.media_title, title)
                    views.setTextViewText(R.id.media_artist, widgetData.getString("media_artist", ""))
                    views.setTextViewText(R.id.media_toggle, if (playing) "Ⅱ" else "▶")
                    views.setContentDescription(R.id.media_toggle, if (playing) "Pause" else "Play")
                    if (bitmap != null) views.setImageViewBitmap(R.id.media_art, bitmap)
                    else views.setImageViewResource(R.id.media_art, android.R.drawable.ic_media_play)
                    views.setOnClickPendingIntent(R.id.media_previous, mediaButton(context, KeyEvent.KEYCODE_MEDIA_PREVIOUS))
                    views.setOnClickPendingIntent(R.id.media_toggle, mediaButton(context, KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE))
                    views.setOnClickPendingIntent(R.id.media_next, mediaButton(context, KeyEvent.KEYCODE_MEDIA_NEXT))
                    views.setOnClickPendingIntent(R.id.media_title, open(context, "core360://life/media/playing"))
                    views.setOnClickPendingIntent(R.id.media_open, open(context, "core360://life/media?kind=music"))
                    appWidgetManager.updateAppWidget(id, views)
                }
                bitmap?.recycle()
            } finally { pending?.finish() }
        }
    }
    companion object { private val artworkExecutor = Executors.newSingleThreadExecutor() }
}
