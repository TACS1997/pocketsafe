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
        val hasAmount = HAS_AMOUNT.containsMatchIn("$title $text")
        if (!CatchStore.watched(this, pkg)) {
            if (hasAmount) CatchStore.toggle(this, "seen", pkg, true)
            return
        }
        val c = catchPayment(pkg, title, text)
        if (c == null && !hasAmount) return
        val id = CatchStore.add(this, pkg, "$title\n$text", c, sbn.postTime) ?: return
        if (c != null) CatchStore.get(this, id)?.let { Notify.ask(this, id, Catch(it.optLong("cents"), it.optString("merchant"))) }
        Bridge.changed()
    }
}
