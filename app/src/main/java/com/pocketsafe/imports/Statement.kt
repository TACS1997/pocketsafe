package com.pocketsafe.imports

import java.time.LocalDate

/** One movement read from a statement. [cents] < 0 = money out. [date] is when it was bought/paid (value date when the bank gives one). */
data class Row(val date: Long, val description: String, val cents: Long, val section: String = "")

/**
 * [checked]: the rows add up to the totals printed on the statement (nothing missed or misread).
 * [opening]: the balance before the first row, when the statement prints it (sets an empty account's starting balance).
 */
data class Statement(val bank: String, val rows: List<Row>, val checked: Boolean, val opening: Long? = null)

/** "07.11.26" or "07/11/2026" or "2026-11-07" → epoch day; null if not a date. */
fun parseDate(s: String, dayFirst: Boolean = true): Long? = runCatching {
    val t = s.trim().take(10)
    Regex("""^(\d{4})-(\d{1,2})-(\d{1,2})""").find(t)?.let { m ->
        return@runCatching LocalDate.of(m.groupValues[1].toInt(), m.groupValues[2].toInt(), m.groupValues[3].toInt()).toEpochDay()
    }
    val m = Regex("""^(\d{1,2})[./-](\d{1,2})[./-](\d{2,4})""").find(t) ?: return@runCatching null
    var (a, b, y) = m.destructured.toList().map { it.toInt() }
    if (y < 100) y += 2000
    if (!dayFirst) a = b.also { b = a }
    LocalDate.of(y, b, a).toEpochDay()
}.getOrNull()
