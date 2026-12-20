package com.pocketsafe

import android.content.Context

/** Built-in categories: key (names in strings.xml as cat_<key>), parent key, icon, colour, income. */
private class Def(val key: String, val parent: String?, val icon: String, val color: Long, val income: Boolean = false)

private val DEFS = listOf(
    Def("groceries", null, "cart", 0xFF43A047),
    Def("restaurants", null, "restaurant", 0xFFFB8C00),
    Def("transport", null, "car", 0xFF1E88E5),
    Def("fuel", "transport", "fuel", 0xFF1E88E5),
    Def("public_transport", "transport", "bus", 0xFF1E88E5),
    Def("parking", "transport", "parking", 0xFF1E88E5),
    Def("home", null, "home", 0xFF8D6E63),
    Def("rent", "home", "key", 0xFF8D6E63),
    Def("utilities", "home", "bolt", 0xFF8D6E63),
    Def("insurance", "home", "shield", 0xFF8D6E63),
    Def("health", null, "health", 0xFFE53935),
    Def("shopping", null, "bag", 0xFF8E24AA),
    Def("online", "shopping", "package", 0xFF8E24AA),
    Def("clothes", "shopping", "shirt", 0xFF8E24AA),
    Def("electronics", "shopping", "devices", 0xFF8E24AA),
    Def("subscriptions", null, "repeat", 0xFF3949AB),
    Def("entertainment", null, "movie", 0xFFD81B60),
    Def("apps", "entertainment", "games", 0xFFD81B60),
    Def("pets", null, "pets", 0xFF6D4C41),
    Def("gifts", null, "gift", 0xFFF4511E),
    Def("education", null, "school", 0xFF00897B),
    Def("travel", null, "plane", 0xFF039BE5),
    Def("bank_fees", null, "bank", 0xFF757575),
    Def("other", null, "category", 0xFF607D8B),
    Def("salary", null, "work", 0xFF2E7D32, income = true),
    Def("transfers_in", null, "swap", 0xFF00838F, income = true),
    Def("refunds", null, "undo", 0xFF5E35B1, income = true),
    Def("other_income", null, "add", 0xFF546E7A, income = true),
)

/** Fills the built-in categories once (first start). */
suspend fun ensureDefaults(dao: Dao_) {
    if (dao.categoryList().isNotEmpty()) return
    val ids = mutableMapOf<String, Long>()
    DEFS.forEach { d -> ids[d.key] = dao.add(Category(key = d.key, parentId = d.parent?.let { ids[it] }, icon = d.icon, color = d.color, income = d.income)) }
}

fun Category.label(ctx: Context): String = key?.let { k ->
    ctx.resources.getIdentifier("cat_$k", "string", ctx.packageName).takeIf { it != 0 }?.let(ctx::getString)
} ?: name

/** Category for a new transaction: what you picked for this shop before, the keyword guess, else a sensible default. */
suspend fun suggestCategory(dao: Dao_, merchant: String, description: String, cents: Long): Long? {
    val cats = dao.categoryList()
    val byKey = cats.filter { it.key != null }.associate { it.key!! to it.id }
    val memory = dao.merchants().associate { it.name to it.categoryId }
    return guessCategory(merchant, description, memory, byKey)
        ?: if (cents > 0) byKey[if (Regex("(?i)tr[fa]|transf|mb ?way").containsMatchIn(description)) "transfers_in" else "other_income"] else null
}
