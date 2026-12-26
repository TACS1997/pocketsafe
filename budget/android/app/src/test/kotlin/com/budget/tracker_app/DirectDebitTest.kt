package com.budget.tracker_app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.time.LocalDate

/** Made-up emails: no real one was available. Add the owner's first real one here. */
class DirectDebitTest {
    private val today = LocalDate.of(2026, 12, 26)

    @Test fun amountAndDate() {
        assertEquals(DirectDebit("EDP Comercial", -4520, LocalDate.of(2026, 12, 30)),
            directDebit("EDP Comercial", "A sua fatura de 20/12/2026\nO valor de 45,20 € será cobrado por débito direto no dia 30/12/2026.", today))
        assertEquals(DirectDebit("Vodafone", -3500, LocalDate.of(2027, 1, 5)),
            directDebit("Vodafone", "Fatura disponível. Débito direto de 35,00€ a 5 de janeiro", today))
        assertEquals(DirectDebit("Gym", -2999, LocalDate.of(2027, 1, 2)),
            directDebit("Gym", "Your direct debit of €29.99 will be taken on 2 January 2027", today))
    }

    @Test fun bankNamesTheEntity() = assertEquals(DirectDebit("NOS Comunicacoes", -4099, LocalDate.of(2026, 12, 29)),
        directDebit("novobanco", "Aviso de débito direto\nEntidade: NOS Comunicacoes\nMontante: 40,99 EUR\nData: 2026-12-29", today))

    @Test fun amountOnlyInTheEmail() = assertEquals(DirectDebit("Água", 0, LocalDate.of(2026, 12, 31)),
        directDebit("Água", "Débito directo agendado para 31-12-2026", today))

    /** The first text is the start of the owner's real email. */
    @Test fun statementEmails() {
        assertEquals(12, statementEmail("Extrato\nCaro Cliente,\n\nEnviamos-lhe o extrato 12/2026 da sua conta do mês dezembro em formato digital."))
        assertEquals(12, statementEmail("Extrato digital\nCaro Cliente, Enviamos-lhe o extrato 12/20… da sua conta do mês dezembro"))
        assertEquals(3, statementEmail("O extrato da sua conta de março já está disponível"))
        assertEquals(0, statementEmail("Já tem o seu extrato bancário da conta 123"))
        assertNull(statementEmail("Via Verde: extrato mensal de dezembro"))
        assertNull(statementEmail("A sua conta foi criada"))
        assertNull(directDebit("novobanco", "Enviamos-lhe o extrato 12/2026 da sua conta do mês dezembro em formato digital.", today))
    }

    @Test fun otherEmails() {
        assertNull(directDebit("Loja", "A sua encomenda de 45,20 € foi enviada", today))
        assertNull(directDebit("EDP", "Adira ao débito direto e ganhe 10 €", today))
        assertNull(directDebit("EDP", "Já conhece o débito direto?", today))
    }
}
