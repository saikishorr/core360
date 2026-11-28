package com.core360.core360.signals

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class PaymentParserTest {
    private val t0 = 1_773_100_000_000L
    private val bank = "com.snapwork.hdfc"

    private fun p(title: String?, text: String?, pkg: String = bank, at: Long = t0) = PaymentParser.parse(title, text, pkg, at)

    @Test
    fun `bank upi debit sms style`() {
        val r = p(null, "Rs.450.00 debited from A/c XX1234 on 10-03-26 to VPA swiggy@icici (UPI Ref No 123456789012). Not you? Call 18002586161")!!
        assertEquals(45_000L, r.amountMinor)
        assertEquals(Direction.DEBIT, r.direction)
        assertEquals("swiggy@icici", r.merchant)
        assertEquals(DraftKind.FOOD_DELIVERY, r.kind)
    }

    @Test
    fun `google pay paid to with rupee symbol and thousands separator`() {
        val r = p("₹1,250 paid to Ramesh Kumar", "Paid via UPI from your HDFC Bank account", "com.google.android.apps.nbu.paisa.user")!!
        assertEquals(125_000L, r.amountMinor)
        assertEquals(Direction.DEBIT, r.direction)
        assertEquals("Ramesh Kumar", r.merchant)
        assertEquals(DraftKind.PAYMENT, r.kind)
    }

    @Test
    fun `phonepe payment of to merchant`() {
        val r = p("Payment Successful", "Payment of ₹299 to NETFLIX successful", "com.phonepe.app")!!
        assertEquals(29_900L, r.amountMinor)
        assertEquals("NETFLIX", r.merchant)
    }

    @Test
    fun `salary credit with indian grouping`() {
        val r = p(null, "Your a/c no. XXXXXXXX1234 is credited by Rs.52,000.00 on 01-03-26 by a/c linked to VPA acme.payroll@hdfcbank (UPI Ref no 401122). SALARY MAR")!!
        assertEquals(5_200_000L, r.amountMinor)
        assertEquals(Direction.CREDIT, r.direction)
        assertEquals(DraftKind.INCOME, r.kind)
        assertEquals("acme.payroll@hdfcbank", r.merchant)
    }

    @Test
    fun `card spend with INR and lakh grouping`() {
        val r = p(null, "INR 1,23,456.78 spent on HDFC Bank Credit Card x1234 at AMAZON on 2026-03-05:10:12:13. Avl Lmt INR 50,000")!!
        assertEquals(12_345_678L, r.amountMinor)
        assertEquals(Direction.DEBIT, r.direction)
        assertEquals("AMAZON", r.merchant)
    }

    @Test
    fun `rs with space and received from`() {
        assertEquals(250_000L, p(null, "Rs 2,500.00 debited from a/c **1234 on 05-03-26 to VPA zomato.payu@hdfcbank")!!.amountMinor)
        val r = p("Money received", "Received ₹500 from Priya Sharma", "com.phonepe.app")!!
        assertEquals(Direction.CREDIT, r.direction)
        assertEquals("Priya Sharma", r.merchant)
        assertEquals(50_000L, r.amountMinor)
    }

    @Test
    fun `food app order and refund`() {
        val order = p("Order confirmed", "Your order from Behrouz Biryani is confirmed. Paid ₹386.", "in.swiggy.android")!!
        assertEquals(DraftKind.FOOD_DELIVERY, order.kind)
        assertEquals("Behrouz Biryani", order.merchant)
        assertEquals(38_600L, order.amountMinor)

        val refund = p(null, "Rs.1,000 credited to your a/c XX1234 as refund from Myntra")!!
        assertEquals(DraftKind.REFUND, refund.kind)
        assertEquals(Direction.CREDIT, refund.direction)
    }

    @Test
    fun `otps requests offers and future debits are ignored`() {
        assertNull(p(null, "OTP for txn of Rs 500.00 at Amazon is 482910. Do not share it with anyone."))
        assertNull(p("Payment request", "Ramesh requested ₹200 from you on Google Pay", "com.google.android.apps.nbu.paisa.user"))
        assertNull(p(null, "Your SIP of Rs. 5,000 will be debited on 10-03-26"))
        assertNull(p(null, "Get cashback up to ₹100 on your next recharge!"))
        assertNull(p(null, "Your credit card statement is ready. Total due Rs 4,500"))
        assertNull(p(null, "Transaction of Rs 300 failed. Amount will be refunded"))
        assertNull(p("Hi", "No amount here"))
    }

    @Test
    fun `money is parsed without floating point`() {
        assertEquals(125_050L, PaymentParser.toMinor("1,250.5"))
        assertEquals(1L, PaymentParser.toMinor("0.01"))
        assertEquals(99_999_999L, PaymentParser.toMinor("9,99,999.99"))
    }

    @Test
    fun `duplicate notifications for one payment collapse into one draft`() {
        val bankMsg = p(null, "Rs.450.00 debited from A/c XX1234 to VPA swiggy@icici (UPI Ref No 1234)", at = t0)!!
        val upiApp = p("₹450 paid to Swiggy", "Paid via UPI", "com.google.android.apps.nbu.paisa.user", t0 + 40_000)!!
        val merchantApp = p("Order confirmed", "Your order is confirmed. Paid ₹450", "in.swiggy.android", t0 + 90_000)!!
        val laterSameAmount = p("₹450 paid to Swiggy", "Paid via UPI", "com.google.android.apps.nbu.paisa.user", t0 + 3 * 60 * 60_000)!!
        val otherMerchant = p("₹450 paid to Uber", "Paid via UPI", "com.google.android.apps.nbu.paisa.user", t0 + 60_000)!!

        assertTrue(DraftDedupe.isDuplicate(bankMsg, upiApp))
        assertTrue(DraftDedupe.isDuplicate(upiApp, merchantApp)) // merchant unknown in one copy
        assertFalse(DraftDedupe.isDuplicate(upiApp, laterSameAmount))
        assertFalse(DraftDedupe.isDuplicate(upiApp, otherMerchant))

        var queue = emptyList<ParsedPayment>()
        for (n in listOf(merchantApp, bankMsg, upiApp, otherMerchant, laterSameAmount)) queue = DraftDedupe.merge(queue, n).first
        assertEquals(3, queue.size)
        assertEquals("swiggy@icici", queue[0].merchant) // the merchant-less first copy was upgraded
        assertEquals("swiggy", DraftDedupe.normalizeMerchant(queue[0].merchant))
    }
}
