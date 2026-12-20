package com.pocketcofre.imports

import org.junit.Assert.assertEquals
import org.junit.Test
import java.io.ByteArrayOutputStream
import java.time.LocalDate
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

class TableTest {
    private fun day(y: Int, m: Int, d: Int) = LocalDate.of(y, m, d).toEpochDay()

    @Test fun revolut() {
        val csv = """
            Type,Product,Started Date,Completed Date,Description,Amount,Fee,Currency,State,Balance
            CARD_PAYMENT,Current,2026-11-05 10:22:11,2026-11-06 09:00:00,Starbucks,-3.50,0.00,EUR,COMPLETED,96.50
            CARD_PAYMENT,Current,2026-11-06 12:00:00,,Pending shop,-9.00,0.00,EUR,PENDING,
            EXCHANGE,Current,2026-11-07 08:00:00,2026-11-07 08:00:00,Exchanged to USD,-10.00,0.20,EUR,COMPLETED,86.30
            TOPUP,Current,2026-11-08 08:00:00,2026-11-08 08:00:00,"Top-Up by *1234",50.00,0.00,EUR,COMPLETED,136.30
        """.trimIndent()
        val s = readRevolut(readCsv(csv))!!
        assertEquals(3, s.rows.size)
        assertEquals(Row(day(2026, 11, 5), "Starbucks", -350, "EUR"), s.rows[0])
        assertEquals(-1020L, s.rows[1].cents)
        assertEquals("Top-Up by *1234", s.rows[2].description)
    }

    @Test fun portugueseCsvWithDebitCredit() {
        val csv = """
            Consulta de movimentos;;;;
            Conta;0001 2345;;;
            Data Mov.;Data Valor;Descrição;Débito;Crédito;Saldo
            05-11-2026;04-11-2026;COMPRA CONTINENTE LISBOA;12,40;;1.000,00
            06-11-2026;06-11-2026;"TRF DE JOANA; RENDA";;350,00;1.350,00
        """.trimIndent()
        val t = readCsv(csv)
        val m = guessMapping(t)!!
        assertEquals(2, m.headerRow); assertEquals(1, m.dateCol); assertEquals(2, m.descCol)
        val rows = applyMapping(t, m)
        assertEquals(listOf(Row(day(2026, 11, 4), "COMPRA CONTINENTE LISBOA", -1240), Row(day(2026, 11, 6), "TRF DE JOANA; RENDA", 35000)), rows)
        assertEquals(m, Mapping.of(m.json()))
    }

    @Test fun signedAmountColumnNotTheValueDate() {
        val t = readCsv("Data Valor;Descritivo;Valor;Saldo\n2026-11-04;LIDL;-8,15;10,00\n")
        val m = guessMapping(t)!!
        assertEquals(2, m.amountCol)
        assertEquals(-815L, applyMapping(t, m).single().cents)
    }

    @Test fun usDatesAreSpotted() {
        val t = readCsv("Date,Description,Amount\n11/25/2026,Shop,-1.00\n")
        val m = guessMapping(t)!!
        assertEquals(false, m.dayFirst)
        assertEquals(day(2026, 11, 25), applyMapping(t, m).single().date)
    }

    @Test fun xlsx() {
        val bytes = ByteArrayOutputStream().also { out ->
            ZipOutputStream(out).use { z ->
                fun put(name: String, xml: String) { z.putNextEntry(ZipEntry(name)); z.write(xml.toByteArray()); z.closeEntry() }
                put("xl/sharedStrings.xml", """<sst><si><t>Data</t></si><si><t>Descrição</t></si><si><t>Montante</t></si><si><t>Pingo Doce</t></si></sst>""")
                put("xl/worksheets/sheet1.xml", """<worksheet><sheetData>
                    <row r="1"><c r="A1" t="s"><v>0</v></c><c r="B1" t="s"><v>1</v></c><c r="C1" t="s"><v>2</v></c></row>
                    <row r="2"><c r="A2"><v>46331</v></c><c r="B2" t="s"><v>3</v></c><c r="C2"><v>-23.5</v></c></row>
                    </sheetData></worksheet>""")
            }
        }.toByteArray()
        val t = readXlsx(bytes)
        assertEquals(listOf("Data", "Descrição", "Montante"), t[0])
        val rows = applyMapping(t, guessMapping(t)!!)
        assertEquals(Row(46331L - 25569, "Pingo Doce", -2350), rows.single())
    }
}
