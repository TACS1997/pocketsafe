package com.pocketsafe.imports

import com.pocketsafe.parseAmount

private val SECTION = Regex("""^CONTA (.+?) nº [\d ]+ de \d""")
private val OPENING = Regex("""^\d\d\.\d\d\.\d\d SALDO ANTERIOR (-?[\d.]+,\d\d)""")
private val ROW = Regex("""^(\d\d\.\d\d\.\d\d) (\d\d\.\d\d\.\d\d) (.+?) (-?[\d.]+,\d\d) (-?[\d.]+,\d\d-?)$""")
private val TOTAL = Regex("""^TOTAL (-?[\d.]+,\d\d) (-?[\d.]+,\d\d)$""")
// Page footer/header lines that can sit between a movement and the end of its wrapped description.
private val NOT_TEXT = Regex("""^(O Novo Banco|Sede:|Número único|Capital social|Extrato Integrado|EXTINT|Data Data|Valor Descritivo|Data$|SALDO|DE - Digital|Processado)""")

/**
 * Novo Banco "Extrato Integrado" PDF text (lines as PdfBox gives them). The debit/credit columns are not told
 * apart in the text, so the sign comes from the running balance; each section's TOTAL line checks the sums.
 * Null when the text is not a Novo Banco statement.
 */
fun parseNovoBanco(lines: List<String>): Statement? {
    if (lines.none { it.contains("EXTRATO INTEGRADO", true) } || lines.none { it.contains("Novo Banco", true) }) return null
    val rows = mutableListOf<Row>()
    var section: String? = null
    var balance = 0L
    var debit = 0L; var credit = 0L
    var checked = true
    var opening: Long? = null
    var last = -1      // index in rows of the movement whose description may continue
    var extra = 0      // continuation lines added to it
    for (raw in lines) {
        val l = raw.trim().replace(Regex("\\s+"), " ")
        SECTION.find(l)?.let { section = it.groupValues[1]; last = -1; return@let }
        if (section == null) continue
        OPENING.find(l)?.let { balance = parseAmount(it.groupValues[1])!!; debit = 0; credit = 0; last = -1 }?.let { continue }
        val r = ROW.find(l)
        if (r != null) {
            val amount = parseAmount(r.groupValues[4])!!
            val newBalance = parseAmount(r.groupValues[5])!!
            val delta = newBalance - balance
            if (opening == null) opening = balance
            if (kotlin.math.abs(delta) != amount) checked = false
            balance = newBalance
            if (delta < 0) debit += -delta else credit += delta
            val date = parseDate(r.groupValues[2]) ?: parseDate(r.groupValues[1])!!
            rows += Row(date, r.groupValues[3], delta, section!!)
            last = rows.lastIndex; extra = 0
            continue
        }
        TOTAL.find(l)?.let {
            if (parseAmount(it.groupValues[1]) != debit || parseAmount(it.groupValues[2]) != credit) checked = false
            section = null; last = -1
        }?.let { continue }
        if (NOT_TEXT.containsMatchIn(l)) { if (!l.startsWith("Data") && !l.startsWith("Valor")) last = -1; continue }
        if (last >= 0 && extra < 2 && l.isNotEmpty() && l.length < 60) {
            rows[last] = rows[last].copy(description = rows[last].description + " " + l)
            extra++
        } else last = -1
    }
    return Statement("Novo Banco", rows, checked, opening)
}
