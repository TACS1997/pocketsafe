package com.pocketsafe.ui

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ReceiptLong
import androidx.compose.material.icons.filled.AccountBalanceWallet
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material3.ExtendedFloatingActionButton
import androidx.compose.material3.Icon
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.pocketsafe.AppDb
import com.pocketsafe.R
import com.pocketsafe.UpdateBanner
import com.pocketsafe.ensureDefaults

sealed interface Screen {
    data object Home : Screen
    data object Txns : Screen
    data object Accounts : Screen
    data object Settings : Screen
    data class Edit(val id: Long = 0, val caught: Long = 0, val income: Boolean = false) : Screen
    data object Import : Screen
    data object Categories : Screen
    data object Catching : Screen
    data object Licences : Screen
}

private val TABS = listOf(Screen.Home, Screen.Txns, Screen.Accounts, Screen.Settings)

class Nav {
    val stack = mutableStateListOf<Screen>(Screen.Home)
    val top get() = stack.last()
    fun go(s: Screen) { stack += s }
    fun back() { if (stack.size > 1) stack.removeAt(stack.lastIndex) }
    fun tab(s: Screen) { stack.clear(); stack += s }
}

/** [openCaught]: a caught payment's "Edit" button opened the app. */
@Composable
fun AppRoot(nav: Nav) {
    val ctx = LocalContext.current
    val dao = remember { AppDb.dao(ctx) }
    LaunchedEffect(Unit) { ensureDefaults(dao) }
    val accounts by dao.accounts().collectAsState(initial = null)
    val snack = remember { SnackbarHostState() }
    val notice by Notice.text.collectAsState()
    LaunchedEffect(notice) { notice?.let { snack.showSnackbar(it); Notice.text.value = null } }
    PocketTheme {
        val list = accounts ?: return@PocketTheme
        if (list.isEmpty()) { FirstRun(); return@PocketTheme }
        BackHandler(nav.stack.size > 1) { nav.back() }
        val top = nav.top
        Scaffold(
            snackbarHost = { SnackbarHost(snack) },
            bottomBar = {
                if (top in TABS) NavigationBar {
                    listOf(
                        Triple(Screen.Home, Icons.Default.Home, R.string.nav_home),
                        Triple(Screen.Txns, Icons.AutoMirrored.Filled.ReceiptLong, R.string.nav_txns),
                        Triple(Screen.Accounts, Icons.Default.AccountBalanceWallet, R.string.nav_accounts),
                        Triple(Screen.Settings, Icons.Default.Settings, R.string.nav_settings),
                    ).forEach { (s, icon, label) ->
                        NavigationBarItem(top == s, { nav.tab(s) }, { Icon(icon, null) }, label = { Text(stringResource(label)) })
                    }
                }
            },
            floatingActionButton = {
                if (top == Screen.Home || top == Screen.Txns) ExtendedFloatingActionButton(onClick = { nav.go(Screen.Edit()) },
                    icon = { Icon(Icons.Default.Add, null) }, text = { Text(stringResource(R.string.add)) })
            },
        ) { pad ->
            Box(Modifier.fillMaxSize().padding(pad)) {
                when (top) {
                    Screen.Home -> HomeScreen(nav)
                    Screen.Txns -> TxnsScreen(nav)
                    Screen.Accounts -> AccountsScreen(nav)
                    Screen.Settings -> SettingsScreen(nav)
                    is Screen.Edit -> EditScreen(nav, top)
                    Screen.Import -> ImportScreen(nav)
                    Screen.Categories -> CategoriesScreen(nav)
                    Screen.Catching -> CatchingScreen(nav)
                    Screen.Licences -> LicencesScreen(nav)
                }
                if (top in TABS) UpdateBanner(Modifier.align(Alignment.BottomCenter).padding(12.dp))
            }
        }
    }
}
