package com.budget.tracker_app

import java.text.Normalizer

// PocketSafe purchase catching (not in Cashew): reads payment notifications on the phone, no templates needed.

/** A payment read from a notification. [cents] < 0 = money out; [named] = false when [merchant] is only the app's title. */
data class Catch(val cents: Long, val merchant: String, val named: Boolean = true)

const val WALLET = "com.google.android.apps.walletnfcrel"

/** Apps watched from the start; any other app can be turned on from PocketSafe's "Purchase catching" page. */
val KNOWN_APPS = setOf(
    WALLET,
    "pt.sibs.android.mbway",   // MB WAY
    "com.revolut.revolut",
    "de.traderepublic.app",
    "pt.cgd.caixadirecta",     // Caixadirecta
    "pt.novobanco.nbsmarter",  // novobanco
)
const val MBWAY = "pt.sibs.android.mbway"

fun norm(s: String): String = Normalizer.normalize(s, Normalizer.Form.NFD).replace(Regex("\\p{M}"), "")
    .lowercase().replace(Regex("\\s+"), " ").trim()

/** "1.234,56", "1,234.56", "12,40", "0.01" → cents; the last , or . followed by 1–2 digits is the decimal mark. */
fun parseAmount(text: String): Long? {
    val body = Regex("""\d[\d.,]*""").find(text)?.value?.trimEnd('.', ',') ?: return null
    val dec = Regex("""[.,](\d{1,2})$""").find(body)
    val whole = (if (dec != null) body.substring(0, dec.range.first) else body).replace(Regex("[.,]"), "")
    return (whole.ifEmpty { "0" }.toLongOrNull() ?: return null) * 100 + (dec?.groupValues?.get(1)?.padEnd(2, '0')?.toLong() ?: 0)
}

private val AMOUNT = Regex("""(?:€|EUR)\s?(\d[\d.,]*\d|\d)|(\d[\d.,]*\d|\d)\s?(?:€|EUR\b|euros?\b)""", RegexOption.IGNORE_CASE)
private val OUT = listOf("paid", "payment", "purchase", "spent", "card used", "compra", "pagamento", "pagou", "pago", "transacao", "debito",
    "levantamento", "enviou", "sent", "transferencia para", "conta do destino", "conta de destino", "movimento de")
private val IN = listOf("recebeu", "recebido", "received", "credito de", "reembolso", "refund")
private val NOT_PAYMENT = listOf("codigo", "code", "desconto", "discount", "ganhe", "win ", "oferta", "promo", "cashback", "saldo disponivel",
    "available balance", "limite", "bloque", "blocked", "pedido de", "request")
// "...já está disponível na conta do destino": a transfer you sent; the text names no one, so the app's title is used.
// "Movimento de 1,01 EUR no Cartão 4261 …": a card number, not a shop, so the app's title too.
private val NO_NAME = listOf("conta do destino", "conta de destino", "movimento de", "recebeu uma transferencia")
private val MERCHANT = Regex("""\b(?:at|em|no|na|a|para|to|from|de)\s+(.+?)(?:\s+(?:com|with|on|using|via|no dia|às|at \d)\b|[.,;!(]|\s+-\s+|$)""", RegexOption.IGNORE_CASE)
private val LEADING = Regex("""^((at|em|no|na|a|para|to|from|de|comerciante|merchant)\s+)+""", RegexOption.IGNORE_CASE)

/**
 * The amount and shop of a payment notification, or null when it isn't one (promos, login codes, card limits).
 * Google Wallet puts the shop in the title and "€12.40 with Visa ••1234" in the text, so any amount there counts.
 */
fun catchPayment(pkg: String, title: String, text: String): Catch? {
    val all = "$title. $text"
    val n = " " + norm(all) + " "
    if (NOT_PAYMENT.any { n.contains(it) }) return null
    val m = AMOUNT.find(all) ?: return null
    val cents = parseAmount(m.groupValues[1].ifEmpty { m.groupValues[2] })?.takeIf { it > 0 } ?: return null
    val incoming = IN.any { n.contains(it) }
    if (pkg != WALLET && !incoming && OUT.none { n.contains(it) }) return null
    val noName = NO_NAME.any { n.contains(it) }
    val found = if (pkg == WALLET || noName) null
    else MERCHANT.findAll(text.replace(m.value, " ")).map { it.groupValues[1].trim().replace(LEADING, "") }
        .firstOrNull { it.length >= 2 && it.any(Char::isLetter) && !Regex("""^\d""").containsMatchIn(it) }
    val merchant = found ?: title.trim()
    return Catch(if (incoming) cents else -cents, merchant.trim(' ', '.', '·', '-').take(60), named = pkg == WALLET || found != null)
}
