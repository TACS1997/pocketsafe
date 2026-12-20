package com.pocketsafe.imports

import android.content.Context
import android.net.Uri
import com.pocketsafe.AppDb
import com.pocketsafe.norm
import com.tom_roush.pdfbox.android.PDFBoxResourceLoader
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.text.PDFTextStripper
import java.nio.charset.Charset

/** What a picked file turned out to be. */
sealed class Loaded {
    data class Ready(val statement: Statement) : Loaded()
    /** A table we don't know yet: the user teaches the columns ([guess] pre-filled when the names look familiar). */
    data class Teach(val table: List<List<String>>, val guess: Mapping?) : Loaded()
    data object UnknownPdf : Loaded()
    data object Unreadable : Loaded()
}

/** The column-name row identifies a bank's file layout, so a taught mapping is found again next time. */
fun signature(header: List<String>) = header.joinToString("|") { norm(it) }

fun pdfLines(ctx: Context, bytes: ByteArray): List<String> {
    PDFBoxResourceLoader.init(ctx.applicationContext)
    return PDDocument.load(bytes).use { PDFTextStripper().apply { sortByPosition = true }.getText(it) }.lines()
}

/** CSVs from Portuguese banks are often Windows-1252, not UTF-8. */
private fun text(bytes: ByteArray): String {
    val utf = bytes.toString(Charsets.UTF_8)
    return if ('\uFFFD' in utf) bytes.toString(Charset.forName("windows-1252")) else utf
}

suspend fun load(ctx: Context, uri: Uri): Loaded {
    val bytes = runCatching { ctx.contentResolver.openInputStream(uri)!!.use { it.readBytes() } }.getOrNull() ?: return Loaded.Unreadable
    if (bytes.size > 4 && String(bytes, 0, 4) == "%PDF") {
        val lines = runCatching { pdfLines(ctx, bytes) }.getOrNull() ?: return Loaded.Unreadable
        return parseNovoBanco(lines)?.let { Loaded.Ready(it) } ?: Loaded.UnknownPdf
    }
    val table = runCatching { if (bytes.size > 2 && bytes[0] == 'P'.code.toByte() && bytes[1] == 'K'.code.toByte()) readXlsx(bytes) else readCsv(text(bytes)) }
        .getOrNull()?.takeIf { it.isNotEmpty() } ?: return Loaded.Unreadable
    readRevolut(table)?.let { return Loaded.Ready(it) }
    val dao = AppDb.dao(ctx)
    for (saved in dao.mappings()) {
        val m = Mapping.of(saved.json)
        if (table.getOrNull(m.headerRow)?.let(::signature) == saved.bank) return Loaded.Ready(Statement("", applyMapping(table, m), checked = false))
    }
    return Loaded.Teach(table, guessMapping(table))
}
