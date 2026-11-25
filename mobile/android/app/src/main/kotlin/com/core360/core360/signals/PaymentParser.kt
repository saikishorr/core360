package com.core360.core360.signals

import kotlin.math.abs

enum class Direction { DEBIT, CREDIT }

enum class DraftKind { PAYMENT, FOOD_DELIVERY, INCOME, REFUND }

/** The only fields kept from a payment notification. The notification text itself is discarded after parsing. */
data class ParsedPayment(
    val amountMinor: Long,
    val direction: Direction,
    val merchant: String?,
    val kind: DraftKind,
    val at: Long,
    val sourceApp: String,
)

/**
 * Pure parser for common Indian UPI / bank / wallet / food-delivery notification formats
 * (₹, Rs., Rs, INR; "debited", "credited", "paid to", "received from", "spent … at"). Returns null for anything that is
 * not a completed money movement (OTPs, payment requests, reminders, offers, future debits).
 */
object PaymentParser {
    private val amount = Regex("""(?:₹|\bRs\.?|\bINR)\s?([0-9]{1,3}(?:,[0-9]{2,3})*(?:\.[0-9]{1,2})?|[0-9]+(?:\.[0-9]{1,2})?)""", RegexOption.IGNORE_CASE)

    private val ignore = Regex(
        """\botp\b|one[- ]time password|\brequested\b|request(?:ed)? (?:of|for)|collect request|\bwill be (?:debited|charged|deducted)|""" +
            """\bdue\b|\bstatement\b|\bminimum amount\b|cashback (?:of )?up ?to|\boffer\b|\bdeclined\b|\bfailed\b|\bunsuccessful\b|\breversed\b|\bauto-?pay (?:set|request)""",
        RegexOption.IGNORE_CASE,
    )

    private val debit = Regex("""\bdebited\b|\bpaid\b|\bsent\b|\bspent\b|\bwithdrawn\b|\bpurchase\b|payment of|\bdebit\b""", RegexOption.IGNORE_CASE)
    private val credit = Regex("""\bcredited\b|\breceived\b|\brefund(?:ed)?\b|\bcredit\b(?! card)|added to your""", RegexOption.IGNORE_CASE)

    private val merchantPatterns = listOf(
        Regex("""\bpaid (?:₹\s?[0-9,.]+ )?to ([A-Za-z0-9][A-Za-z0-9 &.'_@-]{1,40}?)(?=\s+(?:on|via|using|from|for|successfully|is|was|ref|upi)\b|[.,!(]|$)""", RegexOption.IGNORE_CASE),
        Regex("""\breceived (?:₹\s?[0-9,.]+ )?from ([A-Za-z0-9][A-Za-z0-9 &.'_@-]{1,40}?)(?=\s+(?:on|via|in|to|is|ref|upi)\b|[.,!(]|$)""", RegexOption.IGNORE_CASE),
        Regex("""\bto VPA ([A-Za-z0-9._-]+@[A-Za-z0-9.]+)""", RegexOption.IGNORE_CASE),
        Regex("""\bby (?:a/c linked to )?VPA ([A-Za-z0-9._-]+@[A-Za-z0-9.]+)""", RegexOption.IGNORE_CASE),
        Regex("""\bpayment of (?:₹|Rs\.?|INR)\s?[0-9,.]+ to ([A-Za-z0-9][A-Za-z0-9 &.'_-]{1,40}?)(?=\s+(?:on|via|is|was|successful|successfully)\b|[.,!]|$)""", RegexOption.IGNORE_CASE),
        Regex("""\bspent (?:on [^.]*? )?at ([A-Za-z0-9][A-Za-z0-9 &.'_*-]{1,40}?)(?=\s+on\b|[.,]|$)""", RegexOption.IGNORE_CASE),
        Regex("""\border from ([A-Za-z0-9][A-Za-z0-9 &.'_-]{1,40}?)(?=\s+(?:is|has|was)\b|[.,!]|$)""", RegexOption.IGNORE_CASE),
        Regex("""\brefund (?:of (?:₹|Rs\.?|INR)\s?[0-9,.]+ )?from ([A-Za-z0-9][A-Za-z0-9 &.'_-]{1,40}?)(?=\s|[.,!]|$)""", RegexOption.IGNORE_CASE),
        Regex("""\bto ([A-Z][A-Za-z0-9 &.'_-]{1,40}?)(?=\s+(?:on|via|ref|upi)\b|[.,!(]|$)"""),
    )

    private val foodApps = setOf("in.swiggy.android", "com.application.zomato", "com.zeptoconsumerapp", "com.done.faasos", "com.dominos")
    private val foodMerchants = Regex("""swiggy|zomato|domino|pizza ?hut|mcdonald|kfc|burger ?king|faasos|behrouz|eatsure|zepto ?cafe|blinkit|starbucks|biryani""", RegexOption.IGNORE_CASE)
    private val salary = Regex("""\bsalary\b|\bsal\b|\bpayroll\b""", RegexOption.IGNORE_CASE)

    fun parse(title: String?, text: String?, pkg: String, postedAt: Long): ParsedPayment? {
        val body = listOfNotNull(title, text).joinToString(". ").replace('\n', ' ').trim()
        if (body.isEmpty() || ignore.containsMatchIn(body)) return null
        val m = amount.find(body) ?: return null
        val minor = toMinor(m.groupValues[1]) ?: return null
        if (minor <= 0) return null

        val d = debit.find(body)
        val c = credit.find(body)
        val direction = when {
            d != null && c != null -> if (d.range.first <= c.range.first) Direction.DEBIT else Direction.CREDIT
            d != null -> Direction.DEBIT
            c != null -> Direction.CREDIT
            pkg in foodApps && Regex("""\border\b""", RegexOption.IGNORE_CASE).containsMatchIn(body) -> Direction.DEBIT
            else -> return null
        }
        val merchant = merchantPatterns.firstNotNullOfOrNull { it.find(body)?.groupValues?.get(1)?.trim()?.trimEnd('.', '-') }?.takeIf { it.length >= 2 }
        val kind = when {
            direction == Direction.CREDIT && Regex("""\brefund""", RegexOption.IGNORE_CASE).containsMatchIn(body) -> DraftKind.REFUND
            direction == Direction.CREDIT && salary.containsMatchIn(body) -> DraftKind.INCOME
            direction == Direction.DEBIT && (pkg in foodApps || foodMerchants.containsMatchIn(merchant ?: "") || foodMerchants.containsMatchIn(body)) -> DraftKind.FOOD_DELIVERY
            direction == Direction.CREDIT -> DraftKind.INCOME
            else -> DraftKind.PAYMENT
        }
        return ParsedPayment(minor, direction, merchant, kind, postedAt, pkg)
    }

    /** "1,250.5" -> 125050 without floating point. */
    fun toMinor(raw: String): Long? {
        val s = raw.replace(",", "")
        val parts = s.split('.')
        val whole = parts[0].toLongOrNull() ?: return null
        val frac = if (parts.size > 1) parts[1].padEnd(2, '0').take(2).toLongOrNull() ?: return null else 0
        return whole * 100 + frac
    }
}

/**
 * The same payment often produces several notifications (bank + UPI app + merchant). Drafts with the same amount and
 * direction within 10 minutes and compatible merchants are one payment; the copy with a merchant name wins.
 */
object DraftDedupe {
    const val WINDOW_MS = 10 * 60_000L

    fun normalizeMerchant(m: String?): String? {
        if (m == null) return null
        val base = m.lowercase().substringBefore('@').replace(Regex("""[^a-z0-9 ]"""), " ").trim()
        return base.split(Regex("""\s+""")).firstOrNull { it.length >= 2 }
    }

    fun sameMerchant(a: String?, b: String?): Boolean {
        val x = normalizeMerchant(a)
        val y = normalizeMerchant(b)
        return x == null || y == null || x == y || x.startsWith(y) || y.startsWith(x)
    }

    fun isDuplicate(a: ParsedPayment, b: ParsedPayment): Boolean =
        a.amountMinor == b.amountMinor && a.direction == b.direction && abs(a.at - b.at) <= WINDOW_MS && sameMerchant(a.merchant, b.merchant)

    /** Stable key used for deterministic draft ids (one id per payment, whichever notification arrived first). */
    fun key(p: ParsedPayment): String = "${p.direction}:${p.amountMinor}:${p.at / WINDOW_MS}:${normalizeMerchant(p.merchant) ?: "-"}"

    /** Merges [incoming] into [queue]: returns the queue with either a new entry or the better copy of an existing one. */
    fun merge(queue: List<ParsedPayment>, incoming: ParsedPayment): Pair<List<ParsedPayment>, Boolean> {
        val i = queue.indexOfFirst { isDuplicate(it, incoming) }
        if (i < 0) return (queue + incoming) to true
        val existing = queue[i]
        val better = if (existing.merchant == null && incoming.merchant != null) existing.copy(merchant = incoming.merchant, kind = if (existing.kind == DraftKind.PAYMENT) incoming.kind else existing.kind) else existing
        return queue.toMutableList().also { it[i] = better } to false
    }
}
