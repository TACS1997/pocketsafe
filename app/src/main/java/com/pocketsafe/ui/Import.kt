package com.pocketsafe.ui

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.FileOpen
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.Button
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.pocketsafe.AppDb
import com.pocketsafe.BankMapping
import com.pocketsafe.Category
import com.pocketsafe.R
import com.pocketsafe.Txn
import com.pocketsafe.formatMoney
import com.pocketsafe.imports.Loaded
import com.pocketsafe.imports.Mapping
import com.pocketsafe.imports.Row as SRow
import com.pocketsafe.imports.Statement
import com.pocketsafe.imports.applyMapping
import com.pocketsafe.imports.findDuplicates
import com.pocketsafe.imports.importKeys
import com.pocketsafe.imports.load
import com.pocketsafe.imports.signature
import com.pocketsafe.label
import com.pocketsafe.merchantOf
import com.pocketsafe.suggestCategory
import kotlinx.coroutines.launch

private sealed interface Step {
    data object Pick : Step
    data object Reading : Step
    data class Teach(val table: List<List<String>>, val guess: Mapping?) : Step
    data class Preview(val st: Statement) : Step
    data class Error(val msg: Int) : Step
}

@Composable
fun ImportScreen(nav: Nav) {
    val ctx = LocalContext.current
    val scope = rememberCoroutineScope()
    var step by remember { mutableStateOf<Step>(Step.Pick) }
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri == null) return@rememberLauncherForActivityResult
        step = Step.Reading
        scope.launch {
            step = when (val l = load(ctx, uri)) {
                is Loaded.Ready -> if (l.statement.rows.isEmpty()) Step.Error(R.string.import_empty) else Step.Preview(l.statement)
                is Loaded.Teach -> Step.Teach(l.table, l.guess)
                Loaded.UnknownPdf -> Step.Error(R.string.import_unknown_pdf)
                Loaded.Unreadable -> Step.Error(R.string.import_unreadable)
            }
        }
    }
    val pick = { picker.launch(arrayOf("application/pdf", "text/*", "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", "application/octet-stream")) }
    Column(Modifier.fillMaxSize()) {
        TopBar(stringResource(R.string.import_statement), nav)
        when (val s = step) {
            Step.Pick -> Column(Modifier.padding(20.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
                Text(stringResource(R.string.import_intro))
                Text(stringResource(R.string.import_banks), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                Button(pick, Modifier.fillMaxWidth()) { Icon(Icons.Default.FileOpen, null); Text("  " + stringResource(R.string.import_pick)) }
            }
            Step.Reading -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
            is Step.Error -> Column(Modifier.padding(20.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
                Text(stringResource(s.msg))
                OutlinedButton(pick) { Text(stringResource(R.string.import_pick)) }
            }
            is Step.Teach -> Teach(s.table, s.guess) { m ->
                scope.launch {
                    AppDb.dao(ctx).save(BankMapping(signature(s.table[m.headerRow]), m.json()))
                    step = Step.Preview(Statement("", applyMapping(s.table, m), checked = false))
                }
            }
            is Step.Preview -> Preview(s.st) { n -> Notice.show(ctx.resources.getQuantityString(R.plurals.import_done, n, n)); nav.back() }
        }
    }
}

/** "Which column is which?": the user picks the header row and the columns once; it's remembered for that bank's layout. */
@Composable
private fun Teach(table: List<List<String>>, guess: Mapping?, done: (Mapping) -> Unit) {
    var header by remember { mutableIntStateOf(guess?.headerRow ?: 0) }
    var date by remember { mutableIntStateOf(guess?.dateCol ?: -1) }
    var desc by remember { mutableIntStateOf(guess?.descCol ?: -1) }
    var amount by remember { mutableIntStateOf(guess?.amountCol ?: -1) }
    var debit by remember { mutableIntStateOf(guess?.debitCol ?: -1) }
    var credit by remember { mutableIntStateOf(guess?.creditCol ?: -1) }
    var split by remember { mutableStateOf(guess != null && guess.amountCol < 0) }
    var dayFirst by remember { mutableStateOf(guess?.dayFirst ?: true) }
    val cols = table.getOrElse(header) { emptyList() }
    val m = Mapping(header, date, desc, if (split) -1 else amount, if (split) debit else -1, if (split) credit else -1, dayFirst)
    val ok = date >= 0 && desc >= 0 && (if (split) debit >= 0 || credit >= 0 else amount >= 0)
    val sample = if (ok) applyMapping(table, m).take(4) else emptyList()
    Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Text(stringResource(R.string.teach_intro))
        Text(stringResource(R.string.teach_header), style = MaterialTheme.typography.titleSmall)
        Column(Modifier.horizontalScroll(rememberScrollState())) {
            table.take(12).forEachIndexed { i, r ->
                Text(r.joinToString(" | "), Modifier.clickable { header = i }.padding(vertical = 3.dp), maxLines = 1,
                    color = if (i == header) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant,
                    style = MaterialTheme.typography.bodySmall)
            }
        }
        ColPick(R.string.col_date, cols, date) { date = it }
        ColPick(R.string.col_desc, cols, desc) { desc = it }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            FilterChip(!split, { split = false }, { Text(stringResource(R.string.col_one_amount)) })
            FilterChip(split, { split = true }, { Text(stringResource(R.string.col_two_amounts)) })
        }
        if (split) { ColPick(R.string.col_debit, cols, debit) { debit = it }; ColPick(R.string.col_credit, cols, credit) { credit = it } }
        else ColPick(R.string.col_amount, cols, amount) { amount = it }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            FilterChip(dayFirst, { dayFirst = true }, { Text("31/12") })
            FilterChip(!dayFirst, { dayFirst = false }, { Text("12/31") })
        }
        if (ok) {
            Text(stringResource(R.string.teach_sample), style = MaterialTheme.typography.titleSmall)
            sample.forEach { r -> Text("${dayText(r.date)}  ${r.description.take(30)}  ${formatMoney(r.cents, "EUR")}", style = MaterialTheme.typography.bodySmall) }
        }
        Button({ done(m) }, Modifier.fillMaxWidth().padding(bottom = 24.dp), enabled = ok && sample.isNotEmpty()) { Text(stringResource(R.string.teach_use)) }
    }
}

@Composable
private fun ColPick(label: Int, cols: List<String>, value: Int, set: (Int) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Box {
        OutlinedButton({ open = true }, Modifier.fillMaxWidth()) {
            Text(stringResource(label) + ": " + (cols.getOrNull(value)?.ifBlank { "#${value + 1}" } ?: "—"), maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        DropdownMenu(open, { open = false }) {
            cols.forEachIndexed { i, c -> DropdownMenuItem({ Text(c.ifBlank { "#${i + 1}" }) }, { set(i); open = false }) }
        }
    }
}

/** Every row with a checkbox; rows already in the app start unticked. Categories are guessed from the shop. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun Preview(st: Statement, done: (Int) -> Unit) {
    val ctx = LocalContext.current
    val dao = remember { AppDb.dao(ctx) }
    val scope = rememberCoroutineScope()
    val accounts by dao.accounts().collectAsState(initial = emptyList())
    val cats by dao.categories().collectAsState(initial = emptyList())
    var account by remember { mutableLongStateOf(0L) }
    var dupes by remember { mutableStateOf<Set<Int>?>(null) }
    var keep by remember { mutableStateOf(setOf<Int>()) }
    var guesses by remember { mutableStateOf(emptyMap<Int, Long?>()) }
    LaunchedEffect(accounts) { if (account == 0L) account = accounts.firstOrNull()?.id ?: 0 }
    LaunchedEffect(account) {
        if (account == 0L) return@LaunchedEffect
        val from = st.rows.minOf { it.date } - 3; val to = st.rows.maxOf { it.date } + 3
        val d = findDuplicates(importKeys(account, st.rows), st.rows, dao.txnsBetween(account, from, to))
        dupes = d; keep = st.rows.indices.toSet() - d
        guesses = st.rows.withIndex().associate { (i, r) -> i to suggestCategory(dao, merchantOf(r.description), r.description, r.cents) }
    }
    val d = dupes
    Column(Modifier.fillMaxSize()) {
        Column(Modifier.padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            if (st.bank.isNotEmpty()) Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(if (st.checked) Icons.Default.CheckCircle else Icons.Default.Warning, null,
                    tint = if (st.checked) MaterialTheme.moneyIn else MaterialTheme.colorScheme.error)
                Text("  " + stringResource(if (st.checked) R.string.import_checked else R.string.import_not_checked, st.bank), style = MaterialTheme.typography.bodyMedium)
            }
            if (accounts.size > 1) FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(stringResource(R.string.import_into), Modifier.align(Alignment.CenterVertically))
                accounts.forEach { a -> FilterChip(account == a.id, { account = a.id }, { Text(a.name) }) }
            }
            if (d != null) Text(stringResource(R.string.import_summary, st.rows.size - d.size, d.size), style = MaterialTheme.typography.titleSmall)
        }
        LazyColumn(Modifier.weight(1f), contentPadding = PaddingValues(vertical = 8.dp)) {
            itemsIndexed(st.rows) { i, r -> PreviewRow(r, i in keep, d?.contains(i) == true, cats.firstOrNull { it.id == guesses[i] }) {
                keep = if (i in keep) keep - i else keep + i
            } }
        }
        Button({
            scope.launch {
                val a = accounts.first { it.id == account }
                val keys = importKeys(account, st.rows)
                // First statement into an empty account: start from the statement's opening balance, so the balance matches the bank.
                if (st.opening != null && a.startCents == 0L && dao.txnCount(account) == 0) dao.update(a.copy(startCents = st.opening))
                dao.addAll(keep.sorted().map { i -> val r = st.rows[i]
                    Txn(accountId = account, cents = r.cents, currency = a.currency, date = r.date, title = merchantOf(r.description),
                        note = r.description, categoryId = guesses[i], source = "import", importKey = keys[i]) })
                done(keep.size)
            }
        }, Modifier.fillMaxWidth().padding(16.dp), enabled = d != null && keep.isNotEmpty()) {
            Text(pluralStringResource(R.plurals.import_save, keep.size, keep.size))
        }
    }
}

@Composable
private fun PreviewRow(r: SRow, on: Boolean, dup: Boolean, cat: Category?, toggle: () -> Unit) {
    val ctx = LocalContext.current
    Row(Modifier.fillMaxWidth().clickable(onClick = toggle).padding(horizontal = 8.dp, vertical = 2.dp), verticalAlignment = Alignment.CenterVertically) {
        Checkbox(on, { toggle() })
        Column(Modifier.weight(1f)) {
            Text(merchantOf(r.description), maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(listOfNotNull(dayText(r.date), cat?.label(ctx), if (dup) stringResource(R.string.dup_label) else null).joinToString(" · "),
                style = MaterialTheme.typography.bodySmall, color = if (dup) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurfaceVariant)
        }
        Text(formatMoney(r.cents, "EUR"), Modifier.width(96.dp), color = if (r.cents > 0) MaterialTheme.moneyIn else MaterialTheme.colorScheme.onSurface,
            textAlign = androidx.compose.ui.text.style.TextAlign.End)
    }
}
