package com.budget.tracker_app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class CatcherTest {
    @Test fun wallet() {
        assertEquals(Catch(-1240, "Continente"), catchPayment(WALLET, "Continente", "€12,40 com Visa •••• 1234"))
        assertEquals(Catch(-350, "Starbucks"), catchPayment(WALLET, "Starbucks", "€3.50 with Mastercard ••5678"))
    }

    @Test fun banksAndApps() {
        assertEquals(Catch(-1240, "CONTINENTE"), catchPayment("x.bank", "Novo Banco", "Compra de 12,40 EUR em CONTINENTE com o cartão ****977"))
        assertEquals(Catch(-1240, "Tesco"), catchPayment("x.bank", "Card used", "€12.40 at Tesco"))
        assertEquals(Catch(-350, "Starbucks"), catchPayment("com.revolut.revolut", "Revolut", "Paid €3.50 at Starbucks"))
        assertEquals(Catch(-500, "Loja X"), catchPayment("pt.sibs.android.mbway", "MB WAY", "Pagamento de 5,00 € a Loja X"))
        assertEquals(Catch(1000, "Ana Costa"), catchPayment("pt.sibs.android.mbway", "MB WAY", "Recebeu 10,00 € de Ana Costa"))
        assertEquals(Catch(-123456, "Worten"), catchPayment("x.bank", "Compra", "Compra de 1.234,56 € em Worten."))
    }

    /** Reported by the owner as "not understood" in 0.1. */
    @Test fun transferAvailableInDestination() {
        assertEquals(Catch(-1, "Novo Banco", false), catchPayment("x.bank", "Novo Banco", "O valor de 0.01€ ja esta disponivel na conta do destino."))
        assertEquals(Catch(-2500, "MB WAY", false), catchPayment("x", "MB WAY", "O valor de 25,00€ já está disponível na conta de destino"))
    }

    /** Owner's notifications, 2026-12-22. */
    @Test fun novoBancoCardMovementAndTransferIn() {
        assertEquals(Catch(-101, "novobanco", false), catchPayment("pt.novobanco.nbsmarter", "novobanco", "Movimento de 1,01 EUR no Cartão 1111 22** **** 3344 em 2026-12-22 08:46."))
        assertEquals(Catch(2852, "MB WAY", false), catchPayment(MBWAY, "MB WAY", "Recebeu uma transferência de 28.52€"))
    }

    /** Owner's notifications, 2026-12-24 (MB WAY NFC and the bank's card line for the same 6,29). */
    @Test fun mbwayNfcPurchase() {
        assertEquals(Catch(-629, "LOJA EXEMPLO LISBOA"), catchPayment(MBWAY, "Compra NFC", "Compra com NFC no comerciante LOJA EXEMPLO LISBOA, no valor de 6.29€, efetuada."))
        assertEquals(Catch(-629, "novobanco", false), catchPayment("pt.novobanco.nbsmarter", "novobanco", "Movimento de 6,29 EUR no Cartão 1111 22** **** 3344 em 2026-12-24 10:55."))
    }

    @Test fun notPayments() {
        assertNull(catchPayment("x.shop", "Promo", "Ganhe 10€ de desconto na próxima compra"))
        assertNull(catchPayment("x.bank", "Login", "Código de verificação 123456"))
        assertNull(catchPayment("x.bank", "Saldo", "Saldo disponível: 120,00 €"))
        assertNull(catchPayment("x.bank", "News", "Your statement is ready"))
        assertNull(catchPayment("x.app", "Weather", "Hoje 20 € de gasolina? 18 graus"))
    }

    @Test fun amounts() {
        assertEquals(123456L, parseAmount("1.234,56")); assertEquals(123456L, parseAmount("1,234.56"))
        assertEquals(1L, parseAmount("0.01")); assertEquals(150L, parseAmount("1,5")); assertEquals(1000L, parseAmount("10"))
    }
}
