package com.pocketsafe.catcher

import com.pocketsafe.norm
import com.pocketsafe.parseAmount

/** A payment read from a notification. [cents] < 0 = money out. */
data class Catch(val cents: Long, val merchant: String)

const val WALLET = "com.google.android.apps.walletnfcrel"

/** Apps watched from the start; any other app can be added from Settings → Purchase catching (packages seen with € amounts). */
val KNOWN_APPS = setOf(
    WALLET,
    "pt.sibs.android.mbway",   // MB WAY
    "com.revolut.revolut",
    "de.traderepublic.app",
    "pt.cgd.caixadirecta",     // Caixadirecta
)

private val AMOUNT = Regex("""(?:€|EUR)\s?(-?\d[\d.,]*\d|\d)|(-?\d[\d.,]*\d|\d)\s?(?:€|EUR\b|euros?\b)""", RegexOption.IGNORE_CASE)
private val OUT = listOf("paid", "payment", "purchase", "spent", "card used", "compra", "pagamento", "pagou", "pago", "transacao", "debito", "levantamento", "enviou", "sent", "transferencia para")
private val IN = listOf("recebeu", "recebido", "received", "credito de", "reembolso", "refund")
private val NOT_PAYMENT = listOf("codigo", "code", "desconto", "discount", "ganhe", "win ", "oferta", "promo", "cashback", "saldo disponivel", "available balance", "limite", "bloque", "blocked", "pedido de", "request")
private val MERCHANT = Regex("""\b(?:at|em|no|na|a|para|to|from|de)\s+(.+?)(?:\s+(?:com|with|on|using|via|no dia|às|at \d)\b|[.,;!(]|\s+-\s+|$)""", RegexOption.IGNORE_CASE)

private val LEADING = Regex("""^((at|em|no|na|a|para|to|from|de)\s+)+""", RegexOption.IGNORE_CASE)

/**
 * The amount and shop of a payment notification, or null when it isn't one (promos, login codes, card limits).
 * Google Wallet puts the shop in the title and "€12.40 with Visa ••1234" in the text, so any amount there counts.
 */
fun catchPayment(pkg: String, title: String, text: String): Catch? {
    val all = "$title. $text"
    val n = " " + norm(all) + " "
    if (NOT_PAYMENT.any { n.contains(it) }) return null
    val m = AMOUNT.find(all) ?: return null
    val cents = parseAmount(m.groupValues[1].ifEmpty { m.groupValues[2] })?.let { kotlin.math.abs(it) }?.takeIf { it > 0 } ?: return null
    val incoming = IN.any { n.contains(it) }
    if (pkg != WALLET && !incoming && OUT.none { n.contains(it) }) return null
    val merchant = if (pkg == WALLET) title.trim()
    else MERCHANT.findAll(text.replace(m.value, " ")).map { it.groupValues[1].trim().replace(LEADING, "") }
        .firstOrNull { it.length >= 2 && it.any(Char::isLetter) && !Regex("""^\d""").containsMatchIn(it) } ?: title.trim()
    return Catch(if (incoming) cents else -cents, merchant.trim(' ', '.', '·', '-').take(60))
}
