package com.pocketcofre.imports

import org.xml.sax.Attributes
import org.xml.sax.helpers.DefaultHandler
import java.io.ByteArrayInputStream
import java.util.zip.ZipInputStream
import javax.xml.parsers.SAXParserFactory

/** CSV text → rows of cells. Separator guessed from the first lines (`;` is usual in Portugal, `,` for Revolut, or tab). */
fun readCsv(text: String): List<List<String>> {
    val t = text.removePrefix("\uFEFF")
    val head = t.lineSequence().take(10).joinToString("\n")
    val sep = listOf(';', ',', '\t').maxBy { c -> head.count { it == c } }
    val rows = mutableListOf<List<String>>()
    var cell = StringBuilder(); var row = mutableListOf<String>(); var quoted = false
    var i = 0
    while (i < t.length) {
        val c = t[i]
        when {
            quoted && c == '"' && t.getOrNull(i + 1) == '"' -> { cell.append('"'); i++ }
            c == '"' -> quoted = !quoted
            !quoted && c == sep -> { row += cell.toString().trim(); cell = StringBuilder() }
            !quoted && (c == '\n' || c == '\r') -> {
                if (c == '\r' && t.getOrNull(i + 1) == '\n') i++
                row += cell.toString().trim(); cell = StringBuilder()
                if (row.any { it.isNotEmpty() }) rows += row
                row = mutableListOf()
            }
            else -> cell.append(c)
        }
        i++
    }
    row += cell.toString().trim()
    if (row.any { it.isNotEmpty() }) rows += row
    return rows
}

/** First sheet of an .xlsx file → rows of cells (numbers as Excel writes them; dates stay Excel day numbers). */
fun readXlsx(bytes: ByteArray): List<List<String>> {
    val files = mutableMapOf<String, ByteArray>()
    ZipInputStream(ByteArrayInputStream(bytes)).use { z ->
        generateSequence { z.nextEntry }.forEach { e ->
            if (e.name == "xl/sharedStrings.xml" || e.name.startsWith("xl/worksheets/sheet")) files[e.name] = z.readBytes()
        }
    }
    val shared = mutableListOf<String>()
    files["xl/sharedStrings.xml"]?.let { sax(it, object : DefaultHandler() {
        var inSi = false; var inT = false; val sb = StringBuilder()
        override fun startElement(u: String?, l: String?, q: String, a: Attributes?) {
            when (q) { "si" -> { inSi = true; sb.clear() }; "t" -> inT = inSi }
        }
        override fun endElement(u: String?, l: String?, q: String) {
            when (q) { "t" -> inT = false; "si" -> { inSi = false; shared += sb.toString() } }
        }
        override fun characters(ch: CharArray, s: Int, n: Int) { if (inT) sb.append(ch, s, n) }
    }) }
    val sheet = files.keys.filter { it.startsWith("xl/worksheets/sheet") }
        .minByOrNull { it.filter(Char::isDigit).toIntOrNull() ?: 0 } ?: return emptyList()
    val rows = mutableListOf<List<String>>()
    sax(files[sheet]!!, object : DefaultHandler() {
        var row = sortedMapOf<Int, String>(); var col = 0; var type = ""; var inV = false; val sb = StringBuilder()
        override fun startElement(u: String?, l: String?, q: String, a: Attributes) {
            when (q) {
                "row" -> row = sortedMapOf()
                "c" -> { col = colIndex(a.getValue("r") ?: ""); type = a.getValue("t") ?: ""; sb.clear() }
                "v", "t" -> inV = true
            }
        }
        override fun endElement(u: String?, l: String?, q: String) {
            when (q) {
                "v", "t" -> inV = false
                "c" -> row[col] = if (type == "s") shared.getOrElse(sb.toString().trim().toIntOrNull() ?: -1) { "" } else sb.toString()
                "row" -> if (row.isNotEmpty()) rows += (0..row.lastKey()).map { row[it]?.trim() ?: "" }
            }
        }
        override fun characters(ch: CharArray, s: Int, n: Int) { if (inV) sb.append(ch, s, n) }
    })
    return rows
}

private fun colIndex(ref: String) = ref.takeWhile { it.isLetter() }.fold(0) { acc, c -> acc * 26 + (c.uppercaseChar() - 'A' + 1) } - 1

private fun sax(bytes: ByteArray, h: DefaultHandler) = SAXParserFactory.newInstance().newSAXParser().parse(ByteArrayInputStream(bytes), h)
