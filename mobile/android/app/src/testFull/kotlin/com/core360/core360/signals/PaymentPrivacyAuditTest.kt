package com.core360.core360.signals

import java.time.ZoneId
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** Synthetic fixtures only; these exercise pure processing, not Android consent or services. */
class PaymentPrivacyAuditTest {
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

}
