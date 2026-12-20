package com.pocketsafe.ui

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.pocketsafe.AppDb
import com.pocketsafe.Category
import com.pocketsafe.R
import com.pocketsafe.Txn
import com.pocketsafe.formatMoney
import com.pocketsafe.label
import com.pocketsafe.norm
import kotlinx.coroutines.launch

@OptIn(ExperimentalFoundationApi::class)
@Composable
fun TxnRow(t: Txn, cat: Category?, selected: Boolean = false, onLongClick: (() -> Unit)? = null, onClick: () -> Unit) {
    val ctx = LocalContext.current
    Row(Modifier.fillMaxWidth().combinedClickable(onClick = onClick, onLongClick = onLongClick)
        .padding(horizontal = 16.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
        if (selected) CatBadge("check", 0xFF2E7D5B) else CatBadge(cat?.icon ?: "category", cat?.color ?: 0xFF9E9E9E)
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            Text(t.title, maxLines = 1, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.bodyLarge)
            Text(listOfNotNull(cat?.label(ctx), dayText(t.date), if (t.planned) stringResource(R.string.planned_short) else null).joinToString(" · "),
                style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1)
        }
        Text(formatMoney(t.cents, t.currency), color = if (t.cents > 0) MaterialTheme.moneyIn else Color.Unspecified,
            textDecoration = if (t.excluded) TextDecoration.LineThrough else null)
    }
}

@Composable
fun TxnsScreen(nav: Nav) {
    val ctx = LocalContext.current
    val dao = remember { AppDb.dao(ctx) }
    val scope = rememberCoroutineScope()
    val txns by dao.txns().collectAsState(initial = emptyList())
    val cats by dao.categories().collectAsState(initial = emptyList())
    var q by remember { mutableStateOf("") }
    var selected by remember { mutableStateOf(setOf<Long>()) }
    var askDelete by remember { mutableStateOf(false) }
    val shown = remember(txns, cats, q) {
        if (q.isBlank()) txns else {
            val n = norm(q)
            txns.filter { t -> norm(t.title).contains(n) || norm(t.note).contains(n) || cats.firstOrNull { it.id == t.categoryId }?.let { norm(it.label(ctx)).contains(n) } == true }
        }
    }
    Column {
        if (selected.isEmpty()) OutlinedTextField(q, { q = it }, Modifier.fillMaxWidth().padding(16.dp), singleLine = true,
            placeholder = { Text(stringResource(R.string.search)) }, leadingIcon = { Icon(Icons.Default.Search, null) },
            shape = MaterialTheme.shapes.large)
        else Row(Modifier.fillMaxWidth().padding(8.dp), verticalAlignment = Alignment.CenterVertically) {
            IconButton({ selected = emptySet() }) { Icon(Icons.Default.Close, stringResource(R.string.cancel)) }
            Text(pluralStringResource(R.plurals.selected_n, selected.size, selected.size), Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
            IconButton({ askDelete = true }) { Icon(Icons.Default.Delete, stringResource(R.string.delete)) }
        }
        LazyColumn(contentPadding = PaddingValues(bottom = 96.dp)) {
            val byDay = shown.groupBy { it.date }
            byDay.forEach { (day, list) ->
                item(key = "d$day") { Text(dayText(day), Modifier.padding(start = 20.dp, top = 12.dp, bottom = 2.dp), style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.primary) }
                items(list, key = { it.id }) { t ->
                    val toggle = { selected = if (t.id in selected) selected - t.id else selected + t.id }
                    TxnRow(t, cats.firstOrNull { it.id == t.categoryId }, t.id in selected, onLongClick = toggle) {
                        if (selected.isNotEmpty()) toggle() else nav.go(Screen.Edit(t.id))
                    }
                }
            }
            if (shown.isEmpty()) item { Text(stringResource(if (q.isBlank()) R.string.no_txns else R.string.nothing_found), Modifier.padding(20.dp), color = MaterialTheme.colorScheme.onSurfaceVariant) }
        }
    }
    if (askDelete) AlertDialog({ askDelete = false },
        title = { Text(pluralStringResource(R.plurals.delete_n, selected.size, selected.size)) },
        confirmButton = { TextButton({ scope.launch { dao.deleteTxns(selected.toList()); selected = emptySet(); askDelete = false } }) { Text(stringResource(R.string.delete)) } },
        dismissButton = { TextButton({ askDelete = false }) { Text(stringResource(R.string.cancel)) } })
}
