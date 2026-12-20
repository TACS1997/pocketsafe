package com.pocketsafe

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.Settings as AndroidSettings
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import com.pocketsafe.ui.Notice

/** "v0.10" vs "0.9": dot-separated numbers, missing parts = 0; anything unparseable is never newer. */
fun isNewer(remoteTag: String, local: String): Boolean {
    fun parts(v: String): List<Int>? = v.removePrefix("v").split('.').map { it.toIntOrNull() ?: return null }
    val r = parts(remoteTag) ?: return false
    val l = parts(local) ?: return false
    for (i in 0 until maxOf(r.size, l.size)) {
        val a = r.getOrElse(i) { 0 }; val b = l.getOrElse(i) { 0 }
        if (a != b) return a > b
    }
    return false
}

/**
 * A release's notes in the phone's language: the text before a "**Português**" line is English, the text after it
 * Portuguese (each release on GitHub is written that way). Older notes without the line are shown as they are.
 */
fun notesFor(body: String, lang: String): String {
    val parts = body.split(Regex("""(?m)^\s*\*\*Português\*\*\s*$"""), limit = 2)
    return (if (parts.size == 2 && lang == "pt") parts[1] else parts[0]).trim()
}

/** Phones that can only run 32-bit apps get the "-armv7" APK; all others the 64-bit one. */
val only32Bit get() = android.os.Build.SUPPORTED_64_BIT_ABIS.isEmpty()
fun isArmv7Apk(name: String) = name.contains("armv7")

data class Release(val tag: String, val apkUrl: String, val notes: String)

/** Same as CavyLife: new versions are GitHub releases in the public pocketsafe-releases repo. */
object Updater {
    private const val LATEST = "https://api.github.com/repos/TACS1997/pocketsafe-releases/releases/latest"
    val available = MutableStateFlow<Release?>(null)
    val busy = MutableStateFlow(false)
    var checked = false // once per app start
    var later = false   // "Later" hides the bar until the next start

    /** Nothing about the user is sent: a plain GET of the public release list. */
    private suspend fun latest(): Release? = withContext(Dispatchers.IO) {
        try {
            val c = URL(LATEST).openConnection() as HttpURLConnection
            c.connectTimeout = 10_000; c.readTimeout = 10_000
            c.setRequestProperty("Accept", "application/vnd.github+json")
            if (c.responseCode != 200) return@withContext null
            val o = JSONObject(c.inputStream.bufferedReader().readText())
            val assets = o.getJSONArray("assets")
            val apks = (0 until assets.length()).map { assets.getJSONObject(it) }.filter { it.getString("name").endsWith(".apk") }
            val apk = apks.firstOrNull { isArmv7Apk(it.getString("name")) == only32Bit } ?: apks.firstOrNull() ?: return@withContext null
            Release(o.getString("tag_name"), apk.getString("browser_download_url"), o.optString("body", ""))
        } catch (e: Exception) { null }
    }

    /** Returns true if a newer version exists. */
    suspend fun check(ctx: Context): Boolean {
        checked = true
        val r = latest()
        val mine = ctx.packageManager.getPackageInfo(ctx.packageName, 0).versionName ?: return false
        val newer = r != null && isNewer(r.tag, mine)
        available.value = if (newer) r else null
        return newer
    }

    suspend fun install(ctx: Context, r: Release) {
        if (!ctx.packageManager.canRequestPackageInstalls()) {
            ctx.startActivity(Intent(AndroidSettings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${ctx.packageName}"))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            return
        }
        busy.value = true
        val file = try {
            withContext(Dispatchers.IO) {
                try {
                    val dir = File(ctx.cacheDir, "updates").apply { mkdirs() }
                    val f = File(dir, "PocketSafe.apk")
                    URL(r.apkUrl).openStream().use { i -> f.outputStream().use { i.copyTo(it) } }
                    f
                } catch (e: Exception) { null }
            }
        } finally { busy.value = false }
        if (file == null) { Notice.show(ctx.getString(R.string.update_failed)); return }
        val uri = FileProvider.getUriForFile(ctx, "${ctx.packageName}.files", file)
        ctx.startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(uri, "application/vnd.android.package-archive")
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK))
    }
}

/** Checks once when the app opens; shows a bar when there's a new version. */
@Composable
fun UpdateBanner(modifier: Modifier) {
    val ctx = LocalContext.current
    val scope = rememberCoroutineScope()
    val r by Updater.available.collectAsState()
    val busy by Updater.busy.collectAsState()
    LaunchedEffect(Unit) { if (!Updater.checked) Updater.check(ctx) }
    var notes by remember { mutableStateOf(false) }
    val rel = r ?: return
    if (Updater.later) return
    if (notes) AlertDialog({ notes = false },
        title = { Text(stringResource(R.string.update_whats_new, rel.tag.removePrefix("v"))) },
        text = { Text(notesFor(rel.notes, java.util.Locale.getDefault().language), Modifier.heightIn(max = 420.dp).verticalScroll(rememberScrollState())) },
        confirmButton = { TextButton({ notes = false; scope.launch { Updater.install(ctx, rel) } }) { Text(stringResource(R.string.update)) } },
        dismissButton = { TextButton({ notes = false }) { Text(stringResource(R.string.cancel)) } })
    Surface(modifier, shape = RoundedCornerShape(16.dp), color = MaterialTheme.colorScheme.primaryContainer, shadowElevation = 6.dp) {
        Row(Modifier.fillMaxWidth().padding(start = 16.dp, end = 8.dp, top = 6.dp, bottom = 6.dp), verticalAlignment = Alignment.CenterVertically) {
            // Tap the text: what the new version brings (the release notes on GitHub).
            Text(stringResource(R.string.update_available, rel.tag.removePrefix("v")),
                Modifier.weight(1f).clickable(enabled = rel.notes.isNotBlank()) { notes = true }.padding(vertical = 8.dp),
                textDecoration = if (rel.notes.isNotBlank()) TextDecoration.Underline else null)
            TextButton({ Updater.later = true; Updater.available.value = null }) { Text(stringResource(R.string.update_later)) }
            Button({ scope.launch { Updater.install(ctx, rel) } }, enabled = !busy) {
                Text(stringResource(if (busy) R.string.update_downloading else R.string.update))
            }
        }
    }
}
