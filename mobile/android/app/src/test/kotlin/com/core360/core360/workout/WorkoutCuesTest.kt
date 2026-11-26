package com.core360.core360.workout

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class WorkoutCuesTest {
    @Test
    fun beepsOnlyOnTheLastThreeSecondsAndTheTransition() {
        assertNull(WorkoutCues.beepFor(4))
        assertEquals(WorkoutCues.Beep.SHORT, WorkoutCues.beepFor(3))
        assertEquals(WorkoutCues.Beep.SHORT, WorkoutCues.beepFor(1))
        assertEquals(WorkoutCues.Beep.LONG, WorkoutCues.beepFor(0))
        assertNull(WorkoutCues.beepFor(-1))
    }

    @Test
    fun vibrationPatternsDifferPerTransition() {
        assertArrayEquals(longArrayOf(0, 300), WorkoutCues.vibrationFor("rest"))
        assertEquals(4, WorkoutCues.vibrationFor("work").size)
        assertArrayEquals(longArrayOf(0, 80), WorkoutCues.vibrationFor("unknown"))
    }

    @Test
    fun speechTextIsCleanedAndLimited() {
        assertEquals("Rest 15 seconds. Next: Jumping Jacks", WorkoutCues.speechText("  Rest 15 seconds.\n Next:\tJumping Jacks "))
        assertNull(WorkoutCues.speechText("   "))
        assertNull(WorkoutCues.speechText(null))
        assertEquals(WorkoutCues.MAX_SPEECH_CHARS, WorkoutCues.speechText("a".repeat(500))!!.length)
    }
}
