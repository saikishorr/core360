package com.core360.core360.signals

import android.content.Context
import java.time.LocalDate
import org.json.JSONArray
import org.json.JSONObject

/** Queue of parsed drafts (parsed fields only) waiting for the app; kept 2 days for de-duplication. */
object DraftQueue {
    private const val KEY = "drafts"
    private const val KEEP_MS = 2 * 24 * 60 * 60_000L

    internal fun load(ctx: Context): MutableList<JSONObject> {
        val arr = SignalStore.prefs(ctx).getString(KEY, null)?.let(::JSONArray) ?: JSONArray()
        return (0 until arr.length()).map { arr.getJSONObject(it) }.toMutableList()
    }

    internal fun save(ctx: Context, list: List<JSONObject>) {
        val cutoff = System.currentTimeMillis() - KEEP_MS
        SignalStore.prefs(ctx).edit().putString(KEY, JSONArray(list.filter { it.getLong("at") >= cutoff }).toString()).apply()
    }

    /** Hands queued drafts (and any decisions) to the app; they stay in the queue for de-duplication. */
    fun take(ctx: Context): List<Map<String, Any?>> = SignalStore.locked {
        val list = load(ctx)
        val out = list.filter { !it.optBoolean("taken") }.map { j ->
            mapOf(
                "key" to j.getString("key"),
                "amountMinor" to j.getLong("amountMinor"),
                "direction" to j.getString("direction").lowercase(),
                "merchant" to (if (j.isNull("merchant")) null else j.getString("merchant")),
                "kind" to j.getString("kind"),
                "atMs" to j.getLong("at"),
                "sourceApp" to j.getString("sourceApp"),
                "decision" to (if (j.has("decision")) j.getString("decision") else null),
            )
        }
        list.forEach { it.put("taken", true) }
        save(ctx, list)
        out
    }

    /** Folds the per-hour counts into the daily aggregates and drops counts older than 60 days. */
    fun mergeCounts(ctx: Context, s: SignalState, today: LocalDate) {
        val prefs = SignalStore.prefs(ctx)
        val cutoff = today.minusDays(60).toString()
        val edit = prefs.edit()
        for ((k, v) in prefs.all) {
            if (!k.startsWith("notif:") || v !is String) continue
            val date = k.removePrefix("notif:")
            if (date < cutoff) {
                edit.remove(k)
                continue
            }
            val d = s.days.getOrPut(date) { DayAgg(date) }
            v.split(',').mapNotNull { it.toIntOrNull() }.forEachIndexed { i, c -> if (i < 24) d.notificationsByHour[i] = c }
            d.hasNotificationCounts = true
        }
        edit.apply()
    }

    fun deleteCounts(ctx: Context) {
        val prefs = SignalStore.prefs(ctx)
        val edit = prefs.edit()
        prefs.all.keys.filter { it.startsWith("notif:") }.forEach { edit.remove(it) }
        edit.apply()
    }

}
