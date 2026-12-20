package com.pocketcofre.imports

import com.pocketcofre.Txn
import com.pocketcofre.merchantOf
import com.pocketcofre.norm
import kotlin.math.abs

/** One key per statement row; identical rows (two €1.10 coffees the same day) get #0, #1… so both are kept. */
fun importKeys(accountId: Long, rows: List<Row>): List<String> {
    val seen = mutableMapOf<String, Int>()
    return rows.map { r ->
        val base = "$accountId|${r.date}|${r.cents}|${norm(r.description)}"
        val n = seen.merge(base, 1, Int::plus)!! - 1
        "$base#$n"
    }
}

private fun words(s: String) = norm(merchantOf(s)).split(' ').filter { it.length >= 4 }.toSet()

/**
 * Indices of [rows] already in [existing] (same account): the same statement imported before (same key), or a
 * transaction you added by hand / from a notification with the same amount within 3 days and either from a
 * notification or sharing a shop word. Each existing transaction is matched to one row at most.
 */
fun findDuplicates(keys: List<String>, rows: List<Row>, existing: List<Txn>): Set<Int> {
    val byKey = existing.mapNotNull { it.importKey }.toSet()
    val free = existing.filter { it.importKey == null }.toMutableList()
    val dupes = mutableSetOf<Int>()
    rows.forEachIndexed { i, r ->
        if (keys[i] in byKey) { dupes += i; return@forEachIndexed }
        val w = words(r.description)
        val match = free.filter { it.cents == r.cents && abs(it.date - r.date) <= 3 && (it.source == "notif" || words(it.title).any { x -> x in w }) }
            .minByOrNull { abs(it.date - r.date) }
        if (match != null) { dupes += i; free -= match }
    }
    return dupes
}
