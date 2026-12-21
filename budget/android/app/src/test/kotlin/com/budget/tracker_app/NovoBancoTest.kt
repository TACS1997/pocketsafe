package com.budget.tracker_app

import org.apache.pdfbox.pdmodel.PDDocument
import org.apache.pdfbox.text.PDFTextStripper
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

    @Test fun wrongTotalIsNotChecked() {
        val bad = fixture.map { if (it.startsWith("TOTAL 61,60")) "TOTAL 62,60 20,00" else it }
        assertTrue(!parseNovoBanco(bad)!!.checked)
    }

    @Test fun otherTextIsNotNovoBanco() = assertNull(parseNovoBanco(listOf("Some other bank", "TOTAL 1,00 2,00")))

    /** The owner's real statement (samples/ is only on the owner's PC, never in git). */
    @Test fun realSampleAddsUp() {
        val pdf = File("../../../samples").listFiles()?.firstOrNull { it.name.endsWith(".pdf") }
        assumeTrue(pdf != null)
        val text = PDDocument.load(pdf).use { PDFTextStripper().apply { sortByPosition = true }.getText(it) }
        val s = parseNovoBanco(text.lines())!!
        assertTrue(s.checked)
        assertEquals(-69698L + 49696L, s.rows.sumOf { it.cents })
    }
}
