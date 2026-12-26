package com.budget.tracker_app

import android.content.Context
import com.tom_roush.pdfbox.android.PDFBoxResourceLoader
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.text.PDFTextStripper
import com.tom_roush.pdfbox.text.TextPosition
import java.io.File
import java.time.LocalDate

// PocketSafe: bank statement reading (from PocketSafe 0.1). The app only uses it to check and correct what is already recorded.

fun statementLines(ctx: Context, file: File): List<String> {
    PDFBoxResourceLoader.init(ctx.applicationContext)
    val glyphs = mutableListOf<Glyph>()
    PDDocument.load(file).use {
        object : PDFTextStripper() {
            override fun writeString(text: String, positions: List<TextPosition>) = positions.forEach { t ->
                if (t.dir == 0f) glyphs += Glyph(currentPageNo, t.xDirAdj, t.yDirAdj, t.widthDirAdj, t.widthOfSpace, t.unicode)
            }
        }.getText(it)
    }
    return glyphLines(glyphs)
}

/** A letter of the PDF: page, left edge, baseline, width, and how wide a space is in its font. */
data class Glyph(val page: Int, val x: Float, val y: Float, val width: Float, val space: Float, val text: String)

/** The letters as lines of text: same baseline, left to right. PdfBox's own sorting goes by letter height, which some
 *  statements declare taller than the line spacing: it then shuffles neighbouring lines together. */
fun glyphLines(glyphs: List<Glyph>): List<String> {
    val lines = mutableListOf<MutableList<Glyph>>()
    for (g in glyphs.filter { it.text.isNotBlank() }.sortedWith(compareBy({ it.page }, { it.y }))) {
        val line = lines.lastOrNull()
        if (line != null && line[0].page == g.page && g.y - line[0].y < 2f) line += g else lines += mutableListOf(g)
    }
    return lines.map { line ->
        val sorted = line.sortedBy { it.x }
        sorted.withIndex().joinToString("") { (i, g) ->
            val gap = if (i == 0) 0f else g.x - (sorted[i - 1].x + sorted[i - 1].width)
            if (gap > g.space * 0.3f) " " + g.text else g.text
        }
    }
}

/** "1.234,56", "-12,40", "12,40-" → cents with sign; a decimal mark is the separator followed by exactly 1–2 digits. */
fun statementAmount(text: String): Long? {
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

data class Row(val date: Long, val description: String, val cents: Long, val section: String = "", val balance: Long = 0)

/**
 * [checked]: the rows add up to the totals printed on the statement (nothing missed or misread).
 * [from], [to]: the days it covers as printed (a month, but not always from the 1st), epoch days.
 * [opening]: the balance before the first row, when the statement prints it (sets an empty account's starting balance).
 */
data class Statement(val bank: String, val rows: List<Row>, val checked: Boolean, val opening: Long? = null,
    val from: Long? = null, val to: Long? = null)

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
private val SECTION = Regex("""^CONTA (.+?) nº [\d ]+ de (\d\d\.\d\d\.\d{4})(?: a (\d\d\.\d\d\.\d{4}))?""")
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
    var from: Long? = null; var to: Long? = null
    var last = -1      // index in rows of the movement whose description may continue
    var extra = 0      // continuation lines added to it
    for (raw in lines) {
        val l = raw.trim().replace(Regex("\\s+"), " ")
        SECTION.find(l)?.let {
            section = it.groupValues[1]; last = -1
            from = parseDate(it.groupValues[2]); to = parseDate(it.groupValues[3])
        }
        if (section == null) continue
        OPENING.find(l)?.let { balance = statementAmount(it.groupValues[1])!!; debit = 0; credit = 0; last = -1 }?.let { continue }
        val r = ROW.find(l)
        if (r != null) {
            val amount = statementAmount(r.groupValues[4])!!
            val newBalance = statementAmount(r.groupValues[5])!!
            val delta = newBalance - balance
            if (opening == null) opening = balance
            if (kotlin.math.abs(delta) != amount) checked = false
            balance = newBalance
            if (delta < 0) debit += -delta else credit += delta
            val date = parseDate(r.groupValues[2]) ?: parseDate(r.groupValues[1])!!
            rows += Row(date, r.groupValues[3], delta, section!!, newBalance)
            last = rows.lastIndex; extra = 0
            continue
        }
        TOTAL.find(l)?.let {
            if (statementAmount(it.groupValues[1]) != debit || statementAmount(it.groupValues[2]) != credit) checked = false
            section = null; last = -1
        }?.let { continue }
        if (NOT_TEXT.containsMatchIn(l)) { if (!l.startsWith("Data") && !l.startsWith("Valor")) last = -1; continue }
        if (last >= 0 && extra < 2 && l.isNotEmpty() && l.length < 60) {
            rows[last] = rows[last].copy(description = rows[last].description + " " + l)
            extra++
        } else last = -1
    }
    return Statement("Novo Banco", rows, checked, opening, from, to)
}
// Bank wording around the shop name (Portuguese statements and notifications).
private val NOISE = listOf(
    """compra\s+(mb\s*way|mbway|mb|internet|contactless)?\s*""",
    """transa[cç][aã]o\s+visa\s+ordem\s+cliente\s*""",
    """trf\s+imediata\s+c/cart[aã]o\s+\(mb\s*way\)-app\s+terceiros\s+p/\s*""",
    """trf\s+imediata\s+sepa\+?\s+(de|para)\s+""",
    """trf\.?\s+(mb\s*way\s+)?(de|para)\s+""",
    """transfer[eê]ncia\s+(mb\s*way\s+)?(de|para)\s+""",
    """cobran[cç]a\s+sdd\s+""",
    """pagamento\s+(de\s+servi[cç]os\s+)?""",
    """cart[aã]o\s*\*+\s*\d+\*?""",
    """\d+[.,]\d{2}\s*eur\b""",
    """\bwww\.""",
    """\.(com|pt|nl|es|de|ie)\b""",
).map { Regex(it, RegexOption.IGNORE_CASE) }

/**
 * "Compra Mbway Cartão **** 977* Mil Sabores Aveiro" → "Mil Sabores Aveiro"; "Www.Amazon Md6og2355 18,26 Eur Cartão ****977*" → "Amazon".
 * Words that look like codes (order, phone and card numbers) are dropped.
 */
fun merchantOf(description: String): String {
    var s = description
    NOISE.forEach { s = it.replace(s, " ") }
    // Codes have several digits ("Md6og2355"); a shop name can have one ("Companhiade4patas").
    val words = s.split(Regex("\\s+")).filter { w -> w.count(Char::isLetter) >= 1 && (w.none(Char::isDigit) || (w.count(Char::isDigit) == 1 && w.count(Char::isLetter) >= 5)) }
    return words.joinToString(" ").trim(' ', '-', '*', '.', ',').ifBlank { description.trim() }
}

