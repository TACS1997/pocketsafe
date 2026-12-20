package com.pocketcofre.imports

import com.pocketcofre.Txn
import org.junit.Assert.assertEquals
import org.junit.Test

class DedupeTest {
    private val coffee = Row(100, "Compra Mbway Cartão **** 977* Mil Sabores Aveiro", -110)
    private val amazon = Row(101, "Www.Amazon Md6og2355 18,26 Eur Cartão ****977*", -1826)

    @Test fun sameStatementTwice() {
        val rows = listOf(coffee, coffee, amazon)
        val keys = importKeys(1, rows)
        assertEquals(3, keys.toSet().size) // the two coffees are different rows
        val saved = rows.mapIndexed { i, r -> Txn(accountId = 1, cents = r.cents, date = r.date, title = r.description, source = "import", importKey = keys[i]) }
        assertEquals(setOf(0, 1, 2), findDuplicates(keys, rows, saved))
    }

    @Test fun caughtFromNotificationIsNotAddedAgain() {
        val notif = Txn(accountId = 1, cents = -110, date = 101, title = "MIL SABORES", source = "notif")
        val rows = listOf(coffee, coffee)
        assertEquals(setOf(0), findDuplicates(importKeys(1, rows), rows, listOf(notif))) // second coffee is new
    }

    @Test fun handTypedWithShopWord() {
        val typed = Txn(accountId = 1, cents = -1826, date = 99, title = "amazon cable")
        assertEquals(setOf(0), findDuplicates(importKeys(1, listOf(amazon)), listOf(amazon), listOf(typed)))
        val tooOld = typed.copy(date = 90)
        assertEquals(emptySet<Int>(), findDuplicates(importKeys(1, listOf(amazon)), listOf(amazon), listOf(tooOld)))
        val otherShop = typed.copy(title = "Lidl")
        assertEquals(emptySet<Int>(), findDuplicates(importKeys(1, listOf(amazon)), listOf(amazon), listOf(otherShop)))
    }
}
