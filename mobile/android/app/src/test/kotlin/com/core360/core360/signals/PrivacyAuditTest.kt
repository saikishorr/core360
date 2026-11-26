package com.core360.core360.signals

import java.time.ZoneId
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** Synthetic fixtures only; these exercise pure processing, not Android consent or services. */
class PrivacyAuditTest {
    @Test
    fun `payment shaped text can retain an unlabeled code in merchant`() {
        val parsed = PaymentParser.parse("Rs 123 paid to QA 482910", null, "qa.synthetic", 1000)!!
        assertEquals("QA 482910", parsed.merchant)
    }

    @Test
    fun `otp in title rejects an otherwise valid payment body`() {
        assertNull(PaymentParser.parse("OTP 482910", "Rs 123 paid to QA Merchant", "qa.synthetic", 1000))
    }

    @Test
    fun `one time password in body rejects a payment title`() {
        assertNull(PaymentParser.parse("Rs 123 paid to QA Merchant", "Your one-time password is 482910", "qa.synthetic", 1000))
    }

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
