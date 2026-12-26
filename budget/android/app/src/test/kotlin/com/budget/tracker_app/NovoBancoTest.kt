package com.budget.tracker_app

import org.apache.pdfbox.pdmodel.PDDocument
import org.apache.pdfbox.text.PDFTextStripper
import org.apache.pdfbox.text.TextPosition
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.io.File
import java.time.LocalDate

class NovoBancoTest {
    private val fixture = javaClass.getResource("/novobanco.txt")!!.readText().lines()

    @Test fun readsRowsAcrossPageBreak() {
        val s = parseNovoBanco(fixture)!!
        assertEquals(7, s.rows.size)
        assertTrue(s.checked)
        val first = s.rows[0]
        assertEquals(LocalDate.of(2026, 2, 6).toEpochDay(), first.date) // value date
        assertEquals("Compra Mbway Cartão **** 123* Cafe Central Lisboa", first.description)
        assertEquals(-110L, first.cents)
        assertEquals(2000L, s.rows[1].cents) // credit: balance went up
        assertEquals("Www.Amazon Ab12cd345 30,00 Eur Cartão ****123*", s.rows[2].description)
        assertEquals("Comissão Proc. Transação Internacional Cartão ****123*", s.rows[5].description) // wrapped after the page footer
        assertEquals("Compra Mbway Cartão **** 123* Cafe Central Lisboa", s.rows[4].description)  // footer not glued on
        assertEquals(-2802L, s.rows[6].cents)
        assertEquals(15000L, s.opening) // not the empty savings section's 0,00
    }

    /** Letters declared taller than the line spacing (real statements): baselines still tell the lines apart. */
    @Test fun closeLinesAreNotShuffled() {
        fun word(text: String, x: Float, y: Float) = text.mapIndexed { i, c -> Glyph(1, x + i * 5, y, 5f, 4f, c.toString()) }
        assertEquals(listOf("Lidl 1,10", "Leiria 2,20"),
            glyphLines(word("2,20", 60f, 108.4f) + word("Lidl", 0f, 100f) + word("Leiria", 0f, 108f) + word("1,10", 60f, 100f)))
    }

    @Test fun wrongTotalIsNotChecked() {
        val bad = fixture.map { if (it.startsWith("TOTAL 61,60")) "TOTAL 62,60 20,00" else it }
        assertTrue(!parseNovoBanco(bad)!!.checked)
    }

    @Test fun otherTextIsNotNovoBanco() = assertNull(parseNovoBanco(listOf("Some other bank", "TOTAL 1,00 2,00")))

    /** The owner's real statements (outside the repo, only on the owner's PC, never in git). */
    @Test fun realStatementsAddUp() {
        val pdfs = File("../../../../../Files").listFiles().orEmpty().filter { it.extension == "pdf" }
        assumeTrue(pdfs.isNotEmpty())
        for (pdf in pdfs) {
            val glyphs = mutableListOf<Glyph>()
            PDDocument.load(pdf).use {
                object : PDFTextStripper() { // as statementLines, with the desktop PdfBox
                    override fun writeString(text: String, positions: List<TextPosition>) = positions.forEach { t ->
                        if (t.dir == 0f) glyphs += Glyph(currentPageNo, t.xDirAdj, t.yDirAdj, t.widthDirAdj, t.widthOfSpace, t.unicode)
                    }
                }.getText(it)
            }
            val s = parseNovoBanco(glyphLines(glyphs))!!
            System.getenv("PS_DUMP")?.let { File(it).writeText(glyphLines(glyphs).joinToString("\n") + "\n=====\n$s".replace("Row(", "\nRow(")) }
            assertTrue(s.rows.isNotEmpty())
            assertTrue(s.checked)
            assertTrue(s.from != null && s.to != null)
        }
    }
}
