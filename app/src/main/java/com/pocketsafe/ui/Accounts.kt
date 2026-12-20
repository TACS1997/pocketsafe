package com.pocketsafe.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AccountBalanceWallet
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Category
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.FilledIconToggleButton
import androidx.compose.material3.FilledTonalIconToggleButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButtonDefaults
import androidx.compose.ui.graphics.Color
import androidx.compose.material3.Button
import androidx.compose.material3.FilterChip
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.pocketsafe.Account
import com.pocketsafe.AppDb
import com.pocketsafe.Category
import com.pocketsafe.R
import com.pocketsafe.formatMoney
import com.pocketsafe.label
import com.pocketsafe.parseAmount
import kotlinx.coroutines.launch

@Composable
fun AccountsScreen(nav: Nav) {
    val ctx = LocalContext.current
    val dao = remember { AppDb.dao(ctx) }
    val accounts by dao.accounts().collectAsState(initial = emptyList())
    val txns by dao.txns().collectAsState(initial = emptyList())
    var editing by remember { mutableStateOf<Account?>(null) }
    val bal = balances(accounts, txns)
    Column(Modifier.verticalScroll(rememberScrollState())) {
        Text(stringResource(R.string.nav_accounts), Modifier.padding(20.dp), style = MaterialTheme.typography.headlineSmall)
        Section {
            accounts.forEach { a ->
                SettingRow(Icons.Default.AccountBalanceWallet, a.name, a.currency, onClick = { editing = a }) {
                    Text(formatMoney(bal[a.id] ?: 0, a.currency), fontWeight = FontWeight.SemiBold)
                }
            }
            SettingRow(Icons.Default.Add, stringResource(R.string.add_account), onClick = { editing = Account(name = "") })
        }
        Section {
            SettingRow(Icons.Default.Category, stringResource(R.string.categories), onClick = { nav.go(Screen.Categories) })
        }
    }
    editing?.let { a -> AccountDialog(a, canDelete = accounts.size > 1) { editing = null } }
}

@Composable
private fun AccountDialog(a: Account, canDelete: Boolean, close: () -> Unit) {
    val ctx = LocalContext.current
    val dao = remember { AppDb.dao(ctx) }
    val scope = rememberCoroutineScope()
    var name by remember { mutableStateOf(a.name) }
    var start by remember { mutableStateOf(if (a.id == 0L) "" else "%.2f".format(a.startCents / 100.0).replace('.', ',')) }
    var currency by remember { mutableStateOf(a.currency) }
    var askDelete by remember { mutableStateOf(false) }
    AlertDialog(close, title = { Text(stringResource(if (a.id == 0L) R.string.add_account else R.string.edit_account)) }, text = {
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            OutlinedTextField(name, { name = it }, label = { Text(stringResource(R.string.account_name)) }, singleLine = true)
            OutlinedTextField(start, { start = it }, label = { Text(stringResource(R.string.start_balance)) }, singleLine = true,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal), supportingText = { Text(stringResource(R.string.start_balance_hint)) })
            OutlinedTextField(currency, { currency = it.uppercase().filter(Char::isLetter).take(3) }, label = { Text(stringResource(R.string.currency)) }, singleLine = true)
            if (a.id > 0 && canDelete) TextButton({ askDelete = true }) { Text(stringResource(R.string.delete_account), color = MaterialTheme.colorScheme.error) }
        }
    }, confirmButton = {
        TextButton({
            scope.launch {
                val n = a.copy(name = name.trim(), startCents = parseAmount(start) ?: 0, currency = currency.ifBlank { "EUR" })
                if (n.id == 0L) dao.add(n) else dao.update(n)
                close()
            }
        }, enabled = name.isNotBlank() && currency.length == 3) { Text(stringResource(R.string.save)) }
    }, dismissButton = { TextButton(close) { Text(stringResource(R.string.cancel)) } })
    if (askDelete) AlertDialog({ askDelete = false }, title = { Text(stringResource(R.string.delete_account_q, a.name)) },
        text = { Text(stringResource(R.string.delete_account_text)) },
        confirmButton = { TextButton({ scope.launch { dao.deleteAccountTxns(a.id); dao.deleteAccount(a.id); close() } }) { Text(stringResource(R.string.delete)) } },
        dismissButton = { TextButton({ askDelete = false }) { Text(stringResource(R.string.cancel)) } })
}

/** First start: one account and you're in. */
@Composable
fun FirstRun() {
    val ctx = LocalContext.current
    val dao = remember { AppDb.dao(ctx) }
    val scope = rememberCoroutineScope()
    var name by remember { mutableStateOf(ctx.getString(R.string.default_account)) }
    var start by remember { mutableStateOf("") }
    Column(Modifier.fillMaxSize().padding(24.dp), verticalArrangement = Arrangement.spacedBy(16.dp, Alignment.CenterVertically)) {
        CatBadge("savings", 0xFF2E7D5B, 72.dp)
        Text(stringResource(R.string.welcome), style = MaterialTheme.typography.headlineMedium)
        Text(stringResource(R.string.welcome_text), color = MaterialTheme.colorScheme.onSurfaceVariant)
        OutlinedTextField(name, { name = it }, Modifier.fillMaxWidth(), label = { Text(stringResource(R.string.account_name)) }, singleLine = true)
        OutlinedTextField(start, { start = it }, Modifier.fillMaxWidth(), label = { Text(stringResource(R.string.start_balance)) }, singleLine = true,
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal), suffix = { Text("€") })
        Button({ scope.launch { dao.add(Account(name = name.trim(), startCents = parseAmount(start) ?: 0)) } }, Modifier.fillMaxWidth(), enabled = name.isNotBlank()) {
            Text(stringResource(R.string.start))
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun CategoriesScreen(nav: Nav) {
    val ctx = LocalContext.current
    val dao = remember { AppDb.dao(ctx) }
    val cats by dao.categories().collectAsState(initial = emptyList())
    var editing by remember { mutableStateOf<Category?>(null) }
    Column(Modifier.verticalScroll(rememberScrollState())) {
        TopBar(stringResource(R.string.categories), nav)
        listOf(false to R.string.expenses, true to R.string.incomes).forEach { (income, title) ->
            Section(stringResource(title)) {
                cats.filter { it.income == income && it.parentId == null }.forEach { p ->
                    CatRow(p, ctx) { editing = p }
                    cats.filter { it.parentId == p.id }.forEach { c -> Row(Modifier.padding(start = 32.dp)) { CatRow(c, ctx) { editing = c } } }
                }
                SettingRow(Icons.Default.Add, stringResource(R.string.add_category), onClick = { editing = Category(income = income) })
            }
        }
        Text("", Modifier.padding(24.dp))
    }
    editing?.let { c ->
        val scope = rememberCoroutineScope()
        var name by remember(c) { mutableStateOf(c.label(ctx)) }
        var parent by remember(c) { mutableStateOf(c.parentId) }
        var icon by remember(c) { mutableStateOf(c.icon) }
        var color by remember(c) { mutableStateOf(c.color) }
        val close = { editing = null }
        AlertDialog(close, title = { Text(stringResource(if (c.id == 0L) R.string.add_category else R.string.edit_category)) }, text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                OutlinedTextField(name, { name = it }, label = { Text(stringResource(R.string.category_name)) }, singleLine = true)
                Text(stringResource(R.string.subcategory_of), style = MaterialTheme.typography.titleSmall)
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    FilterChip(parent == null, { parent = null }, { Text(stringResource(R.string.none)) })
                    cats.filter { it.income == c.income && it.parentId == null && it.id != c.id }.forEach { p ->
                        FilterChip(parent == p.id, { parent = p.id }, { Text(p.label(ctx)) })
                    }
                }
                FlowRow(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    ICON_NAMES.filter { it != "check" }.forEach { n ->
                        FilledTonalIconToggleButton(n == icon, { icon = n }) { Icon(iconFor(n), n) }
                    }
                }
                FlowRow(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    PALETTE.forEach { p ->
                        FilledIconToggleButton(p == color, { color = p },
                            colors = IconButtonDefaults.filledIconToggleButtonColors(containerColor = Color(p), checkedContainerColor = Color(p))) {
                            if (p == color) Icon(iconFor("check"), null, tint = Color.White)
                        }
                    }
                }
                if (c.id > 0) TextButton({ scope.launch { dao.clearCategory(c.id); dao.deleteCategory(c.id); close() } }) {
                    Text(stringResource(R.string.delete), color = MaterialTheme.colorScheme.error)
                }
            }
        }, confirmButton = {
            TextButton({
                scope.launch {
                    // A renamed built-in category keeps its own name from then on (not the translated one).
                    val keepKey = c.key != null && name == c.label(ctx)
                    val n = c.copy(name = name.trim(), key = if (keepKey) c.key else null, parentId = parent, icon = icon, color = color)
                    if (n.id == 0L) dao.add(n) else dao.update(n)
                    close()
                }
            }, enabled = name.isNotBlank()) { Text(stringResource(R.string.save)) }
        }, dismissButton = { TextButton(close) { Text(stringResource(R.string.cancel)) } })
    }
}

@Composable
private fun CatRow(c: Category, ctx: android.content.Context, onClick: () -> Unit) {
    Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
        CatBadge(c.icon, c.color, 36.dp)
        TextButton(onClick, Modifier.weight(1f)) { Text(c.label(ctx), Modifier.fillMaxWidth(), style = MaterialTheme.typography.bodyLarge, color = MaterialTheme.colorScheme.onSurface) }
    }
}
