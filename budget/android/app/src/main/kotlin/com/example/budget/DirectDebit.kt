package com.budget.tracker_app

import java.time.LocalDate

// PocketSafe: "your statement arrived" and "your direct debit will be charged" emails, read from the mail app's notification (sender, subject and
// the start of the text). Any other email is ignored and never stored.

val MAIL_APPS = setOf("com.google.android.gm", "com.microsoft.office.outlook", "com.samsung.android.email.provider")

/** [cents] < 0, or 0 when the notification doesn't show the amount; [due] null when it shows no date to come. */
data class DirectDebit(val entity: String, val cents: Long, val due: LocalDate?)

private val DEBIT = Regex("""\b(debitos? diret[oa]s?|debitos? directos?|direct debits?|sepa dd|sdd)\b""")
// Adverts for setting one up, and receipts for ones that failed or were cancelled.
private val NOT_DEBIT = listOf("adira", "aderir", "adesao", "ative o debito", "ganhe", "desconto", "promo", "cancelad", "cancelled",
    "devolvid", "rejeitad", "returned", "set up a direct debit", "sign up")
private val EMAIL_AMOUNT = Regex("""(?:€|EUR)\s?(\d[\d.,]*)|(\d[\d.,]*)\s?(?:€|EUR\b|euros?\b)""", RegexOption.IGNORE_CASE)
private val ENTITY = Regex("""\b(?:entidade|credor|creditor|empresa)(?: credora)?\s*:\s*([^\n.,;|]{2,60})""", RegexOption.IGNORE_CASE)
private val DATE_ISO = Regex("""\b(\d{4})-(\d{2})-(\d{2})\b""")
private val DATE_DMY = Regex("""\b(\d{1,2})[./-](\d{1,2})[./-](\d{4}|\d{2})\b""")
private val MONTHS = listOf("jan", "fev", "mar", "abr", "mai", "jun", "jul", "ago", "set", "out", "nov", "dez")
private val MONTHS_EN = listOf("jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec")
private val DATE_WORDS = Regex("""\b(\d{1,2})(?: de)? ([a-z]{3})[a-z]*(?:(?: de)? (\d{4}))?\b""")

/** The dates written in the text, "30 de dezembro" without a year being the next one from [today]. */
private fun dates(text: String, today: LocalDate): List<LocalDate> {
    fun date(y: Int, m: Int, d: Int) = runCatching { LocalDate.of(if (y < 100) 2000 + y else y, m, d) }.getOrNull()
    return DATE_ISO.findAll(text).mapNotNull { m -> m.destructured.let { (y, mo, d) -> date(y.toInt(), mo.toInt(), d.toInt()) } }.toList() +
        DATE_DMY.findAll(text).mapNotNull { m -> m.destructured.let { (d, mo, y) -> date(y.toInt(), mo.toInt(), d.toInt()) } } +
        DATE_WORDS.findAll(norm(text)).mapNotNull { m ->
            val month = maxOf(MONTHS.indexOf(m.groupValues[2]), MONTHS_EN.indexOf(m.groupValues[2])) + 1
            val year = m.groupValues[3].toIntOrNull()
            if (month == 0) null
            else if (year != null) date(year, month, m.groupValues[1].toInt())
            else date(today.year, month, m.groupValues[1].toInt())?.let { if (it < today) it.plusYears(1) else it }
        }
}

/** The debit announced by an email notification ([sender], and subject + text), or null when it isn't one. */
fun directDebit(sender: String, text: String, today: LocalDate): DirectDebit? {
    val n = norm("$sender. $text")
    if (!DEBIT.containsMatchIn(n) || NOT_DEBIT.any { n.contains(it) }) return null
    val cents = EMAIL_AMOUNT.find(text)?.let { m -> parseAmount(m.groupValues[1].ifEmpty { m.groupValues[2] }) } ?: 0
    // The first date from today on, at most two months away (an invoice's own date is already past).
    val due = dates(text, today).filter { it >= today && it <= today.plusMonths(2) }.minOrNull()
    if (cents == 0L && due == null) return null // says "direct debit" but announces nothing
    val entity = ENTITY.find(text)?.groupValues?.get(1)?.trim() ?: sender.trim()
    return DirectDebit(entity.take(60), -cents, due)
}

private const val MONTH_WORDS = "janeiro|fevereiro|marco|abril|maio|junho|julho|agosto|setembro|outubro|novembro|dezembro"
private val STATEMENT_NUMBER = Regex("""\bextrac?to\b.{0,30}?\b(0?[1-9]|1[0-2])/20\d\d\b""")
private val STATEMENT_WORD = Regex("""\bextrac?to\b.{0,60}?\b($MONTH_WORDS)\b""")
private val STATEMENT_KIND = Regex("""\bextrac?to (digital|integrado|combinado|mensal|bancario|de conta|da sua conta)\b""")

/** The month (1 to 12, or 0 when it isn't said) of the bank statement an email brings ("Enviamos-lhe o extrato 12/2026
 *  da sua conta do mês dezembro em formato digital"), or null when it isn't one. */
fun statementEmail(text: String): Int? {
    val n = norm(text)
    STATEMENT_NUMBER.find(n)?.let { return it.groupValues[1].toInt() }
    if (!Regex("""\bconta\b""").containsMatchIn(n)) return null // Via Verde, cards and shops send "extratos" too
    STATEMENT_WORD.find(n)?.let { return MONTH_WORDS.split('|').indexOf(it.groupValues[1]) + 1 }
    return if (STATEMENT_KIND.containsMatchIn(n)) 0 else null
}
