package com.pocketsafe

import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.BugReport
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.dp
import java.io.File
import com.pocketsafe.ui.Notice
import com.pocketsafe.ui.SettingRow
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.TextButton

/** Crashes saved as text files on the phone only (never sent); the newest 10 are kept. */
object CrashLog {
    private fun dir(ctx: Context) = File(ctx.filesDir, "crashes")

    fun install(ctx: Context) {
        val app = ctx.applicationContext
        val previous = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { thread, e ->
            runCatching { save(app, thread.name, e) }
            previous?.uncaughtException(thread, e) // still closes the app as usual
        }
    }

    private fun save(ctx: Context, thread: String, e: Throwable) {
        val d = dir(ctx).apply { mkdirs() }
        val info = ctx.packageManager.getPackageInfo(ctx.packageName, 0)
        val now = System.currentTimeMillis()
        File(d, "$now.txt").writeText(buildString {
            appendLine("PocketSafe ${info.versionName} (${info.longVersionCode})")
            appendLine("Android ${Build.VERSION.RELEASE} (SDK ${Build.VERSION.SDK_INT}) · ${Build.MANUFACTURER} ${Build.MODEL}")
            appendLine("Time ${java.time.Instant.ofEpochMilli(now)} · thread $thread")
            appendLine()
            append(e.stackTraceToString().take(20_000))
        })
        d.listFiles().orEmpty().sortedByDescending { it.name }.drop(10).forEach { it.delete() }
    }

    fun reports(ctx: Context): List<File> = dir(ctx).listFiles().orEmpty().sortedByDescending { it.name }
    fun text(ctx: Context) = reports(ctx).joinToString("\n\n────────\n\n") { it.readText() }
    fun clear(ctx: Context) { dir(ctx).deleteRecursively() }
}

/** Settings → About → Crash reports: how many; tap to read, share or clear them. */
@Composable
fun CrashRow() {
    val ctx = LocalContext.current
    val res = LocalResources.current
    var changed by remember { mutableIntStateOf(0) }
    val count = remember(changed) { CrashLog.reports(ctx).size }
    var open by remember { mutableStateOf(false) }
    SettingRow(Icons.Default.BugReport, stringResource(R.string.crashes),
        if (count == 0) stringResource(R.string.crashes_none) else pluralStringResource(R.plurals.crashes_n, count, count),
        onClick = { if (count > 0) open = true else Notice.show(res.getString(R.string.crashes_none)) })
    if (open) {
        val text = remember { CrashLog.text(ctx) }
        AlertDialog(
            onDismissRequest = { open = false },
            title = { Text(stringResource(R.string.crashes)) },
            text = {
                Column(Modifier.heightIn(max = 480.dp).verticalScroll(rememberScrollState())) {
                    Text(stringResource(R.string.crashes_text), style = MaterialTheme.typography.bodyMedium)
                    Text(text, Modifier.padding(top = 12.dp), style = MaterialTheme.typography.bodySmall.copy(fontFamily = FontFamily.Monospace))
                }
            },
            confirmButton = {
                TextButton(onClick = {
                    ctx.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain")
                        .putExtra(Intent.EXTRA_SUBJECT, "PocketSafe crash report").putExtra(Intent.EXTRA_TEXT, text), null))
                }) { Text(stringResource(R.string.share)) }
            },
            dismissButton = {
                TextButton(onClick = { CrashLog.clear(ctx); open = false; changed++ }) { Text(stringResource(R.string.clear)) }
            },
        )
    }
}
