package com.core360.core360.signals

import android.content.Context
import android.content.SharedPreferences
import org.json.JSONArray
import org.json.JSONObject

/** Opt-in switches. Every signal is off by default. */
data class SignalSettings(
    val usage: Boolean = false,
    val steps: Boolean = false,
    val location: Boolean = false,
    val payments: Boolean = false,
    val interruptions: Boolean = false,
    val zone: String? = null,
    val distractionApps: Set<String> = emptySet(),
    val studyApps: Set<String> = emptySet(),
    val doomscrollMinutes: Int = 30,
    val paymentApps: Set<String> = emptySet(),
    val askAfterPayment: Boolean = true,
) {
    val anyPeriodic get() = usage || steps || location
}

/**
 * Private, app-only storage for the Kotlin layer (SharedPreferences, excluded from backups by allowBackup=false).
 * Holds settings, the plan pushed by the app, the carry state and daily aggregates – never raw events.
 */
object SignalStore {
    private const val PREFS = "core360_signals"
    private val lock = Any()

    fun prefs(ctx: Context): SharedPreferences = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun <T> locked(block: () -> T): T = synchronized(lock, block)

    // ------------------------------------------------------------ settings

    fun settings(ctx: Context): SignalSettings {
        val j = prefs(ctx).getString("settings", null)?.let(::JSONObject) ?: return SignalSettings()
        return SignalSettings(
            usage = j.optBoolean("usage"),
            steps = j.optBoolean("steps"),
            location = j.optBoolean("location"),
            payments = j.optBoolean("payments"),
            interruptions = j.optBoolean("interruptions"),
            zone = j.optString("zone").ifBlank { null },
            distractionApps = j.optJSONArray("distractionApps").strings(),
            studyApps = j.optJSONArray("studyApps").strings(),
            doomscrollMinutes = j.optInt("doomscrollMinutes", 30).coerceIn(5, 240),
            paymentApps = j.optJSONArray("paymentApps").strings(),
            askAfterPayment = j.optBoolean("askAfterPayment", true),
        )
    }

    fun saveSettings(ctx: Context, map: Map<*, *>) {
        val j = JSONObject()
        for ((k, v) in map) {
            when (v) {
                is List<*> -> j.put(k.toString(), JSONArray(v.map { it.toString() }))
                null -> Unit
                else -> j.put(k.toString(), v)
            }
        }
        prefs(ctx).edit().putString("settings", j.toString()).apply()
    }

    // ------------------------------------------------------------ plan

    fun plan(ctx: Context, settings: SignalSettings): Plan {
        val j = prefs(ctx).getString("plan", null)?.let(::JSONObject) ?: JSONObject()
        return Plan(
            sleepWindows = j.optJSONArray("sleep").windows(),
            studyBlocks = j.optJSONArray("study").windows(),
            shiftWindows = j.optJSONArray("shift").windows(),
            distractionApps = settings.distractionApps,
            studyApps = settings.studyApps,
            doomscrollMs = settings.doomscrollMinutes * MINUTE,
        )
    }

    fun savePlan(ctx: Context, map: Map<*, *>) {
        val j = JSONObject()
        for (key in listOf("sleep", "study", "shift")) {
            val arr = JSONArray()
            (map[key] as? List<*>)?.forEach { w -> (w as? List<*>)?.let { arr.put(JSONArray(listOf((it[0] as Number).toLong(), (it[1] as Number).toLong()))) } }
            j.put(key, arr)
        }
        prefs(ctx).edit().putString("plan", j.toString()).apply()
    }

    // ------------------------------------------------------------ state

    fun state(ctx: Context): SignalState {
        val s = SignalState()
        val j = prefs(ctx).getString("state", null)?.let(::JSONObject) ?: return s
        s.checkpoint = j.optLong("checkpoint")
        s.screenOnSince = j.long("screenOnSince")
        s.lastScreenOff = j.long("lastScreenOff")
        s.pendingFirstUnlock = j.str("pendingFirstUnlock")
        s.pendingWakeUnlock = j.str("pendingWakeUnlock")
        s.fgPkg = j.str("fgPkg")
        s.fgSince = j.long("fgSince")
        s.runStart = j.long("runStart")
        s.runEnd = j.long("runEnd")
        s.approxActive = j.optBoolean("approxActive")
        s.lastStepCounter = j.long("lastStepCounter")
        s.lastStepAt = j.long("lastStepAt")
        s.stillSince = j.long("stillSince")
        val days = j.optJSONObject("days") ?: JSONObject()
        for (key in days.keys()) s.days[key] = dayFrom(key, days.getJSONObject(key))
        return s
    }

    fun saveState(ctx: Context, s: SignalState) {
        val days = JSONObject()
        for ((k, d) in s.days) days.put(k, dayJson(d))
        val j = JSONObject()
            .put("checkpoint", s.checkpoint)
            .putOpt("screenOnSince", s.screenOnSince)
            .putOpt("lastScreenOff", s.lastScreenOff)
            .putOpt("pendingFirstUnlock", s.pendingFirstUnlock)
            .putOpt("pendingWakeUnlock", s.pendingWakeUnlock)
            .putOpt("fgPkg", s.fgPkg)
            .putOpt("fgSince", s.fgSince)
            .putOpt("runStart", s.runStart)
            .putOpt("runEnd", s.runEnd)
            .put("approxActive", s.approxActive)
            .putOpt("lastStepCounter", s.lastStepCounter)
            .putOpt("lastStepAt", s.lastStepAt)
            .putOpt("stillSince", s.stillSince)
            .put("days", days)
        prefs(ctx).edit().putString("state", j.toString()).apply()
    }

    /** Deletes every aggregate, the carry state and the workplace (Settings → Signals → Delete all signal data). */
    fun deleteAll(ctx: Context) {
        prefs(ctx).edit().remove("state").remove("plan").remove("workplace").remove("drafts").remove("fingerprints").apply()
    }

    // ------------------------------------------------------------ workplace (device only; never leaves the Kotlin layer)

    fun workplace(ctx: Context): Triple<Double, Double, Float>? {
        val j = prefs(ctx).getString("workplace", null)?.let(::JSONObject) ?: return null
        return Triple(j.getDouble("lat"), j.getDouble("lng"), j.optDouble("radius", 150.0).toFloat())
    }

    fun saveWorkplace(ctx: Context, lat: Double, lng: Double, radius: Float) {
        prefs(ctx).edit().putString("workplace", JSONObject().put("lat", lat).put("lng", lng).put("radius", radius.toDouble()).toString()).apply()
    }

    fun clearWorkplace(ctx: Context) = prefs(ctx).edit().remove("workplace").apply()

    // ------------------------------------------------------------ JSON helpers

    /** The shape handed to the app (aggregates only). */
    fun dayMap(d: DayAgg): Map<String, Any?> = mapOf(
        "date" to d.date,
        "approximate" to d.approximate,
        "screenOnMinutes" to (d.screenOnMs / MINUTE).toInt(),
        "unlockCount" to d.unlocks,
        "longestFreeStartMs" to d.freeStart,
        "longestFreeEndMs" to d.freeEnd,
        "longestFreeMinutes" to d.freeMinutes,
        "firstUnlockAfterFreeMs" to d.firstUnlockAfterFree,
        "sleepStartMs" to d.sleepStart,
        "sleepEndMs" to d.sleepEnd,
        "wakeUnlockMs" to d.wakeUnlock,
        "lateNightScreenMinutes" to (d.lateNightMs / MINUTE).toInt(),
        "distractionMinutes" to (d.distractionMs / MINUTE).toInt(),
        "studyAppMinutes" to (d.studyAppMs / MINUTE).toInt(),
        "distractionDuringStudyMinutes" to (d.distractionDuringStudyMs / MINUTE).toInt(),
        "studyAppDuringStudyMinutes" to (d.studyAppDuringStudyMs / MINUTE).toInt(),
        "doomscrollSessions" to d.doomscrollSessions,
        "steps" to d.steps,
        "longestStillOnShiftMinutes" to d.longestStillOnShiftMin,
        "workplaceArrivalMs" to d.workArrive,
        "workplaceDepartureMs" to d.workLeave,
        "notificationsByHour" to if (d.hasNotificationCounts) d.notificationsByHour.joinToString(",") else null,
    )

    private fun dayJson(d: DayAgg): JSONObject = JSONObject()
        .put("screenOnMs", d.screenOnMs).put("unlocks", d.unlocks)
        .putOpt("freeStart", d.freeStart).putOpt("freeEnd", d.freeEnd).putOpt("firstUnlockAfterFree", d.firstUnlockAfterFree)
        .putOpt("sleepStart", d.sleepStart).putOpt("sleepEnd", d.sleepEnd).put("sleepOverlapMs", d.sleepOverlapMs).putOpt("wakeUnlock", d.wakeUnlock)
        .put("lateNightMs", d.lateNightMs).put("distractionMs", d.distractionMs).put("studyAppMs", d.studyAppMs)
        .put("distractionDuringStudyMs", d.distractionDuringStudyMs).put("studyAppDuringStudyMs", d.studyAppDuringStudyMs)
        .put("doomscrollSessions", d.doomscrollSessions).putOpt("steps", d.steps).putOpt("longestStillOnShiftMin", d.longestStillOnShiftMin)
        .putOpt("workArrive", d.workArrive).putOpt("workLeave", d.workLeave)
        .put("notificationsByHour", JSONArray(d.notificationsByHour.toList())).put("hasNotificationCounts", d.hasNotificationCounts)
        .put("approximate", d.approximate)

    private fun dayFrom(key: String, j: JSONObject): DayAgg = DayAgg(key).apply {
        screenOnMs = j.optLong("screenOnMs"); unlocks = j.optInt("unlocks")
        freeStart = j.long("freeStart"); freeEnd = j.long("freeEnd"); firstUnlockAfterFree = j.long("firstUnlockAfterFree")
        sleepStart = j.long("sleepStart"); sleepEnd = j.long("sleepEnd"); sleepOverlapMs = j.optLong("sleepOverlapMs"); wakeUnlock = j.long("wakeUnlock")
        lateNightMs = j.optLong("lateNightMs"); distractionMs = j.optLong("distractionMs"); studyAppMs = j.optLong("studyAppMs")
        distractionDuringStudyMs = j.optLong("distractionDuringStudyMs"); studyAppDuringStudyMs = j.optLong("studyAppDuringStudyMs")
        doomscrollSessions = j.optInt("doomscrollSessions"); steps = j.long("steps")
        longestStillOnShiftMin = if (j.has("longestStillOnShiftMin")) j.getInt("longestStillOnShiftMin") else null
        workArrive = j.long("workArrive"); workLeave = j.long("workLeave")
        j.optJSONArray("notificationsByHour")?.let { arr -> for (i in 0 until minOf(24, arr.length())) notificationsByHour[i] = arr.optInt(i) }
        hasNotificationCounts = j.optBoolean("hasNotificationCounts")
        approximate = j.optBoolean("approximate")
    }

    private fun JSONObject.long(k: String): Long? = if (has(k) && !isNull(k)) getLong(k) else null

    private fun JSONObject.str(k: String): String? = if (has(k) && !isNull(k)) getString(k) else null

    private fun JSONArray?.strings(): Set<String> = if (this == null) emptySet() else (0 until length()).map { getString(it) }.toSet()

    private fun JSONArray?.windows(): List<Window> =
        if (this == null) emptyList() else (0 until length()).mapNotNull { i -> optJSONArray(i)?.let { Window(it.getLong(0), it.getLong(1)) } }
}
