package com.budget.tracker_app

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/**
 * Caught payments waiting on the phone (filesDir/caught.json) until the Flutter side adds them to the database.
 * state: new (waiting for Add/Edit/Ignore) · add (Add tapped: the app adds it next time it runs) · edit · ignored ·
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
        // The same payment often comes twice: from one app, or from MB WAY and the bank at once. Ask once;
        // the bank's version wins over MB WAY's (it names the account), replacing the question already shown.
        val dup = if (c == null) null else list.firstOrNull { it.optLong("cents") == c.cents && kotlin.math.abs(time - it.optLong("time")) < 180_000 }
        if (dup != null) {
            if (dup.optString("pkg") == MBWAY && pkg != MBWAY && dup.optString("state") == "new") {
                dup.put("pkg", pkg).put("text", text).put("merchant", c!!.merchant)
                save(ctx, list)
                return dup.optLong("id")
            }
            return null
        }
        val id = (list.maxOfOrNull { it.optLong("id") } ?: 0) + 1
        list += JSONObject().put("id", id).put("pkg", pkg).put("text", text).put("cents", c?.cents ?: 0)
            .put("merchant", c?.merchant ?: "").put("time", time).put("state", if (c == null) "unknown" else "new")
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
    fun watched(ctx: Context, pkg: String) = (pkg in KNOWN_APPS && pkg !in set(ctx, "muted")) || pkg in set(ctx, "watched")
}
