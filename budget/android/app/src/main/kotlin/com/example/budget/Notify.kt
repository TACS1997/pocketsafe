package com.budget.tracker_app

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import androidx.core.app.NotificationCompat
import java.text.NumberFormat
import java.util.Currency
import java.util.Locale

/** The "€12.40 at Continente · Add it to PocketSafe?" notification: Add (and a tap) opens the filled-in Add page; Ignore. */
object Notify {
    private const val CHANNEL = "caught"
    const val ADD = "add"; const val IGNORE = "ignore"; const val STATEMENT = "com.pocketsafe.STATEMENT" // ADD: only notifications shown before 0.18.7

    private fun pt() = Locale.getDefault().language == "pt"

    fun money(cents: Long): String = NumberFormat.getCurrencyInstance(Locale.getDefault()).apply {
        currency = Currency.getInstance("EUR") }.format(kotlin.math.abs(cents) / 100.0)

    fun ask(ctx: Context, id: Long, c: Catch) = show(ctx, id,
        if (c.cents < 0) (if (pt()) "${money(c.cents)} em ${c.merchant}" else "${money(c.cents)} at ${c.merchant}")
        else (if (pt()) "+${money(c.cents)} de ${c.merchant}" else "+${money(c.cents)} from ${c.merchant}"),
        if (pt()) "Adicionar ao PocketSafe?" else "Add it to PocketSafe?")

    /** "Direct debit: €45.20 · EDP" / "On 30/12. Add it as scheduled?" */
    fun askDebit(ctx: Context, id: Long, d: DirectDebit) {
        val amount = if (d.cents == 0L) "" else money(d.cents) + " · "
        val day = d.due?.format(java.time.format.DateTimeFormatter.ofPattern("dd/MM"))
        show(ctx, id, (if (pt()) "Débito direto: " else "Direct debit: ") + amount + d.entity,
            (if (day == null) "" else if (pt()) "No dia $day. " else "On $day. ") +
                (if (d.cents == 0L) (if (pt()) "Veja o valor no email. " else "See the email for the amount. ") else "") +
                if (pt()) "Adicionar como agendado?" else "Add it as scheduled?")
    }

    /** "Your December statement arrived": Add chooses the file; the PDF can also be opened from the email with PocketSafe. */
    fun askStatement(ctx: Context, month: Int, mailApp: String) {
        val nm = channel(ctx)
        val name = if (month == 0) "" else java.time.Month.of(month).getDisplayName(java.time.format.TextStyle.FULL, Locale.getDefault())
        val title = if (pt()) (if (name.isEmpty()) "Chegou o extrato do banco" else "Chegou o extrato de $name")
            else (if (name.isEmpty()) "Your bank statement arrived" else "Your $name statement arrived")
        val text = if (pt()) "No email, abra ou partilhe o PDF com o PocketSafe. Se já o descarregou, toque em Adicionar."
            else "In the email, open or share the PDF with PocketSafe. If you already downloaded it, tap Add."
        val flags = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        val add = PendingIntent.getActivity(ctx, STATEMENT_ID, Intent(ctx, MainActivity::class.java).setAction(STATEMENT)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP), flags)
        val mail = ctx.packageManager.getLaunchIntentForPackage(mailApp)?.let { PendingIntent.getActivity(ctx, STATEMENT_ID + 1, it, flags) }
        val n = NotificationCompat.Builder(ctx, CHANNEL).setSmallIcon(R.drawable.notification_icon_android2)
            .setContentTitle(title).setContentText(text).setStyle(NotificationCompat.BigTextStyle().bigText(text))
            .setContentIntent(mail ?: add).setAutoCancel(true)
            .addAction(0, if (pt()) "Adicionar" else "Add", add)
        if (mail != null) n.addAction(0, if (pt()) "Abrir o email" else "Open the email", mail)
        runCatching { nm.notify(STATEMENT_ID, n.build()) }
    }

    private fun channel(ctx: Context) = ctx.getSystemService(NotificationManager::class.java).apply {
        createNotificationChannel(NotificationChannel(CHANNEL, if (pt()) "Compras apanhadas" else "Caught purchases", NotificationManager.IMPORTANCE_DEFAULT)) }

    private fun show(ctx: Context, id: Long, title: String, text: String) {
        val nm = channel(ctx)
        fun action(a: String) = PendingIntent.getBroadcast(ctx, (id * 3 + a.length).toInt(),
            Intent(ctx, CatchActions::class.java).setAction(a).putExtra("id", id), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val open = PendingIntent.getActivity(ctx, id.toInt(), Intent(ctx, MainActivity::class.java).putExtra("caughtEdit", id)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val n = NotificationCompat.Builder(ctx, CHANNEL)
            .setSmallIcon(R.drawable.notification_icon_android2)
            .setContentTitle(title)
            .setContentText(text)
            .setContentIntent(open).setAutoCancel(true)
            .addAction(0, if (pt()) "Adicionar" else "Add", open)
            .addAction(0, if (pt()) "Ignorar" else "Ignore", action(IGNORE))
            .build()
        runCatching { nm.notify(NOTIFY_BASE + id.toInt(), n) } // no permission: it still waits in the app
    }

    fun cancel(ctx: Context, id: Long) = ctx.getSystemService(NotificationManager::class.java).cancel(NOTIFY_BASE + id.toInt())
    fun cancelStatement(ctx: Context) = ctx.getSystemService(NotificationManager::class.java).cancel(STATEMENT_ID)
    private const val STATEMENT_ID = 69_990
    private const val NOTIFY_BASE = 70_000 // away from Cashew's own reminder ids
}

class CatchActions : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent) {
        val id = intent.getLongExtra("id", -1).takeIf { it >= 0 } ?: return
        CatchStore.setState(ctx, id, if (intent.action == Notify.ADD) "add" else "ignored")
        Notify.cancel(ctx, id)
        Bridge.changed()
    }
}
