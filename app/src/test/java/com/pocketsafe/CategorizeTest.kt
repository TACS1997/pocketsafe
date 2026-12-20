package com.pocketsafe

import org.junit.Assert.assertEquals
import org.junit.Test

class CategorizeTest {
    @Test fun merchantNames() {
        assertEquals("Mil Sabores Aveiro", merchantOf("Compra Mbway Cartão **** 977* Mil Sabores Aveiro"))
        assertEquals("Amazon", merchantOf("Www.Amazon Md6og2355 18,26 Eur Cartão ****977*"))
        assertEquals("Google Youtubepremium", merchantOf("Google Youtubepremium 10,99 Eur Cartão ****977*"))
        assertEquals("Ana Costa Pereira", merchantOf("Trf Imediata Sepa+ De Ana Costa Pereira"))
        assertEquals("Barreirinho Combustiviseu", merchantOf("Compra Mb Cartão **** 977* Barreirinho Combustiviseu"))
        assertEquals("Zurich Insurance Pl Adc", merchantOf("Cobrança Sdd Zurich Insurance Pl Adc 20146816491"))
        assertEquals("Trade Republic", merchantOf("Transação Visa Ordem Cliente Cartão ****977* Trade Republic"))
        assertEquals("Companhiade4patas Lj Qta A", merchantOf("Compra Mb Cartão **** 977* Companhiade4patas Lj 17 - Qta A"))
        assertEquals("Rui Sousa", merchantOf("Trf Imediata C/Cartao (Mbway)-App Terceiros P/ Rui Sousa"))
    }

    @Test fun keywords() {
        assertEquals("bank_fees", keywordKey("Comissão Proc. Transação Internacional Cartão ****977*"))
        assertEquals("bank_fees", keywordKey("Imp Selo S/ Comissão Processamento Transação Internacional*"))
        assertEquals("fuel", keywordKey("Compra Mb Cartão **** 977* Barreirinho Combustiviseu"))
        assertEquals("online", keywordKey("Www.Amazon 412Ke6vi5 28,76 Eur Cartão ****977*"))
        assertEquals("subscriptions", keywordKey("Anthropic Claude Sub 22,14 Eur Cartão ****977*"))
        assertEquals("insurance", keywordKey("Cobrança Sdd Zurich Insurance Pl Adc 20146816491"))
        assertEquals(null, keywordKey("Something Unknown"))
    }

    @Test fun memoryBeatsKeywords() {
        val byKey = mapOf("online" to 5L)
        assertEquals(5L, guessCategory("Amazon", "Www.Amazon x", emptyMap(), byKey))
        assertEquals(9L, guessCategory("Amazon", "Www.Amazon x", mapOf("amazon" to 9L), byKey))
    }
}
