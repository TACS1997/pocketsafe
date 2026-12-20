package com.pocketsafe

import java.text.Normalizer

/** Lower case, no accents, single spaces: the key for "this shop is always Groceries". */
fun norm(s: String): String = Normalizer.normalize(s, Normalizer.Form.NFD).replace(Regex("\\p{M}"), "")
    .lowercase().replace(Regex("\\s+"), " ").trim()

// Bank wording around the shop name (Portuguese statements and notifications).
private val NOISE = listOf(
    """compra\s+(mb\s*way|mbway|mb|internet|contactless)?\s*""",
    """transa[cç][aã]o\s+visa\s+ordem\s+cliente\s*""",
    """trf\s+imediata\s+c/cart[aã]o\s+\(mb\s*way\)-app\s+terceiros\s+p/\s*""",
    """trf\s+imediata\s+sepa\+?\s+(de|para)\s+""",
    """trf\.?\s+(mb\s*way\s+)?(de|para)\s+""",
    """transfer[eê]ncia\s+(mb\s*way\s+)?(de|para)\s+""",
    """cobran[cç]a\s+sdd\s+""",
    """pagamento\s+(de\s+servi[cç]os\s+)?""",
    """cart[aã]o\s*\*+\s*\d+\*?""",
    """\d+[.,]\d{2}\s*eur\b""",
    """\bwww\.""",
    """\.(com|pt|nl|es|de|ie)\b""",
).map { Regex(it, RegexOption.IGNORE_CASE) }

/**
 * "Compra Mbway Cartão **** 977* Mil Sabores Aveiro" → "Mil Sabores Aveiro"; "Www.Amazon Md6og2355 18,26 Eur Cartão ****977*" → "Amazon".
 * Words that look like codes (order, phone and card numbers) are dropped.
 */
fun merchantOf(description: String): String {
    var s = description
    NOISE.forEach { s = it.replace(s, " ") }
    // Codes have several digits ("Md6og2355"); a shop name can have one ("Companhiade4patas").
    val words = s.split(Regex("\\s+")).filter { w -> w.count(Char::isLetter) >= 1 && (w.none(Char::isDigit) || (w.count(Char::isDigit) == 1 && w.count(Char::isLetter) >= 5)) }
    return words.joinToString(" ").trim(' ', '-', '*', '.', ',').ifBlank { description.trim() }
}

/** Default-category keys (see Defaults.kt) by words in the description. First match wins. */
private val KEYWORDS: List<Pair<String, List<String>>> = listOf(
    "bank_fees" to listOf("comissao", "imp selo", "imposto do selo", "imposto selo", "manutencao conta", "anuidade"),
    "fuel" to listOf("combust", "galp", "repsol", "prio ", "cepsa", "bp ", "petrol"),
    "groceries" to listOf("continente", "pingo doce", "lidl", "aldi", "mercadona", "intermarche", "minipreco", "auchan", "spar", "supermercado"),
    "subscriptions" to listOf("netflix", "spotify", "youtubepremium", "youtube premium", "disney", "hbo", "anthropic", "claude", "icloud", "google one"),
    "online" to listOf("amazon", "temu", "aliexpress", "shein", "ebay", "worten", "pcdiga"),
    "restaurants" to listOf("restaurante", "cafe", "pastelaria", "snack", "mcdonald", "burger", "pizza", "sabores", "uber eats", "glovo", "bolt food"),
    "transport" to listOf("uber", "bolt", "via verde", "metro", "carris", "cp ", "comboios", "estacionamento", "parking"),
    "insurance" to listOf("insurance", "seguro", "zurich", "fidelidade", "allianz", "tranquilidade"),
    "health" to listOf("farmacia", "pharma", "clinica", "hospital", "dentista"),
    "pets" to listOf("4patas", "pet", "zooplus", "kiwoko", "veterin"),
    "apps" to listOf("google play", "app store", "steam"),
)

fun keywordKey(description: String): String? {
    val d = " " + norm(description) + " "
    return KEYWORDS.firstOrNull { (_, words) -> words.any { d.contains(it) } }?.first
}

/** The shop's remembered category first (what you picked last time), else the keyword guess. */
fun guessCategory(merchant: String, description: String, memory: Map<String, Long>, byKey: Map<String, Long>): Long? =
    memory[norm(merchant)] ?: keywordKey(description)?.let { byKey[it] }
