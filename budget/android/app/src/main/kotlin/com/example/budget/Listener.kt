package com.budget.tracker_app

import android.app.Notification
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification

private val HAS_AMOUNT = Regex("""(€|EUR)\s?\d|\d\s?(€|EUR\b)""")

/**
 * PocketSafe: reads notifications from watched apps (Google Wallet, MB WAY, Revolut, banks, any app turned on).
 * A payment becomes an "Add this?" notification; nothing is added until it is saved on the Add page. Nothing leaves the phone.
 */
class PaymentListener : NotificationListenerService() {
    // Health marks for the "Purchase catching" page: when Android last connected us and when we last heard anything.
    override fun onListenerConnected() = CatchStore.mark(this, "connected")

    override fun onNotificationPosted(sbn: StatusBarNotification) {
        val pkg = sbn.packageName
        CatchStore.mark(this, "heard")
        if (pkg == packageName || sbn.notification.flags and Notification.FLAG_GROUP_SUMMARY != 0) return
        val ex = sbn.notification.extras
        val title = ex.getCharSequence(Notification.EXTRA_TITLE)?.toString().orEmpty()
        val text = (ex.getCharSequence(Notification.EXTRA_BIG_TEXT) ?: ex.getCharSequence(Notification.EXTRA_TEXT))?.toString().orEmpty()
        if (pkg in MAIL_APPS) {
            if (!CatchStore.watched(this, pkg)) return
            // The subject is the notification's text; the big text repeats it with the start of the email.
            val subject = ex.getCharSequence(Notification.EXTRA_TEXT)?.toString().orEmpty()
            val body = if (text.startsWith(subject)) text else "$subject\n$text"
            statementEmail(body)?.let { month ->
                CatchStore.mark(this, "heard:$pkg")
                // Mail apps post the same email again and again: once per sender and month.
                val key = "statement:$title:$month"
                if (sbn.postTime - CatchStore.markOf(this, key) > 20 * 86_400_000L) {
                    CatchStore.mark(this, key)
                    Notify.askStatement(this, month, pkg)
                }
                return
            }
            val d = directDebit(title, body, java.time.LocalDate.now()) ?: return
            CatchStore.mark(this, "heard:$pkg")
            val id = CatchStore.addDebit(this, pkg, "$title\n$body", d, sbn.postTime) ?: return
            Notify.askDebit(this, id, d)
            Bridge.changed()
            return
        }
        val hasAmount = HAS_AMOUNT.containsMatchIn("$title $text")
        if (!CatchStore.watched(this, pkg)) {
            if (hasAmount) CatchStore.toggle(this, "seen", pkg, true)
            return
        }
        CatchStore.mark(this, "heard:$pkg") // the bank guide shows that its notifications arrive
        val c = catchPayment(pkg, title, text)
        if (c == null && !hasAmount) return
        val id = CatchStore.add(this, pkg, "$title\n$text", c, sbn.postTime) ?: return
        if (c != null) CatchStore.get(this, id)?.let { Notify.ask(this, id, Catch(it.optLong("cents"), it.optString("merchant"))) }
        Bridge.changed()
    }
}
