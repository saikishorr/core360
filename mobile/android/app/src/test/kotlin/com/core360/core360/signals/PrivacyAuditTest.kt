package com.core360.core360.signals

import java.time.ZoneId
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** Synthetic fixtures only; these exercise pure processing, not Android consent or services. */
class PrivacyAuditTest {
    @Test
    fun `duplicate and out of order arrivals keep first arrival last departure`() {
        val state = SignalState()
        val zone = ZoneId.of("UTC")
        listOf(3000L, 1000L, 1000L, 2000L).forEach { SignalMath.applyGeofence(state, it, true, zone) }
        listOf(6000L, 5000L, 6000L).forEach { SignalMath.applyGeofence(state, it, false, zone) }
        val day = state.days["1970-01-01"]!!
        assertEquals(1000L, day.workArrive)
        assertEquals(6000L, day.workLeave)
    }
}
