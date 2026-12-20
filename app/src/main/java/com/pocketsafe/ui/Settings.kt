package com.pocketsafe.ui

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.appcompat.app.AppCompatDelegate
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.OpenInNew
import androidx.compose.material.icons.filled.Apps
import androidx.compose.material.icons.filled.Category
import androidx.compose.material.icons.filled.Code
import androidx.compose.material.icons.filled.Description
import androidx.compose.material.icons.filled.Feedback
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.Language
import androidx.compose.material.icons.filled.Lightbulb
import androidx.compose.material.icons.filled.NotificationsActive
import androidx.compose.material.icons.filled.SystemUpdate
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.dp
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import androidx.core.os.LocaleListCompat
import androidx.lifecycle.compose.LifecycleResumeEffect
import com.pocketsafe.AppDb
import com.pocketsafe.Caught
import com.pocketsafe.CrashRow
import com.pocketsafe.FeedbackDialog
import com.pocketsafe.Prefs
import com.pocketsafe.R
import com.pocketsafe.Updater
import com.pocketsafe.catcher.KNOWN_APPS
import kotlinx.coroutines.launch

const val PRIVACY_URL = "https://github.com/TACS1997/pocketsafe-releases/blob/main/PRIVACY.md"
fun openUrl(ctx: android.content.Context, url: String) = runCatching { ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url))) }

@Composable
fun SettingsScreen(nav: Nav) {
    val ctx = LocalContext.current
    val scope = rememberCoroutineScope()
    var feedback by remember { mutableStateOf(false) }
    var language by remember { mutableStateOf(false) }
    val version = remember { ctx.packageManager.getPackageInfo(ctx.packageName, 0).versionName }
    Column(Modifier.verticalScroll(rememberScrollState())) {
        Text(stringResource(R.string.nav_settings), Modifier.padding(20.dp), style = MaterialTheme.typography.headlineSmall)
        Section {
            SettingRow(Icons.Default.NotificationsActive, stringResource(R.string.catch_title), stringResource(R.string.catch_sub), onClick = { nav.go(Screen.Catching) })
            SettingRow(Icons.Default.Category, stringResource(R.string.categories), onClick = { nav.go(Screen.Categories) })
            SettingRow(Icons.Default.Language, stringResource(R.string.language), onClick = { language = true })
        }
        Section(stringResource(R.string.about)) {
            SettingRow(Icons.Default.Info, "PocketSafe $version", stringResource(R.string.about_text))
            SettingRow(Icons.Default.SystemUpdate, stringResource(R.string.check_updates), onClick = {
                scope.launch { if (!Updater.check(ctx)) Notice.show(ctx.getString(R.string.up_to_date)) }
            })
            SettingRow(Icons.Default.Feedback, stringResource(R.string.feedback), stringResource(R.string.feedback_sub), onClick = { feedback = true })
            SettingRow(Icons.Default.Code, stringResource(R.string.licences), stringResource(R.string.licences_sub), onClick = { nav.go(Screen.Licences) })
            CrashRow()
        }
        Text("", Modifier.padding(16.dp))
    }
    if (feedback) FeedbackDialog { feedback = false }
    if (language) AlertDialog({ language = false }, title = { Text(stringResource(R.string.language)) }, text = {
        Column {
            listOf(R.string.lang_system to "", R.string.lang_en to "en", R.string.lang_pt to "pt-PT").forEach { (label, tag) ->
                TextButton({ AppCompatDelegate.setApplicationLocales(LocaleListCompat.forLanguageTags(tag)); language = false }) { Text(stringResource(label)) }
            }
        }
    }, confirmButton = {})
}

/** Settings → Purchase catching: notification access, where caught purchases go, which apps are read. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun CatchingScreen(nav: Nav) {
    val ctx = LocalContext.current
    val dao = remember { AppDb.dao(ctx) }
    var enabled by remember { mutableStateOf(false) }
    var refresh by remember { mutableIntStateOf(0) }
    LifecycleResumeEffect(Unit) { enabled = NotificationManagerCompat.getEnabledListenerPackages(ctx).contains(ctx.packageName); refresh++; onPauseOrDispose {} }
    val askNotify = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) {}
    val accounts by dao.accounts().collectAsState(initial = emptyList())
    var target by remember { mutableStateOf(Prefs.catchAccount(ctx)) }
    var unknown by remember { mutableStateOf(emptyList<Caught>()) }
    var showUnknown by remember { mutableStateOf(false) }
    LaunchedEffect(refresh) { unknown = dao.unknown() }
    val pm = ctx.packageManager
    fun appName(pkg: String) = runCatching { pm.getApplicationLabel(pm.getApplicationInfo(pkg, 0)).toString() }.getOrNull()
    Column(Modifier.verticalScroll(rememberScrollState())) {
        TopBar(stringResource(R.string.catch_title), nav)
        Column(Modifier.padding(horizontal = 20.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Text(stringResource(R.string.catch_explain))
            if (enabled) Text(stringResource(R.string.catch_is_on), color = MaterialTheme.moneyIn, style = MaterialTheme.typography.titleMedium)
            else {
                Button({
                    if (Build.VERSION.SDK_INT >= 33 && ContextCompat.checkSelfPermission(ctx, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED)
                        askNotify.launch(Manifest.permission.POST_NOTIFICATIONS)
                    ctx.startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
                }) { Text(stringResource(R.string.catch_enable)) }
                Text(stringResource(R.string.catch_restricted), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                OutlinedButton({ ctx.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:${ctx.packageName}"))) }) {
                    Text(stringResource(R.string.app_info))
                }
            }
            if (accounts.size > 1) {
                Text(stringResource(R.string.catch_account), style = MaterialTheme.typography.titleSmall)
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    accounts.forEachIndexed { i, a ->
                        FilterChip(target == a.id || (target == 0L && i == 0), { target = a.id; Prefs.setCatchAccount(ctx, a.id) }, { Text(a.name) })
                    }
                }
            }
        }
        val installedKnown = remember(refresh) { KNOWN_APPS.mapNotNull { p -> appName(p)?.let { p to it } } }
        Section(stringResource(R.string.catch_apps)) {
            if (installedKnown.isEmpty()) Text(stringResource(R.string.catch_none_installed), Modifier.padding(16.dp))
            installedKnown.forEach { (p, name) ->
                var on by remember(p) { mutableStateOf(p !in Prefs.muted(ctx)) }
                SettingRow(Icons.Default.Apps, name) { Switch(on, { on = it; Prefs.setMuted(ctx, p, !it) }) }
            }
        }
        val seen = remember(refresh) { (Prefs.seen(ctx) + Prefs.watched(ctx) - KNOWN_APPS).map { p -> p to (appName(p) ?: p) } }
        Section(stringResource(R.string.catch_seen)) {
            if (seen.isEmpty()) Text(stringResource(R.string.catch_seen_none), Modifier.padding(16.dp), style = MaterialTheme.typography.bodySmall)
            seen.forEach { (p, name) ->
                var on by remember(p) { mutableStateOf(p in Prefs.watched(ctx)) }
                SettingRow(Icons.Default.Apps, name) { Switch(on, { on = it; Prefs.setWatched(ctx, p, it) }) }
            }
        }
        if (unknown.isNotEmpty()) Section {
            SettingRow(Icons.Default.Lightbulb, stringResource(R.string.catch_unknown, unknown.size), stringResource(R.string.catch_unknown_sub), onClick = { showUnknown = true })
        }
        Text("", Modifier.padding(16.dp))
    }
    if (showUnknown) AlertDialog({ showUnknown = false }, title = { Text(stringResource(R.string.catch_unknown, unknown.size)) }, text = {
        Text(unknown.joinToString("\n\n") { "${appName(it.pkg) ?: it.pkg}:\n${it.text}" }, Modifier.heightIn(max = 420.dp).verticalScroll(rememberScrollState()),
            style = MaterialTheme.typography.bodySmall.copy(fontFamily = FontFamily.Monospace))
    }, confirmButton = { TextButton({ showUnknown = false }) { Text(stringResource(R.string.ok)) } })
}

/** One part the app is built with, or an idea it took; `files` are licence texts in assets/licenses. */
private class Credit(val name: String, val by: String, val licence: String, val file: String? = null, val url: String? = null)

private val CREDITS = listOf(
    Credit("Cashew (ideas only, no code)", "James Kokoska", "GPL-3.0 · PocketSafe is its own code", url = "https://github.com/jameskokoska/Cashew"),
    Credit("Android Jetpack (Compose, Material 3, Room, AppCompat, Activity, Lifecycle)", "The Android Open Source Project", "Apache License 2.0", "apache-2.0.txt"),
    Credit("Material icons (category and app icons)", "Google LLC", "Apache License 2.0", "apache-2.0.txt"),
    Credit("Kotlin and kotlinx.coroutines", "JetBrains s.r.o. and contributors", "Apache License 2.0", "apache-2.0.txt"),
    Credit("PdfBox-Android (reads statement PDFs)", "Tom Roush · port of Apache PDFBox (The Apache Software Foundation)", "Apache License 2.0", "apache-2.0.txt"),
)

@Composable
fun LicencesScreen(nav: Nav) {
    val ctx = LocalContext.current
    var reading by remember { mutableStateOf<Credit?>(null) }
    Column(Modifier.verticalScroll(rememberScrollState())) {
        TopBar(stringResource(R.string.licences), nav)
        Text(stringResource(R.string.licences_intro), Modifier.padding(horizontal = 20.dp, vertical = 8.dp))
        Section {
            SettingRow(Icons.Default.Description, stringResource(R.string.privacy_policy), stringResource(R.string.privacy_policy_hint),
                onClick = { openUrl(ctx, PRIVACY_URL) }) { Icon(Icons.AutoMirrored.Filled.OpenInNew, null) }
        }
        Section(stringResource(R.string.lic_software)) {
            CREDITS.forEach { c ->
                SettingRow(Icons.Default.Code, c.name, "${c.by}\n${c.licence}", onClick = { if (c.url != null) openUrl(ctx, c.url) else reading = c },
                    trailing = if (c.url != null) ({ Icon(Icons.AutoMirrored.Filled.OpenInNew, null) }) else null)
            }
        }
        Text("", Modifier.padding(16.dp))
    }
    reading?.let { c ->
        val text = remember(c) { runCatching { ctx.assets.open("licenses/${c.file}").bufferedReader().readText() }.getOrDefault("") }
        AlertDialog({ reading = null }, title = { Text(c.name) }, text = {
            Text(text, Modifier.heightIn(max = 480.dp).verticalScroll(rememberScrollState()), style = MaterialTheme.typography.bodySmall.copy(fontFamily = FontFamily.Monospace))
        }, confirmButton = { TextButton({ reading = null }) { Text(stringResource(R.string.ok)) } })
    }
}
