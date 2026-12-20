package com.pocketsafe.catcher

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

    @Test fun notPayments() {
        assertNull(catchPayment("x.shop", "Promo", "Ganhe 10€ de desconto na próxima compra"))
        assertNull(catchPayment("x.bank", "Login", "Código de verificação 123456"))
        assertNull(catchPayment("x.bank", "Saldo", "Saldo disponível: 120,00 €"))
        assertNull(catchPayment("x.bank", "News", "Your statement is ready"))
        assertNull(catchPayment("x.app", "Weather", "Hoje 20 € de gasolina? 18 graus")) // no payment word
    }
}
