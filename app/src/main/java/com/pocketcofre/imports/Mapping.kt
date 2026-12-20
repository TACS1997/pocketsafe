package com.pocketcofre.imports

import com.pocketcofre.norm
import com.pocketcofre.parseAmount
import org.json.JSONObject
import java.time.LocalDate

/**
 * Which columns of a bank's CSV/Excel file hold what ("teach it once", saved per bank). Either [amountCol]
 * (signed) or [debitCol]/[creditCol]. Columns are 0-based; [headerRow] is the row with the column names.
 */
data class Mapping(
    val headerRow: Int, val dateCol: Int, val descCol: Int,
    val amountCol: Int = -1, val debitCol: Int = -1, val creditCol: Int = -1, val dayFirst: Boolean = true,
) {
    fun json(): String = JSONObject().put("h", headerRow).put("d", dateCol).put("t", descCol).put("a", amountCol)
        .put("db", debitCol).put("cr", creditCol).put("df", dayFirst).toString()
    companion object {
        fun of(s: String) = JSONObject(s).run { Mapping(getInt("h"), getInt("d"), getInt("t"), getInt("a"), getInt("db"), getInt("cr"), getBoolean("df")) }
    }
}

/** A date cell: text date, or an Excel day number (days since 1899-12-30). */
private fun cellDate(s: String, dayFirst: Boolean): Long? = parseDate(s, dayFirst)
    ?: s.toDoubleOrNull()?.takeIf { it in 20000.0..80000.0 }?.let { it.toLong() - 25569 }

/** Excel keeps amounts as plain numbers ("-12.4"); CSVs as text ("-12,40"). */
private fun cellAmount(s: String): Long? =
    if (Regex("""^-?\d+(\.\d+)?(E-?\d+)?$""").matches(s.trim())) Math.round(s.trim().toDouble() * 100) else parseAmount(s)

fun applyMapping(table: List<List<String>>, m: Mapping): List<Row> = table.drop(m.headerRow + 1).mapNotNull { r ->
    val date = cellDate(r.getOrElse(m.dateCol) { "" }, m.dayFirst) ?: return@mapNotNull null
    val cents = if (m.amountCol >= 0) cellAmount(r.getOrElse(m.amountCol) { "" }) ?: return@mapNotNull null
    else {
        val d = cellAmount(r.getOrElse(m.debitCol) { "" }) ?: 0
        val c = cellAmount(r.getOrElse(m.creditCol) { "" }) ?: 0
        c - kotlin.math.abs(d)
    }
    if (cents == 0L) null else Row(date, r.getOrElse(m.descCol) { "" }.replace(Regex("\\s+"), " ").trim(), cents)
}

private fun col(header: List<String>, vararg words: String) =
    header.indexOfFirst { h -> val n = norm(h); words.any { n.contains(it) } }

/** Finds the header row and the usual Portuguese/English column names; null when it can't tell (then the user teaches it). */
fun guessMapping(table: List<List<String>>): Mapping? {
    for ((i, h) in table.take(25).withIndex()) {
        val date = col(h, "data valor", "value date").takeIf { it >= 0 } ?: col(h, "data", "date")
        val desc = col(h, "descri", "movimento", "detalhe", "description", "concept", "referencia")
        if (date < 0 || desc < 0 || desc == date) continue
        val debit = col(h, "debito", "debit", "saida", "levantamento")
        val credit = col(h, "credito", "credit", "entrada", "deposito")
        val amount = h.indexOfFirst { c -> val n = norm(c)
            listOf("montante", "importancia", "amount", "valor").any { n.contains(it) } && !n.contains("data") && !n.contains("date") && !n.contains("saldo") }
        val dayFirst = table.drop(i + 1).take(30).map { it.getOrElse(date) { "" } }
            .none { Regex("""^\d{1,2}[./-](1[3-9]|2\d|3[01])[./-]""").containsMatchIn(it) }
        if (debit >= 0 && credit >= 0) return Mapping(i, date, desc, debitCol = debit, creditCol = credit, dayFirst = dayFirst)
        if (amount >= 0) return Mapping(i, date, desc, amountCol = amount, dayFirst = dayFirst)
    }
    return null
}

/** Revolut's CSV export: only completed rows; the fee is money out too. */
fun readRevolut(table: List<List<String>>): Statement? {
    val h = table.firstOrNull() ?: return null
    val started = h.indexOf("Started Date"); val desc = h.indexOf("Description"); val amount = h.indexOf("Amount")
    val fee = h.indexOf("Fee"); val state = h.indexOf("State"); val cur = h.indexOf("Currency")
    if (started < 0 || desc < 0 || amount < 0 || state < 0) return null
    val rows = table.drop(1).filter { it.getOrNull(state) == "COMPLETED" }.mapNotNull { r ->
        val day = runCatching { LocalDate.parse(r[started].take(10)).toEpochDay() }.getOrNull() ?: return@mapNotNull null
        val cents = (cellAmount(r[amount]) ?: return@mapNotNull null) - kotlin.math.abs(cellAmount(r.getOrElse(fee) { "0" }) ?: 0)
        Row(day, r[desc], cents, section = r.getOrElse(cur) { "" })
    }
    return Statement("Revolut", rows, checked = true)
}
