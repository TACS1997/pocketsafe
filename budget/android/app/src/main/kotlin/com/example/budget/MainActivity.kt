package com.budget.tracker_app

import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/** Lets native code (notification listener, buttons) tell the Flutter side that caught payments changed. */
object Bridge {
    var channel: MethodChannel? = null
    fun changed() = Handler(Looper.getMainLooper()).post { channel?.invokeMethod("caughtChanged", null) }
}

class MainActivity : FlutterFragmentActivity() {
    private var editId: Long? = null
    private var statement: Intent? = null // asks for the statement check: a file opened/shared, or "Add" on its notification

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        editId = intent?.getLongExtra("caughtEdit", -1)?.takeIf { it > 0 }?.also { Notify.cancel(this, it) }
        // Reopened from the recent apps list, Android hands over the same old intent again.
        statement = intent?.takeIf { isStatement(it) && it.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY == 0 }
        val ch = MethodChannel(engine.dartExecutor.binaryMessenger, "pocketsafe/native")
        Bridge.channel = ch
        // Android (Xiaomi above all) may have dropped the notification reader while the app was closed: ask for it back.
        runCatching { android.service.notification.NotificationListenerService.requestRebind(android.content.ComponentName(this, PaymentListener::class.java)) }
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "caught" -> result.success(JSONArray(CatchStore.all(this)).toString())
                "setCaught" -> { val id = call.argument<Number>("id")!!.toLong()
                    CatchStore.setState(this, id, call.argument<String>("state")!!); Notify.cancel(this, id); result.success(null) }
                "readStatement" -> Thread {
                    // PDF text extraction is slow: off the UI thread, answer back on it
                    val out = runCatching {
                        parseNovoBanco(statementLines(this, java.io.File(call.argument<String>("path")!!)))?.let { st ->
                            mapOf("bank" to st.bank, "checked" to st.checked, "opening" to st.opening, "from" to st.from, "to" to st.to,
                                "rows" to st.rows.map { mapOf("day" to it.date, "description" to it.description,
                                    "title" to merchantOf(it.description), "cents" to it.cents, "balance" to it.balance) })
                        }
                    }
                    runOnUiThread { out.fold({ result.success(it) }, { result.error("read", it.message, null) }) }
                }.start()
                "catchEnabled" -> result.success((Settings.Secure.getString(contentResolver, "enabled_notification_listeners") ?: "")
                    .split(':').contains(android.content.ComponentName(this, PaymentListener::class.java).flattenToString()))
                "openCatchSettings" -> { startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)); result.success(null) }
                "openAppInfo" -> { startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))); result.success(null) }
                "apps" -> result.success(apps())
                "setApp" -> { val pkg = call.argument<String>("pkg")!!; val on = call.argument<Boolean>("on")!!
                    if (pkg in KNOWN_APPS || pkg in MAIL_APPS) CatchStore.toggle(this, "muted", pkg, !on) else CatchStore.toggle(this, "watched", pkg, on)
                    result.success(null) }
                "catchHealth" -> result.success(mapOf("connected" to CatchStore.markOf(this, "connected"), "heard" to CatchStore.markOf(this, "heard"),
                    "notifs" to NotificationManagerCompat.from(this).areNotificationsEnabled(),
                    "xiaomi" to (android.os.Build.MANUFACTURER.lowercase() in setOf("xiaomi", "redmi", "poco")),
                    "battery" to getSystemService(android.os.PowerManager::class.java).isIgnoringBatteryOptimizations(packageName),
                    "autostart" to miuiAutostart(), "autostartOpened" to (CatchStore.markOf(this, "autostartOpened") > 0)))
                // PocketSafe's own notification settings, or those of the bank app being set up ("pkg")
                "openNotifSettings" -> { startActivity(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                    .putExtra(Settings.EXTRA_APP_PACKAGE, call.argument<String>("pkg") ?: packageName)); result.success(null) }
                "openApp" -> { val launch = packageManager.getLaunchIntentForPackage(call.argument<String>("pkg")!!)
                    if (launch != null) startActivity(launch); result.success(launch != null) }
                // Xiaomi stops background apps (and their notification reader) unless "Autostart" is on.
                "openAutostart" -> { CatchStore.mark(this, "autostartOpened"); runCatching { startActivity(Intent().setComponent(android.content.ComponentName("com.miui.securitycenter",
                        "com.miui.permcenter.autostart.AutoStartManagementActivity"))) }
                    .onFailure { startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))) }
                    result.success(null) }
                "takeEdit" -> { result.success(editId); editId = null }
                "takeStatement" -> { val s = statement; statement = null
                    if (s != null) Notify.cancelStatement(this)
                    if (s == null) result.success(null)
                    else Thread {
                        // copied while Android still lets us read it; "" (choose the file) when there's none or it can't be read
                        val path = runCatching { fileOf(s)?.let { copyStatement(it) } }.getOrNull() ?: ""
                        runOnUiThread { result.success(path) }
                    }.start() }
                // the bank connection's key: in, out only as a signed token (BankKey.kt)
                "bankKeySave" -> result.success(BankKey.save(this, call.argument<String>("pem")!!))
                "bankKeyHas" -> result.success(BankKey.has(this))
                "bankKeyClear" -> { BankKey.clear(this); result.success(null) }
                "bankToken" -> result.success(BankKey.token(this, call.argument<String>("app")!!))
                "is64" -> result.success(android.os.Build.SUPPORTED_64_BIT_ABIS.isNotEmpty())
                "installApk" -> result.success(install(call.argument<String>("path")!!))
                else -> result.notImplemented()
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        intent.getLongExtra("caughtEdit", -1).takeIf { it > 0 }?.let { editId = it; Notify.cancel(this, it); Bridge.changed() }
        if (isStatement(intent)) { statement = intent; Bridge.changed() }
    }

    private fun isStatement(i: Intent) = i.action == Notify.STATEMENT || fileOf(i) != null

    /** The file another app opened with PocketSafe or shared to it. */
    @Suppress("DEPRECATION")
    private fun fileOf(i: Intent): Uri? = when (i.action) {
        Intent.ACTION_VIEW -> i.data
        Intent.ACTION_SEND -> i.getParcelableExtra(Intent.EXTRA_STREAM)
        else -> null
    }?.takeIf { it.scheme == "content" }

    private fun copyStatement(uri: Uri): String {
        val bytes = contentResolver.openInputStream(uri)!!.use { it.readBytes() }
        val pdf = bytes.size > 4 && String(bytes, 0, 4, Charsets.US_ASCII) == "%PDF"
        return File(cacheDir, if (pdf) "statement.pdf" else "statement.csv").apply { writeBytes(bytes) }.path
    }

    override fun onDestroy() { Bridge.channel = null; super.onDestroy() }

    /** Xiaomi's Autostart switch (its own app-op 10008, no public API): true/false, or null when it can't be read. */
    private fun miuiAutostart(): Boolean? = runCatching {
        val ops = getSystemService(android.app.AppOpsManager::class.java)
        val m = android.app.AppOpsManager::class.java.getMethod("checkOpNoThrow", Int::class.javaPrimitiveType, Int::class.javaPrimitiveType, String::class.java)
        (m.invoke(ops, 10008, applicationInfo.uid, packageName) as Int) == android.app.AppOpsManager.MODE_ALLOWED
    }.getOrNull()

    /** Known payment apps that are installed, plus apps that showed € amounts or were turned on, with names. */
    private fun apps(): String {
        val pm = packageManager
        fun label(p: String) = runCatching { pm.getApplicationLabel(pm.getApplicationInfo(p, 0)).toString() }.getOrNull()
        val out = JSONArray()
        (KNOWN_APPS + MAIL_APPS + CatchStore.set(this, "seen") + CatchStore.set(this, "watched")).forEach { p ->
            val name = label(p) ?: if (p in KNOWN_APPS || p in MAIL_APPS) return@forEach else p
            out.put(JSONObject().put("pkg", p).put("label", name).put("known", p in KNOWN_APPS || p in MAIL_APPS).put("mail", p in MAIL_APPS).put("heard", CatchStore.markOf(this, "heard:$p")).put("on", CatchStore.watched(this, p)))
        }
        return out.toString()
    }

    /** In-app update: opens Android's installer for the downloaded APK (asks once to allow installs from PocketSafe). */
    private fun install(path: String): Boolean {
        if (!packageManager.canRequestPackageInstalls()) {
            startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName")))
            return false
        }
        val uri = FileProvider.getUriForFile(this, "$packageName.files", File(path))
        startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(uri, "application/vnd.android.package-archive")
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK))
        return true
    }
}
