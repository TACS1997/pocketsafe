package com.pocketsafe

import android.os.Build
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilterChip
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL

/**
 * Settings → About → Give feedback / report a bug (like CavyLife): sent as an issue on the private code repo, so
 * nobody needs a GitHub account. The token (keystore.properties feedbackToken) can only create issues on that repo.
 */
object Feedback {
    private const val ISSUES = "https://api.github.com/repos/TACS1997/pocketsafe/issues"
    val ready get() = BuildConfig.FEEDBACK_TOKEN.isNotBlank()

    /** [bug]: a problem (adds the crash reports saved on the phone), else an idea. True when GitHub took it. */
    suspend fun send(ctx: android.content.Context, bug: Boolean, text: String): Boolean = withContext(Dispatchers.IO) {
        runCatching {
            val title = (if (bug) "[Bug] " else "[Idea] ") + text.lines().first().take(70)
            val crashes = if (bug) CrashLog.text(ctx).takeIf { it.isNotBlank() }?.takeLast(12_000) else null
            val info = ctx.packageManager.getPackageInfo(ctx.packageName, 0)
            val body = text + (crashes?.let { "\n\n<details><summary>Crash reports</summary>\n\n```\n$it\n```\n</details>" } ?: "") +
                "\n\n---\nPocketSafe ${info.versionName} (${info.longVersionCode}) · Android ${Build.VERSION.RELEASE} · ${Build.MANUFACTURER} ${Build.MODEL}"
            val c = URL(ISSUES).openConnection() as HttpURLConnection
            c.requestMethod = "POST"; c.doOutput = true; c.connectTimeout = 15_000; c.readTimeout = 15_000
            c.setRequestProperty("Authorization", "Bearer ${BuildConfig.FEEDBACK_TOKEN}")
            c.setRequestProperty("Accept", "application/vnd.github+json")
            c.setRequestProperty("Content-Type", "application/json")
            c.outputStream.use { it.write(JSONObject().put("title", title).put("body", body).toString().toByteArray()) }
            val ok = c.responseCode in 200..299
            c.disconnect(); ok
        }.getOrDefault(false)
    }
}

@Composable
fun FeedbackDialog(onDismiss: () -> Unit) {
    val ctx = LocalContext.current
    val scope = rememberCoroutineScope()
    var bug by remember { mutableStateOf(true) }
    var text by remember { mutableStateOf("") }
    var state by remember { mutableIntStateOf(0) } // 0 writing, 1 sending, 2 sent, 3 failed
    val hasCrashes = remember { CrashLog.reports(ctx).isNotEmpty() }
    AlertDialog(onDismiss, title = { Text(stringResource(R.string.feedback)) }, text = {
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            when {
                !Feedback.ready -> Text(stringResource(R.string.fb_not_ready))
                state == 2 -> Text(stringResource(R.string.fb_sent))
                else -> {
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        FilterChip(bug, { bug = true }, { Text(stringResource(R.string.fb_bug)) })
                        FilterChip(!bug, { bug = false }, { Text(stringResource(R.string.fb_idea)) })
                    }
                    OutlinedTextField(text, { text = it.take(2000) }, Modifier.fillMaxWidth().heightIn(min = 120.dp),
                        label = { Text(stringResource(if (bug) R.string.fb_bug_hint else R.string.fb_idea_hint)) })
                    if (bug && hasCrashes) Text(stringResource(R.string.fb_crashes), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    Text(stringResource(R.string.fb_note), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    if (state == 1) CircularProgressIndicator()
                    if (state == 3) Text(stringResource(R.string.fb_failed), color = MaterialTheme.colorScheme.error)
                }
            }
        }
    }, confirmButton = {
        if (Feedback.ready && state != 2) TextButton({
            state = 1
            scope.launch { state = if (Feedback.send(ctx, bug, text.trim())) 2 else 3 }
        }, enabled = text.isNotBlank() && state != 1) { Text(stringResource(R.string.fb_send)) }
        else TextButton(onDismiss) { Text(stringResource(R.string.ok)) }
    }, dismissButton = { if (Feedback.ready && state != 2) TextButton(onDismiss) { Text(stringResource(R.string.cancel)) } })
}
