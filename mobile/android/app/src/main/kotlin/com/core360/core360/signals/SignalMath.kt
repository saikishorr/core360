package com.core360.core360.signals

import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import kotlin.math.max
import kotlin.math.min

/*
 * Pure signal processing (no Android APIs) so it can be unit-tested on the JVM.
 *
 * Events are processed as a stream: each run handles only events after the stored checkpoint and folds them into
 * per-day aggregates plus a tiny carry state (is the screen on, when did it go off, current foreground app).
 * Raw events are never stored.
 */

enum class EvtKind { SCREEN_ON, SCREEN_OFF, UNLOCK, APP_FG, APP_BG }

data class Evt(val t: Long, val kind: EvtKind, val pkg: String? = null)

data class Window(val start: Long, val end: Long) {
    fun overlap(a: Long, b: Long): Long = max(0L, min(end, b) - max(start, a))
}

/** Context pushed from the app: planned sleep/study/shift windows and the user's app lists. */
data class Plan(
    val sleepWindows: List<Window> = emptyList(),
    val studyBlocks: List<Window> = emptyList(),
    val shiftWindows: List<Window> = emptyList(),
    val distractionApps: Set<String> = emptySet(),
    val studyApps: Set<String> = emptySet(),
    val doomscrollMs: Long = 30 * MINUTE,
)

const val MINUTE = 60_000L

/** Daily aggregate. A phone-free stretch (and a sleep estimate) belongs to the day on which it ends (wake-up day). */
class DayAgg(val date: String) {
    var screenOnMs = 0L
    var unlocks = 0
    var freeStart: Long? = null
    var freeEnd: Long? = null
    var firstUnlockAfterFree: Long? = null
    var sleepStart: Long? = null
    var sleepEnd: Long? = null
    var sleepOverlapMs = 0L
    var wakeUnlock: Long? = null
    var lateNightMs = 0L
    var distractionMs = 0L
    var studyAppMs = 0L
    var distractionDuringStudyMs = 0L
    var studyAppDuringStudyMs = 0L
    var doomscrollSessions = 0
    var steps: Long? = null
    var longestStillOnShiftMin: Int? = null
    var workArrive: Long? = null
    var workLeave: Long? = null
    val notificationsByHour = IntArray(24)
    var hasNotificationCounts = false
    var approximate = false

    val freeMinutes: Int get() = if (freeStart == null || freeEnd == null) 0 else ((freeEnd!! - freeStart!!) / MINUTE).toInt()
}

class SignalState {
    /** Events before this instant have been processed. */
    var checkpoint = 0L
    var screenOnSince: Long? = null
    var lastScreenOff: Long? = null
    var pendingFirstUnlock: String? = null
    var pendingWakeUnlock: String? = null
    var fgPkg: String? = null
    var fgSince: Long? = null
    var runStart: Long? = null
    var runEnd: Long? = null

    /** API 24–27 fallback: whether an app is in the foreground (screen assumed on). */
    var approxActive = false
    var lastStepCounter: Long? = null
    var lastStepAt: Long? = null
    var stillSince: Long? = null
    val days = sortedMapOf<String, DayAgg>()
}

object SignalMath {
    /** App switches closer than this are one session; also the screen-off gap used by the API 24–27 fallback. */
    const val MERGE_GAP_MS = MINUTE

    fun dayKey(t: Long, zone: ZoneId): String = Instant.ofEpochMilli(t).atZone(zone).toLocalDate().toString()

    fun day(s: SignalState, t: Long, zone: ZoneId): DayAgg {
        val key = dayKey(t, zone)
        return s.days.getOrPut(key) { DayAgg(key) }
    }

    /** Calls [f] for each local-day slice of [a, b). */
    fun splitByDay(a: Long, b: Long, zone: ZoneId, f: (key: String, from: Long, to: Long) -> Unit) {
        var from = a
        while (from < b) {
            val date = Instant.ofEpochMilli(from).atZone(zone).toLocalDate()
            val next = date.plusDays(1).atStartOfDay(zone).toInstant().toEpochMilli()
            val to = min(b, next)
            f(date.toString(), from, to)
            from = to
        }
    }

    private fun add(s: SignalState, a: Long, b: Long, zone: ZoneId, f: (DayAgg, Long) -> Unit) =
        splitByDay(a, b, zone) { key, from, to -> f(s.days.getOrPut(key) { DayAgg(key) }, to - from) }

    /**
     * API 24–27 fallback: without screen events, the screen is assumed on while any app is in the foreground and
     * off after a background event not followed by a foreground event within [MERGE_GAP_MS]. Unlocks = screen-ons.
     */
    fun approximateScreen(s: SignalState, events: List<Evt>): List<Evt> {
        val sorted = events.filter { it.kind == EvtKind.APP_FG || it.kind == EvtKind.APP_BG }.sortedBy { it.t }
        val out = ArrayList<Evt>(sorted.size * 2)
        for ((i, e) in sorted.withIndex()) {
            if (e.kind == EvtKind.APP_FG && !s.approxActive) {
                out += Evt(e.t, EvtKind.SCREEN_ON)
                out += Evt(e.t, EvtKind.UNLOCK)
                s.approxActive = true
            }
            out += e
            if (e.kind == EvtKind.APP_BG && s.approxActive) {
                val nextFg = sorted.drop(i + 1).firstOrNull { it.kind == EvtKind.APP_FG }
                if (nextFg == null || nextFg.t - e.t > MERGE_GAP_MS) {
                    out += Evt(e.t, EvtKind.SCREEN_OFF)
                    s.approxActive = false
                }
            }
        }
        return out
    }

    /** Folds events (any order) at or after the checkpoint into [s]; [until] becomes the new checkpoint. */
    fun process(s: SignalState, events: List<Evt>, plan: Plan, zone: ZoneId, until: Long, approximate: Boolean = false) {
        val input = if (approximate) approximateScreen(s, events.filter { it.t >= s.checkpoint }) else events
        for (e in input.filter { it.t >= s.checkpoint }.sortedWith(compareBy({ it.t }, { order(it.kind) }))) {
            if (s.runEnd != null && e.t - s.runEnd!! > MERGE_GAP_MS && !runContinues(s, plan) && !(e.kind == EvtKind.APP_FG && e.pkg in plan.distractionApps)) {
                finalizeRun(s, plan, zone)
            }
            when (e.kind) {
                EvtKind.SCREEN_ON -> screenOn(s, e.t, plan, zone)
                EvtKind.SCREEN_OFF -> screenOff(s, e.t, plan, zone)
                EvtKind.UNLOCK -> unlock(s, e.t, plan, zone)
                EvtKind.APP_FG -> {
                    closeFg(s, e.t, plan, zone)
                    s.fgPkg = e.pkg
                    s.fgSince = e.t
                }
                EvtKind.APP_BG -> if (e.pkg == s.fgPkg) closeFg(s, e.t, plan, zone)
            }
            if (approximate) day(s, e.t, zone).approximate = true
        }
        if (s.runEnd != null && until - s.runEnd!! > MERGE_GAP_MS && !runContinues(s, plan)) finalizeRun(s, plan, zone)
        s.checkpoint = max(s.checkpoint, until)
    }

    /** A distraction app opened right after the run is still in the foreground: the run is not over yet. */
    private fun runContinues(s: SignalState, plan: Plan): Boolean {
        val since = s.fgSince ?: return false
        return s.fgPkg in plan.distractionApps && since - (s.runEnd ?: return false) <= MERGE_GAP_MS
    }

    // Screen-on before unlock before app events at the same instant; screen-off last.
    private fun order(k: EvtKind) = when (k) {
        EvtKind.SCREEN_ON -> 0
        EvtKind.UNLOCK -> 1
        EvtKind.APP_BG -> 2
        EvtKind.APP_FG -> 3
        EvtKind.SCREEN_OFF -> 4
    }

    private fun screenOn(s: SignalState, t: Long, plan: Plan, zone: ZoneId) {
        if (s.screenOnSince != null) return // duplicate / missing OFF: keep the earlier start
        s.screenOnSince = t
        s.lastScreenOff?.let { stretchEnded(s, it, t, plan, zone) }
        s.lastScreenOff = null
    }

    private fun screenOff(s: SignalState, t: Long, plan: Plan, zone: ZoneId) {
        closeFg(s, t, plan, zone)
        s.screenOnSince?.let { addScreen(s, it, t, plan, zone) }
        s.screenOnSince = null
        if (s.lastScreenOff == null) s.lastScreenOff = t // missing ON between two OFFs: the stretch started at the first
    }

    private fun unlock(s: SignalState, t: Long, plan: Plan, zone: ZoneId) {
        if (s.screenOnSince == null) screenOn(s, t, plan, zone) // unlock implies the screen is on
        day(s, t, zone).unlocks++
        s.pendingFirstUnlock?.let { key -> s.days[key]?.let { if (it.firstUnlockAfterFree == null) it.firstUnlockAfterFree = t } }
        s.pendingFirstUnlock = null
        s.pendingWakeUnlock?.let { key -> s.days[key]?.let { if (it.wakeUnlock == null) it.wakeUnlock = t } }
        s.pendingWakeUnlock = null
    }

    private fun stretchEnded(s: SignalState, start: Long, end: Long, plan: Plan, zone: ZoneId) {
        if (end <= start) return
        val d = day(s, end, zone)
        if (d.freeStart == null || end - start > d.freeEnd!! - d.freeStart!!) {
            d.freeStart = start
            d.freeEnd = end
            d.firstUnlockAfterFree = null
            s.pendingFirstUnlock = d.date
        }
        // Sleep estimate: the stretch overlapping the planned sleep window the most (ties: the longer stretch).
        val overlap = plan.sleepWindows.sumOf { it.overlap(start, end) }
        if (overlap > 0 && (overlap > d.sleepOverlapMs || (overlap == d.sleepOverlapMs && end - start > (d.sleepEnd ?: 0) - (d.sleepStart ?: 0)))) {
            d.sleepStart = start
            d.sleepEnd = end
            d.sleepOverlapMs = overlap
            d.wakeUnlock = null
            s.pendingWakeUnlock = d.date
        }
    }

    private fun addScreen(s: SignalState, a: Long, b: Long, plan: Plan, zone: ZoneId) {
        if (b <= a) return
        add(s, a, b, zone) { d, ms -> d.screenOnMs += ms }
        // Late-night screen time: the hour before a planned sleep window, counted on the wake-up day.
        for (w in plan.sleepWindows) {
            val late = Window(w.start - 60 * MINUTE, w.start).overlap(a, b)
            if (late > 0) day(s, w.end, zone).lateNightMs += late
        }
    }

    private fun closeFg(s: SignalState, t: Long, plan: Plan, zone: ZoneId) {
        val pkg = s.fgPkg
        val since = s.fgSince
        s.fgPkg = null
        s.fgSince = null
        if (pkg == null || since == null || t <= since) return
        if (pkg in plan.distractionApps) {
            add(s, since, t, zone) { d, ms -> d.distractionMs += ms }
            for (w in plan.studyBlocks) {
                val o = w.overlap(since, t)
                if (o > 0) day(s, max(since, w.start), zone).distractionDuringStudyMs += o
            }
            if (s.runEnd != null && since - s.runEnd!! <= MERGE_GAP_MS) {
                s.runEnd = t
            } else {
                finalizeRun(s, plan, zone)
                s.runStart = since
                s.runEnd = t
            }
        } else {
            finalizeRun(s, plan, zone)
            if (pkg in plan.studyApps) {
                add(s, since, t, zone) { d, ms -> d.studyAppMs += ms }
                for (w in plan.studyBlocks) {
                    val o = w.overlap(since, t)
                    if (o > 0) day(s, max(since, w.start), zone).studyAppDuringStudyMs += o
                }
            }
        }
    }

    /** An unbroken distraction session longer than the threshold that touches a study block is a doomscroll. */
    private fun finalizeRun(s: SignalState, plan: Plan, zone: ZoneId) {
        val a = s.runStart
        val b = s.runEnd
        s.runStart = null
        s.runEnd = null
        if (a == null || b == null || b - a < plan.doomscrollMs) return
        if (plan.studyBlocks.any { it.overlap(a, b) > 0 }) day(s, a, zone).doomscrollSessions++
    }

    /**
     * Step counter sample (TYPE_STEP_COUNTER is cumulative since boot). The delta since the last sample is spread over
     * the local days in between; a counter lower than before means the phone rebooted. Zero-step periods overlapping a
     * shift give the longest still stretch on shift (coarse: as fine as the sampling interval).
     */
    fun applySteps(s: SignalState, t: Long, counter: Long, plan: Plan, zone: ZoneId) {
        val last = s.lastStepCounter
        val lastT = s.lastStepAt
        s.lastStepCounter = counter
        s.lastStepAt = t
        if (last == null || lastT == null || t <= lastT) return
        val delta = if (counter >= last) counter - last else counter
        val total = t - lastT
        var assigned = 0L
        val slices = ArrayList<Pair<String, Long>>()
        splitByDay(lastT, t, zone) { key, from, to -> slices += key to (to - from) }
        for ((i, slice) in slices.withIndex()) {
            val share = if (i == slices.lastIndex) delta - assigned else delta * slice.second / total
            assigned += share
            val d = s.days.getOrPut(slice.first) { DayAgg(slice.first) }
            d.steps = (d.steps ?: 0) + share
        }
        if (delta == 0L) {
            val since = s.stillSince ?: lastT
            s.stillSince = since
            val still = plan.shiftWindows.maxOfOrNull { it.overlap(since, t) } ?: 0L
            if (still > 0) {
                val d = day(s, t, zone)
                d.longestStillOnShiftMin = max(d.longestStillOnShiftMin ?: 0, (still / MINUTE).toInt())
            }
        } else {
            s.stillSince = null
        }
    }

    /** Workplace geofence transition: first arrival and last departure of the local day. */
    fun applyGeofence(s: SignalState, t: Long, enter: Boolean, zone: ZoneId) {
        val d = day(s, t, zone)
        if (enter) {
            if (d.workArrive == null || t < d.workArrive!!) d.workArrive = t
        } else if (d.workLeave == null || t > d.workLeave!!) {
            d.workLeave = t
        }
    }

    /** Interruption tracking: counts only, never content. */
    fun countNotification(s: SignalState, t: Long, zone: ZoneId) {
        val d = day(s, t, zone)
        d.notificationsByHour[Instant.ofEpochMilli(t).atZone(zone).hour]++
        d.hasNotificationCounts = true
    }

    /** Unlocks inside [start, end) – sleep disruptions for a confirmed sleep period. */
    fun countUnlocks(events: List<Evt>, start: Long, end: Long): Int = events.count { it.kind == EvtKind.UNLOCK && it.t in start until end }

    /** Drops aggregates older than [keepDays] days. */
    fun prune(s: SignalState, today: LocalDate, keepDays: Long = 60) {
        val cutoff = today.minusDays(keepDays).toString()
        s.days.keys.filter { it < cutoff }.forEach { s.days.remove(it) }
    }
}
