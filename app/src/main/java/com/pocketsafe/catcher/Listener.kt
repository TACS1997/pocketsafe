package com.pocketsafe.catcher

import android.app.Notification
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import com.pocketsafe.AppDb
import com.pocketsafe.Caught
import com.pocketsafe.Prefs
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch

private val HAS_AMOUNT = Regex("""(€|EUR)\s?\d|\d\s?(€|EUR\b)""")

/**
 * Reads notifications from watched apps (Google Wallet, MB WAY, Revolut, banks, and any app added in Settings).
 * A payment becomes a Caught row plus an "Add this?" notification; nothing is saved as spending until you confirm.
 * Nothing leaves the phone.
 */
class Listener : NotificationListenerService() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    override fun onNotificationPosted(sbn: StatusBarNotification) {
        val pkg = sbn.packageName
        if (pkg == packageName || sbn.notification.flags and Notification.FLAG_GROUP_SUMMARY != 0) return
        val ex = sbn.notification.extras
        val title = ex.getCharSequence(Notification.EXTRA_TITLE)?.toString().orEmpty()
        val text = (ex.getCharSequence(Notification.EXTRA_BIG_TEXT) ?: ex.getCharSequence(Notification.EXTRA_TEXT))?.toString().orEmpty()
        val watched = (pkg in KNOWN_APPS && pkg !in Prefs.muted(this)) || pkg in Prefs.watched(this)
        if (!watched) { if (HAS_AMOUNT.containsMatchIn("$title $text")) Prefs.addSeen(this, pkg); return }
        val c = catchPayment(pkg, title, text)
        scope.launch {
            val dao = AppDb.dao(this@Listener)
            if (c == null) {
                // Kept (on the phone only) so the reader can be taught this app's wording later.
                if (HAS_AMOUNT.containsMatchIn("$title $text")) dao.add(Caught(pkg = pkg, text = "$title\n$text", cents = 0, merchant = "", time = sbn.postTime, state = "unknown"))
                return@launch
            }
            if (dao.recentSame(c.cents, c.merchant, sbn.postTime - 120_000) > 0) return@launch // apps often post the same payment twice
            val id = dao.add(Caught(pkg = pkg, text = "$title\n$text", cents = c.cents, merchant = c.merchant, time = sbn.postTime))
            Notify.ask(this@Listener, id, c)
        }
    }

    override fun onDestroy() { scope.cancel(); super.onDestroy() }
}
