package com.pocketcofre

import java.text.NumberFormat
import java.util.Currency
import java.util.Locale
import kotlin.math.absoluteValue

/**
 * "1.234,56", "1,234.56", "-12,40 €", "€12.40", "24,51" → cents (sign kept). The last `,` or `.` followed by
 * exactly 1–2 digits is the decimal mark; any other separator is a thousands mark. Null when there is no number.
 */
fun parseAmount(text: String): Long? {
    val t = text.replace('\u2212', '-').replace(Regex("""[^\d,.\-+]"""), "")
    val m = Regex("""^([+-]?)([\d.,]*\d)$""").find(t.trimEnd('-').trim('.', ',')) ?: return null
    val negative = m.groupValues[1] == "-" || text.trim().endsWith("-")
    val body = m.groupValues[2]
    val dec = Regex("""[.,](\d{1,2})$""").find(body)
    val whole = (if (dec != null) body.substring(0, dec.range.first) else body).replace(Regex("[.,]"), "")
    if (whole.isEmpty() && dec == null) return null
    val cents = (whole.ifEmpty { "0" }.toLongOrNull() ?: return null) * 100 + (dec?.groupValues?.get(1)?.padEnd(2, '0')?.toLong() ?: 0)
    return if (negative) -cents else cents
}

/** −1240, "EUR" → "-12,40 €" (pt) / "-€12.40" (en). */
fun formatMoney(cents: Long, currency: String, locale: Locale = Locale.getDefault()): String {
    val f = NumberFormat.getCurrencyInstance(locale)
    runCatching { f.currency = Currency.getInstance(currency) }
    f.minimumFractionDigits = 2; f.maximumFractionDigits = 2
    val s = f.format(cents.absoluteValue / 100.0)
    return if (cents < 0) "-$s" else s
}
