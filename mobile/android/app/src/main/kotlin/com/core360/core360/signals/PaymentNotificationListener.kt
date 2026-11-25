package com.core360.core360.signals

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import java.time.Instant
import java.time.LocalDate
import org.json.JSONArray
import org.json.JSONObject

/**
 * Opt-in notification capture (the user enables notification access in system settings).
 * - Payments: only notifications from the user's allow-list are read; title/text are parsed in memory and discarded
 *   immediately – only the parsed fields are queued as a DRAFT. Nothing is posted until the user confirms.
 * - Interruptions: counts notifications per hour from all apps. Counts only, never content or app names.
 */
class PaymentNotificationListener : NotificationListenerService() {
    private val lastSeen = HashMap<String, Long>()

    override fun onNotificationPosted(sbn: StatusBarNotification) {
        if (sbn.packageName == packageName) return
        val settings = SignalStore.settings(this)
        if (!settings.payments && !settings.interruptions) return
        val n = sbn.notification
        val summary = (n.flags and Notification.FLAG_GROUP_SUMMARY) != 0
        // Updates of the same notification are posted again with the same key: count each notification once.
        val firstPost = lastSeen.put(sbn.key, sbn.postTime) == null
        if (lastSeen.size > 500) lastSeen.clear()

        if (settings.interruptions && !sbn.isOngoing && !summary && firstPost) {
            DraftQueue.countNotification(this, sbn.postTime, SignalsEngine.zone(settings))
        }
        if (!settings.payments || sbn.packageName !in settings.paymentApps || summary) return

        val extras = n.extras
        val parsed = PaymentParser.parse(
            extras.getCharSequence(Notification.EXTRA_TITLE)?.toString(),
            (extras.getCharSequence(Notification.EXTRA_BIG_TEXT) ?: extras.getCharSequence(Notification.EXTRA_TEXT))?.toString(),
            sbn.packageName,
            sbn.postTime,
        ) ?: return
        val (key, isNew) = DraftQueue.add(this, parsed)
        if (isNew && settings.askAfterPayment) DraftQueue.ask(this, key, parsed)
    }
}

/** Confirm / dismiss from the "add this payment?" notification. The app applies the decision on next open. */
class DraftActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val key = intent.getStringExtra("key") ?: return
        val decision = intent.getStringExtra("decision") ?: return
        DraftQueue.decide(context, key, decision)
        (context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(key.hashCode())
    }
}

/** Queue of parsed drafts (parsed fields only) waiting for the app; kept 2 days for de-duplication. */
object DraftQueue {
    private const val KEY = "drafts"
    private const val KEEP_MS = 2 * 24 * 60 * 60_000L
    private const val CHANNEL = "core360_payments"

    private fun load(ctx: Context): MutableList<JSONObject> {
        val arr = SignalStore.prefs(ctx).getString(KEY, null)?.let(::JSONArray) ?: JSONArray()
        return (0 until arr.length()).map { arr.getJSONObject(it) }.toMutableList()
    }

    private fun save(ctx: Context, list: List<JSONObject>) {
        val cutoff = System.currentTimeMillis() - KEEP_MS
        SignalStore.prefs(ctx).edit().putString(KEY, JSONArray(list.filter { it.getLong("at") >= cutoff }).toString()).apply()
    }

    private fun parsed(j: JSONObject) = ParsedPayment(
        j.getLong("amountMinor"),
        Direction.valueOf(j.getString("direction")),
        if (j.isNull("merchant")) null else j.optString("merchant"),
        DraftKind.valueOf(j.getString("kind")),
        j.getLong("at"),
        j.getString("sourceApp"),
    )

    /** Adds [p] unless it duplicates a queued payment (then the better copy is kept). Returns (key, isNew). */
    fun add(ctx: Context, p: ParsedPayment): Pair<String, Boolean> = SignalStore.locked {
        val list = load(ctx)
        val existing = list.indexOfFirst { DraftDedupe.isDuplicate(parsed(it), p) }
        if (existing >= 0) {
            val j = list[existing]
            val (merged, _) = DraftDedupe.merge(listOf(parsed(j)), p)
            j.put("merchant", merged[0].merchant ?: JSONObject.NULL).put("kind", merged[0].kind.name)
            if (j.optBoolean("taken")) j.put("updated", true).put("taken", false)
            save(ctx, list)
            return@locked j.getString("key") to false
        }
        val key = DraftDedupe.key(p)
        list += JSONObject()
            .put("key", key).put("amountMinor", p.amountMinor).put("direction", p.direction.name)
            .put("merchant", p.merchant ?: JSONObject.NULL).put("kind", p.kind.name).put("at", p.at).put("sourceApp", p.sourceApp)
            .put("taken", false)
        save(ctx, list)
        key to true
    }

    fun decide(ctx: Context, key: String, decision: String) = SignalStore.locked {
        val list = load(ctx)
        list.firstOrNull { it.getString("key") == key }?.put("decision", decision)?.put("taken", false)
        save(ctx, list)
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

    /** Per-hour notification counts in their own small key (cheap to update on every notification). */
    fun countNotification(ctx: Context, at: Long, zone: java.time.ZoneId) = SignalStore.locked {
        val local = Instant.ofEpochMilli(at).atZone(zone)
        val key = "notif:${local.toLocalDate()}"
        val prefs = SignalStore.prefs(ctx)
        val counts = prefs.getString(key, null)?.split(',')?.map { it.toIntOrNull() ?: 0 }?.toMutableList()?.takeIf { it.size == 24 } ?: MutableList(24) { 0 }
        counts[local.hour]++
        prefs.edit().putString(key, counts.joinToString(",")).apply()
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

    /** "₹450 to Swiggy – add as an expense?" with Add / Ignore actions. */
    fun ask(ctx: Context, key: String, p: ParsedPayment) {
        val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            nm.createNotificationChannel(NotificationChannel(CHANNEL, "Payment drafts", NotificationManager.IMPORTANCE_DEFAULT).apply {
                description = "Confirm payments captured from your payment app notifications"
            })
        }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        fun action(decision: String, code: Int) = PendingIntent.getBroadcast(
            ctx, key.hashCode() * 3 + code,
            Intent(ctx, DraftActionReceiver::class.java).putExtra("key", key).putExtra("decision", decision), flags,
        )
        val open = ctx.packageManager.getLaunchIntentForPackage(ctx.packageName)?.let { PendingIntent.getActivity(ctx, 7402, it, flags) }
        val amount = "₹" + "%,d.%02d".format(p.amountMinor / 100, p.amountMinor % 100)
        val who = p.merchant?.let { if (p.direction == Direction.DEBIT) " to $it" else " from $it" } ?: ""
        @Suppress("DEPRECATION")
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) Notification.Builder(ctx, CHANNEL) else Notification.Builder(ctx)
        val n = builder
            .setSmallIcon(ctx.applicationInfo.icon)
            .setContentTitle(if (p.direction == Direction.DEBIT) "$amount paid$who" else "$amount received$who")
            .setContentText(if (p.direction == Direction.DEBIT) "Add it as an expense? Nothing is saved until you confirm." else "Add it as income? Nothing is saved until you confirm.")
            .setAutoCancel(true)
            .setContentIntent(open)
            .addAction(Notification.Action.Builder(null, "Add", action("confirm", 1)).build())
            .addAction(Notification.Action.Builder(null, "Ignore", action("dismiss", 2)).build())
            .build()
        try {
            nm.notify(key.hashCode(), n)
        } catch (_: SecurityException) {
            // Notification permission not granted: the draft is still waiting in the app.
        }
    }
}
