package com.pocketsafe.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.CalendarMonth
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.pocketsafe.AppDb
import com.pocketsafe.Merchant
import com.pocketsafe.R
import com.pocketsafe.Txn
import com.pocketsafe.catcher.Notify
import com.pocketsafe.label
import com.pocketsafe.norm
import com.pocketsafe.parseAmount
import kotlinx.coroutines.launch
import java.time.Instant
import java.time.ZoneId
import java.time.ZoneOffset
import kotlin.math.abs

@Composable
fun TopBar(title: String, nav: Nav, actions: @Composable () -> Unit = {}) {
    Row(Modifier.fillMaxWidth().padding(4.dp), verticalAlignment = Alignment.CenterVertically) {
        IconButton({ nav.back() }) { Icon(Icons.AutoMirrored.Filled.ArrowBack, stringResource(R.string.back)) }
        Text(title, Modifier.weight(1f), style = MaterialTheme.typography.titleLarge)
        actions()
    }
}

/** Add or edit a transaction; also where a caught payment is checked before saving. */
@OptIn(ExperimentalLayoutApi::class, ExperimentalMaterial3Api::class)
@Composable
fun EditScreen(nav: Nav, s: Screen.Edit) {
    val ctx = LocalContext.current
    val dao = remember { AppDb.dao(ctx) }
    val scope = rememberCoroutineScope()
    val cats by dao.categories().collectAsState(initial = emptyList())
    val accounts by dao.accounts().collectAsState(initial = emptyList())
    var loaded by remember { mutableStateOf(s.id == 0L && s.caught == 0L) }
    var old by remember { mutableStateOf<Txn?>(null) }
    var income by remember { mutableStateOf(s.income) }
    var amount by remember { mutableStateOf("") }
    var title by remember { mutableStateOf("") }
    var note by remember { mutableStateOf("") }
    var cat by remember { mutableStateOf<Long?>(null) }
    var catPicked by remember { mutableStateOf(false) } // picked by hand: don't replace it with the shop's memory
    var account by remember { mutableLongStateOf(0L) }
    var day by remember { mutableLongStateOf(today()) }
    var planned by remember { mutableStateOf(false) }
    var excluded by remember { mutableStateOf(false) }
    var pickDate by remember { mutableStateOf(false) }
    var askDelete by remember { mutableStateOf(false) }
    val memory = remember { mutableStateOf(emptyMap<String, Long>()) }

    LaunchedEffect(Unit) {
        memory.value = dao.merchants().associate { it.name to it.categoryId }
        if (s.id > 0) dao.txn(s.id)?.let { t ->
            old = t; income = t.cents > 0; amount = "%d,%02d".format(abs(t.cents) / 100, abs(t.cents) % 100); title = t.title; note = t.note
            cat = t.categoryId; catPicked = true; account = t.accountId; day = t.date; planned = t.planned; excluded = t.excluded
        }
        if (s.caught > 0) dao.caughtOne(s.caught)?.let { c ->
            income = c.cents > 0; amount = "%d,%02d".format(abs(c.cents) / 100, abs(c.cents) % 100); title = c.merchant
            day = Instant.ofEpochMilli(c.time).atZone(ZoneId.systemDefault()).toLocalDate().toEpochDay()
            cat = com.pocketsafe.suggestCategory(dao, c.merchant, c.merchant, c.cents)
        }
        loaded = true
    }
    LaunchedEffect(accounts) { if (account == 0L) account = accounts.firstOrNull()?.id ?: 0 }
    if (!loaded) return

    val cents = parseAmount(amount)?.let { abs(it) * if (income) 1 else -1 }
    Column(Modifier.verticalScroll(rememberScrollState())) {
        TopBar(stringResource(if (s.id > 0) R.string.edit_txn else R.string.new_txn), nav) {
            if (s.id > 0) IconButton({ askDelete = true }) { Icon(Icons.Default.Delete, stringResource(R.string.delete)) }
        }
        Column(Modifier.padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                FilterChip(!income, { income = false }, { Text(stringResource(R.string.expense)) })
                FilterChip(income, { income = true }, { Text(stringResource(R.string.income)) })
            }
            OutlinedTextField(amount, { amount = it.filter { c -> c.isDigit() || c == ',' || c == '.' } }, Modifier.fillMaxWidth(),
                label = { Text(stringResource(R.string.amount)) }, singleLine = true, textStyle = MaterialTheme.typography.headlineSmall,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal), suffix = { Text("€") })
            OutlinedTextField(title, { v ->
                title = v
                if (!catPicked) memory.value[norm(v)]?.let { cat = it }
            }, Modifier.fillMaxWidth(), label = { Text(stringResource(R.string.title_hint)) }, singleLine = true)
            Text(stringResource(R.string.category), style = MaterialTheme.typography.titleSmall)
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                cats.filter { it.income == income }.forEach { c ->
                    FilterChip(cat == c.id, { cat = c.id; catPicked = true }, { Text(c.label(ctx)) },
                        leadingIcon = { Icon(iconFor(c.icon), null, Modifier.size(18.dp), tint = androidx.compose.ui.graphics.Color(c.color)) })
                }
            }
            if (accounts.size > 1) {
                Text(stringResource(R.string.account), style = MaterialTheme.typography.titleSmall)
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    accounts.forEach { a -> FilterChip(account == a.id, { account = a.id }, { Text(a.name) }) }
                }
            }
            OutlinedButton({ pickDate = true }) { Icon(Icons.Default.CalendarMonth, null); Spacer(Modifier.size(8.dp)); Text(dayText(day)) }
            OutlinedTextField(note, { note = it }, Modifier.fillMaxWidth(), label = { Text(stringResource(R.string.note)) })
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(stringResource(R.string.planned), Modifier.weight(1f)); Switch(planned, { planned = it })
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(stringResource(R.string.excluded), Modifier.weight(1f)); Switch(excluded, { excluded = it })
            }
            Button({
                scope.launch {
                    val a = accounts.firstOrNull { it.id == account } ?: return@launch
                    val t = (old ?: Txn(accountId = a.id, cents = 0, date = day, title = "", source = if (s.caught > 0) "notif" else "manual"))
                        .copy(accountId = a.id, cents = cents!!, currency = a.currency, date = day, title = title.trim(), note = note.trim(),
                            categoryId = cat, planned = planned, excluded = excluded)
                    if (t.id > 0) dao.update(t) else dao.add(t)
                    if (cat != null && title.isNotBlank()) dao.remember(Merchant(norm(title), cat!!))
                    if (s.caught > 0) { dao.setCaught(s.caught, "added"); Notify.cancel(ctx, s.caught) }
                    nav.back()
                }
            }, Modifier.fillMaxWidth().padding(bottom = 24.dp), enabled = cents != null && cents != 0L && title.isNotBlank()) {
                Text(stringResource(R.string.save))
            }
        }
    }
    if (pickDate) {
        val st = rememberDatePickerState(initialSelectedDateMillis = day * 86_400_000L)
        DatePickerDialog({ pickDate = false }, confirmButton = {
            TextButton({ st.selectedDateMillis?.let { day = Instant.ofEpochMilli(it).atZone(ZoneOffset.UTC).toLocalDate().toEpochDay() }; pickDate = false }) { Text(stringResource(R.string.ok)) }
        }) { DatePicker(st) }
    }
    if (askDelete) AlertDialog({ askDelete = false }, title = { Text(stringResource(R.string.delete_txn_q)) },
        confirmButton = { TextButton({ scope.launch { dao.deleteTxns(listOf(s.id)); nav.back() } }) { Text(stringResource(R.string.delete)) } },
        dismissButton = { TextButton({ askDelete = false }) { Text(stringResource(R.string.cancel)) } })
}
