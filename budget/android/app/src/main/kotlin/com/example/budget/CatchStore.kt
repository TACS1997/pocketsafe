package com.budget.tracker_app

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/**
 * Caught payments waiting on the phone (filesDir/caught.json) until the Flutter side adds them to the database.
 * state: new (waiting for Add/Ignore) · add (old Add button, before 0.18.7: added without the page) · ignored ·
 * done (in the database) · unknown (from a watched app, has an amount, not read as a payment; kept to improve the reader).
 */
object CatchStore {
    private fun file(ctx: Context) = File(ctx.filesDir, "caught.json")

    @Synchronized fun all(ctx: Context): MutableList<JSONObject> = runCatching {
        val a = JSONArray(file(ctx).readText()); MutableList(a.length()) { a.getJSONObject(it) }
    }.getOrDefault(mutableListOf())

    @Synchronized private fun save(ctx: Context, list: List<JSONObject>) {
        // Keep the newest 200; finished ones go first.
        val keep = list.sortedByDescending { it.optLong("time") }.take(200)
        file(ctx).writeText(JSONArray(keep).toString())
    }

    @Synchronized fun add(ctx: Context, pkg: String, text: String, c: Catch?, time: Long): Long? {
        val list = all(ctx)
        // The same payment often comes twice: from one app, or from MB WAY and the bank at once. Ask once, joining
        // both texts: MB WAY names the shop, the bank names the card and time. The bank's app is kept (it is the account).
        val dup = if (c == null) null else list.firstOrNull { it.optString("kind") != "debit" && it.optLong("cents") == c.cents && kotlin.math.abs(time - it.optLong("time")) < 180_000 }
        if (dup != null) {
            if (dup.optString("pkg") == pkg || dup.optString("state") != "new") return null
            dup.put("text", dup.optString("text") + "\n" + text)
            if (!dup.optBoolean("named", true) && c!!.named) dup.put("merchant", c.merchant).put("named", true)
            if (dup.optString("pkg") == MBWAY) dup.put("pkg", pkg)
            save(ctx, list)
            return dup.optLong("id")
        }
        val id = (list.maxOfOrNull { it.optLong("id") } ?: 0) + 1
        list += JSONObject().put("id", id).put("pkg", pkg).put("text", text).put("cents", c?.cents ?: 0)
            .put("merchant", c?.merchant ?: "").put("named", c?.named ?: false).put("time", time).put("state", if (c == null) "unknown" else "new")
        save(ctx, list)
        return id
    }

    /** A direct debit announced by email. Mail apps post the same email again and again: once per email. */
    @Synchronized fun addDebit(ctx: Context, pkg: String, text: String, d: DirectDebit, time: Long): Long? {
        val list = all(ctx)
        if (list.any { it.optString("kind") == "debit" && it.optString("merchant") == d.entity && it.optLong("cents") == d.cents &&
                it.optString("due") == (d.due?.toString() ?: "") && kotlin.math.abs(time - it.optLong("time")) < 20 * 86_400_000L }) return null
        val id = (list.maxOfOrNull { it.optLong("id") } ?: 0) + 1
        list += JSONObject().put("id", id).put("kind", "debit").put("pkg", pkg).put("text", text).put("cents", d.cents)
            .put("merchant", d.entity).put("named", true).put("due", d.due?.toString() ?: "").put("time", time).put("state", "new")
        save(ctx, list)
        return id
    }

    @Synchronized fun setState(ctx: Context, id: Long, state: String) {
        val list = all(ctx); list.firstOrNull { it.optLong("id") == id }?.put("state", state); save(ctx, list)
    }

    fun get(ctx: Context, id: Long) = all(ctx).firstOrNull { it.optLong("id") == id }

    // Which apps are read: KNOWN_APPS unless muted, plus any the owner turned on. "seen" = apps that showed € amounts.
    private fun prefs(ctx: Context) = ctx.getSharedPreferences("catching", Context.MODE_PRIVATE)
    fun set(ctx: Context, key: String) = prefs(ctx).getStringSet(key, emptySet())!!.toSet()
    fun toggle(ctx: Context, key: String, pkg: String, on: Boolean) =
        prefs(ctx).edit().putStringSet(key, set(ctx, key).let { if (on) it + pkg else it - pkg }).apply()
    fun mark(ctx: Context, key: String) = prefs(ctx).edit().putLong(key, System.currentTimeMillis()).apply()
    fun markOf(ctx: Context, key: String) = prefs(ctx).getLong(key, 0)
    fun watched(ctx: Context, pkg: String) = ((pkg in KNOWN_APPS || pkg in MAIL_APPS) && pkg !in set(ctx, "muted")) || pkg in set(ctx, "watched")
}
