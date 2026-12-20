package com.pocketcofre

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Locale

class MoneyTest {
    @Test fun parsesEuropeanAndEnglish() {
        assertEquals(123456L, parseAmount("1.234,56"))
        assertEquals(123456L, parseAmount("1,234.56"))
        assertEquals(-1240L, parseAmount("-12,40 €"))
        assertEquals(1240L, parseAmount("€12.40"))
        assertEquals(2451L, parseAmount("24,51"))
        assertEquals(1L, parseAmount("0,01"))
        assertEquals(1000L, parseAmount("10"))
        assertEquals(150L, parseAmount("1,5"))
        assertEquals(123400L, parseAmount("1.234"))
        assertEquals(-500L, parseAmount("5,00-"))
        assertNull(parseAmount("abc"))
        assertNull(parseAmount(""))
    }

    @Test fun formats() {
        val pt = formatMoney(-1240, "EUR", Locale.forLanguageTag("pt-PT"))
        assertTrue(pt, pt.contains("12,40") && pt.startsWith("-"))
        assertTrue(formatMoney(123456, "EUR", Locale.UK).contains("1,234.56"))
    }
}
