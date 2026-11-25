package com.core360.core360.signals

import java.time.LocalDateTime
import java.time.ZoneId
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SignalMathTest {
    private val ist: ZoneId = ZoneId.of("Asia/Kolkata")

    private fun t(day: Int, h: Int, m: Int = 0) = LocalDateTime.of(2026, 3, day, h, m).atZone(ist).toInstant().toEpochMilli()

    private fun on(at: Long) = Evt(at, EvtKind.SCREEN_ON)
    private fun off(at: Long) = Evt(at, EvtKind.SCREEN_OFF)
    private fun unlock(at: Long) = Evt(at, EvtKind.UNLOCK)
    private fun fg(at: Long, pkg: String) = Evt(at, EvtKind.APP_FG, pkg)
    private fun bg(at: Long, pkg: String) = Evt(at, EvtKind.APP_BG, pkg)

    private val sleepPlan = Plan(sleepWindows = listOf(Window(t(10, 23), t(11, 7))))

    @Test
    fun `phone-free stretch across midnight is the sleep estimate with wake unlock`() {
        val s = SignalState()
        val events = listOf(
            on(t(10, 22, 0)), unlock(t(10, 22, 0)), off(t(10, 23, 30)),
            on(t(11, 1, 10)), off(t(11, 1, 12)), // a short wake-up glance (no unlock)
            on(t(11, 6, 45)), unlock(t(11, 6, 46)), off(t(11, 7, 0)),
        )
        SignalMath.process(s, events, sleepPlan, ist, until = t(11, 8))

        val day = s.days["2026-03-11"]!!
        assertEquals(t(11, 1, 12), day.freeStart)
        assertEquals(t(11, 6, 45), day.freeEnd)
        assertEquals(t(11, 6, 46), day.firstUnlockAfterFree)
        // Best overlap with 23:00–07:00 is the 01:12–06:45 stretch (333 min) vs 23:30–01:10 (100 min).
        assertEquals(t(11, 1, 12), day.sleepStart)
        assertEquals(t(11, 6, 45), day.sleepEnd)
        assertEquals(t(11, 6, 46), day.wakeUnlock)
        assertEquals(1, day.unlocks)
        // 22:00–23:30 on day 10 (90 min, of which 22:00–23:00 is the late-night hour), 2 + 15 min on day 11.
        assertEquals(90 * MINUTE, s.days["2026-03-10"]!!.screenOnMs)
        assertEquals(17 * MINUTE, day.screenOnMs)
        assertEquals(60 * MINUTE, day.lateNightMs)
    }

    @Test
    fun `screen time is split at local midnight`() {
        val s = SignalState()
        SignalMath.process(s, listOf(on(t(10, 23, 50)), off(t(11, 0, 20))), Plan(), ist, until = t(11, 1))
        assertEquals(10 * MINUTE, s.days["2026-03-10"]!!.screenOnMs)
        assertEquals(20 * MINUTE, s.days["2026-03-11"]!!.screenOnMs)
    }

    @Test
    fun `missing events are tolerated`() {
        val s = SignalState()
        val events = listOf(
            on(t(10, 9)), on(t(10, 9, 5)), // duplicate ON: the earlier start is kept
            off(t(10, 9, 30)), off(t(10, 9, 40)), // duplicate OFF: the stretch starts at the first
            unlock(t(10, 10)), // unlock without SCREEN_ON implies the screen came on
            off(t(10, 10, 15)),
        )
        SignalMath.process(s, events, Plan(), ist, until = t(10, 11))
        val d = s.days["2026-03-10"]!!
        assertEquals(45 * MINUTE, d.screenOnMs)
        assertEquals(30, d.freeMinutes)
        assertEquals(1, d.unlocks)
    }

    @Test
    fun `incremental runs give the same result as one run`() {
        val events = listOf(
            on(t(10, 22)), unlock(t(10, 22)), off(t(10, 23, 30)),
            on(t(11, 6, 45)), unlock(t(11, 6, 46)), off(t(11, 7)),
        )
        val once = SignalState().also { SignalMath.process(it, events, sleepPlan, ist, until = t(11, 8)) }
        val twice = SignalState()
        SignalMath.process(twice, events.filter { it.t < t(11, 3) }, sleepPlan, ist, until = t(11, 3))
        SignalMath.process(twice, events, sleepPlan, ist, until = t(11, 8)) // the OS returns everything; older events are skipped

        for (key in listOf("2026-03-10", "2026-03-11")) {
            val a = once.days[key]!!
            val b = twice.days[key]!!
            assertEquals(a.screenOnMs, b.screenOnMs)
            assertEquals(a.unlocks, b.unlocks)
            assertEquals(a.freeStart, b.freeStart)
            assertEquals(a.sleepEnd, b.sleepEnd)
        }
    }

    @Test
    fun `api 24-27 fallback derives approximate screen sessions from app events`() {
        val s = SignalState()
        val events = listOf(
            fg(t(10, 8), "com.whatsapp"), bg(t(10, 8, 10), "com.whatsapp"),
            fg(t(10, 8, 10), "com.android.launcher"), bg(t(10, 8, 15), "com.android.launcher"), // screen off at 08:15
            fg(t(10, 12), "com.whatsapp"), bg(t(10, 12, 30), "com.whatsapp"),
        )
        SignalMath.process(s, events, Plan(), ist, until = t(10, 13), approximate = true)
        val d = s.days["2026-03-10"]!!
        assertTrue(d.approximate)
        assertEquals(2, d.unlocks)
        assertEquals((15 + 30) * MINUTE, d.screenOnMs)
        assertEquals(t(10, 8, 15), d.freeStart)
        assertEquals(t(10, 12), d.freeEnd)
    }

    @Test
    fun `distraction and study apps are measured during study blocks with doomscroll detection`() {
        val s = SignalState()
        val plan = Plan(
            studyBlocks = listOf(Window(t(10, 14), t(10, 16))),
            distractionApps = setOf("com.instagram.android", "com.google.android.youtube"),
            studyApps = setOf("org.leetcode"),
        )
        val events = listOf(
            on(t(10, 13, 50)),
            fg(t(10, 13, 50), "com.instagram.android"),
            fg(t(10, 14, 10), "com.google.android.youtube"), // switching distraction apps is one unbroken session
            bg(t(10, 14, 30), "com.google.android.youtube"),
            fg(t(10, 14, 30), "org.leetcode"), bg(t(10, 15, 30), "org.leetcode"),
            off(t(10, 15, 30)),
        )
        SignalMath.process(s, events, plan, ist, until = t(10, 17))
        val d = s.days["2026-03-10"]!!
        assertEquals(40 * MINUTE, d.distractionMs)
        assertEquals(30 * MINUTE, d.distractionDuringStudyMs)
        assertEquals(60 * MINUTE, d.studyAppDuringStudyMs)
        assertEquals(1, d.doomscrollSessions)
    }

    @Test
    fun `short distraction outside study blocks is not a doomscroll`() {
        val s = SignalState()
        val plan = Plan(studyBlocks = listOf(Window(t(10, 14), t(10, 16))), distractionApps = setOf("x"))
        SignalMath.process(s, listOf(fg(t(10, 9), "x"), bg(t(10, 10), "x")), plan, ist, until = t(10, 11))
        assertEquals(0, s.days["2026-03-10"]!!.doomscrollSessions)
        assertEquals(60 * MINUTE, s.days["2026-03-10"]!!.distractionMs)
    }

    @Test
    fun `steps are split by day, survive a reboot and give still stretches on shift`() {
        val s = SignalState()
        val plan = Plan(shiftWindows = listOf(Window(t(10, 21), t(11, 5))))
        SignalMath.applySteps(s, t(10, 18), 10_000, plan, ist)
        SignalMath.applySteps(s, t(10, 22), 10_000, plan, ist) // nothing while seated on shift
        SignalMath.applySteps(s, t(11, 2), 12_000, plan, ist) // 2000 steps 22:00–02:00, half before midnight
        SignalMath.applySteps(s, t(11, 6), 500, plan, ist) // rebooted: counter restarted

        assertEquals(1_000L, s.days["2026-03-10"]!!.steps)
        assertEquals(1_500L, s.days["2026-03-11"]!!.steps)
        assertEquals(60, s.days["2026-03-10"]!!.longestStillOnShiftMin)
    }

    @Test
    fun `geofence keeps first arrival and last departure and notifications are counted per hour`() {
        val s = SignalState()
        SignalMath.applyGeofence(s, t(10, 8, 55), true, ist)
        SignalMath.applyGeofence(s, t(10, 13), false, ist)
        SignalMath.applyGeofence(s, t(10, 13, 40), true, ist)
        SignalMath.applyGeofence(s, t(10, 18, 10), false, ist)
        SignalMath.countNotification(s, t(10, 9, 1), ist)
        SignalMath.countNotification(s, t(10, 9, 59), ist)
        val d = s.days["2026-03-10"]!!
        assertEquals(t(10, 8, 55), d.workArrive)
        assertEquals(t(10, 18, 10), d.workLeave)
        assertEquals(2, d.notificationsByHour[9])
        assertTrue(d.hasNotificationCounts)
    }

    @Test
    fun `disruptions count unlocks inside the confirmed sleep and old days are pruned`() {
        val events = listOf(unlock(t(10, 23, 50)), unlock(t(11, 2)), unlock(t(11, 7, 30)))
        assertEquals(2, SignalMath.countUnlocks(events, t(10, 23), t(11, 7)))

        val s = SignalState()
        SignalMath.process(s, listOf(on(t(1, 9)), off(t(1, 10))), Plan(), ist, until = t(1, 11))
        SignalMath.prune(s, java.time.LocalDate.of(2026, 5, 1))
        assertFalse(s.days.containsKey("2026-03-01"))
        assertNull(s.days["2026-03-01"])
    }
}
