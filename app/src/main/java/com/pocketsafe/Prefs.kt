package com.pocketsafe

import android.content.Context

/** Small settings kept outside the database. */
object Prefs {
    private fun p(ctx: Context) = ctx.getSharedPreferences("settings", Context.MODE_PRIVATE)

    /** Extra apps whose notifications are read (Settings → Purchase catching), besides catcher.KNOWN_APPS. */
    fun watched(ctx: Context): Set<String> = p(ctx).getStringSet("watched", emptySet())!!
    fun setWatched(ctx: Context, pkg: String, on: Boolean) = p(ctx).edit().putStringSet("watched", watched(ctx).let { if (on) it + pkg else it - pkg }).apply()
    /** Apps that showed a € amount in a notification but aren't watched: offered in Settings. */
    fun seen(ctx: Context): Set<String> = p(ctx).getStringSet("seen", emptySet())!!
    fun addSeen(ctx: Context, pkg: String) { if (pkg !in seen(ctx)) p(ctx).edit().putStringSet("seen", seen(ctx) + pkg).apply() }
    /** Apps the owner turned off even though they're in KNOWN_APPS. */
    fun muted(ctx: Context): Set<String> = p(ctx).getStringSet("muted", emptySet())!!
    fun setMuted(ctx: Context, pkg: String, on: Boolean) = p(ctx).edit().putStringSet("muted", muted(ctx).let { if (on) it + pkg else it - pkg }).apply()

    /** Where caught purchases go; 0 = the first account. */
    fun catchAccount(ctx: Context) = p(ctx).getLong("catchAccount", 0)
    fun setCatchAccount(ctx: Context, id: Long) = p(ctx).edit().putLong("catchAccount", id).apply()
}
