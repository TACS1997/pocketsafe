package com.budget.tracker_app

import org.junit.Assert.assertEquals
import org.junit.Test

class MerchantTest {
    @Test fun cleansBankWording() {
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

    @Test fun amounts() {
        assertEquals(-1240L, statementAmount("12,40-"))
        assertEquals(123456L, statementAmount("1.234,56"))
        assertEquals(-500L, statementAmount("-5,00"))
    }
}
