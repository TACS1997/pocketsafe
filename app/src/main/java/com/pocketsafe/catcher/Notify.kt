package com.pocketsafe.catcher

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import androidx.core.app.NotificationCompat
import com.pocketsafe.AppDb
import com.pocketsafe.MainActivity
import com.pocketsafe.Merchant
import com.pocketsafe.Prefs
import com.pocketsafe.R
import com.pocketsafe.Txn
import com.pocketsafe.formatMoney
import com.pocketsafe.norm
import com.pocketsafe.suggestCategory
import java.time.Instant
import java.time.ZoneId

object Notify {
    private const val CHANNEL = "caught"

    fun ask(ctx: Context, id: Long, c: Catch) {
        val nm = ctx.getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(NotificationChannel(CHANNEL, ctx.getString(R.string.catch_channel), NotificationManager.IMPORTANCE_DEFAULT))
        fun action(a: String) = PendingIntent.getBroadcast(ctx, (id * 3 + a.length).toInt(),
            Intent(ctx, Actions::class.java).setAction(a).putExtra("id", id), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val edit = PendingIntent.getActivity(ctx, id.toInt(), Intent(ctx, MainActivity::class.java).putExtra("caught", id)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val money = formatMoney(kotlin.math.abs(c.cents), "EUR")
        val n = NotificationCompat.Builder(ctx, CHANNEL)
            .setSmallIcon(R.drawable.ic_launcher_fg)
            .setContentTitle(ctx.getString(if (c.cents < 0) R.string.catch_spent else R.string.catch_received, money, c.merchant))
            .setContentText(ctx.getString(R.string.catch_question))
            .setContentIntent(edit).setAutoCancel(true)
            .addAction(0, ctx.getString(R.string.add), action(Actions.ADD))
            .addAction(0, ctx.getString(R.string.edit), edit)
            .addAction(0, ctx.getString(R.string.ignore), action(Actions.IGNORE))
            .build()
        runCatching { nm.notify(id.toInt(), n) } // no notification permission: it still waits in the app's Caught card
    }

    fun cancel(ctx: Context, id: Long) = ctx.getSystemService(NotificationManager::class.java).cancel(id.toInt())

    /** Adds a caught payment as a transaction (account from Settings, category guessed). Returns the new id. */
    suspend fun add(ctx: Context, caughtId: Long): Long? {
        val dao = AppDb.dao(ctx)
        val c = dao.caughtOne(caughtId)?.takeIf { it.state == "new" } ?: return null
        val accounts = dao.accountList()
        val account = accounts.firstOrNull { it.id == Prefs.catchAccount(ctx) } ?: accounts.firstOrNull() ?: return null
        val day = Instant.ofEpochMilli(c.time).atZone(ZoneId.systemDefault()).toLocalDate().toEpochDay()
        val cat = suggestCategory(dao, c.merchant, c.merchant, c.cents)
        val id = dao.add(Txn(accountId = account.id, cents = c.cents, currency = account.currency, date = day, title = c.merchant, categoryId = cat, source = "notif"))
        if (cat != null) dao.remember(Merchant(norm(c.merchant), cat))
        dao.setCaught(caughtId, "added")
        return id
    }
}
