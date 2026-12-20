package com.pocketsafe.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.FileUpload
import androidx.compose.material.icons.filled.NotificationsActive
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.core.app.NotificationManagerCompat
import com.pocketsafe.Account
import com.pocketsafe.AppDb
import com.pocketsafe.Caught
import com.pocketsafe.R
import com.pocketsafe.Txn
import com.pocketsafe.catcher.Notify
import com.pocketsafe.formatMoney
import kotlinx.coroutines.launch

/** Balance of each account: its starting balance plus everything paid (planned ones don't count yet). */
fun balances(accounts: List<Account>, txns: List<Txn>): Map<Long, Long> {
    val sums = txns.filter { !it.planned }.groupBy { it.accountId }.mapValues { (_, l) -> l.sumOf { it.cents } }
    return accounts.associate { it.id to it.startCents + (sums[it.id] ?: 0) }
}

@Composable
fun HomeScreen(nav: Nav) {
    val ctx = LocalContext.current
    val dao = remember { AppDb.dao(ctx) }
    val accounts by dao.accounts().collectAsState(initial = emptyList())
    val txns by dao.txns().collectAsState(initial = emptyList())
    val caught by dao.caught().collectAsState(initial = emptyList())
    val cats by dao.categories().collectAsState(initial = emptyList())
    val bal = balances(accounts, txns)
    val catching = remember { NotificationManagerCompat.getEnabledListenerPackages(ctx).contains(ctx.packageName) }
    LazyColumn(Modifier.fillMaxWidth(), contentPadding = androidx.compose.foundation.layout.PaddingValues(bottom = 96.dp)) {
        item {
            Card(Modifier.fillMaxWidth().padding(16.dp), shape = MaterialTheme.shapes.large,
                colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.primaryContainer)) {
                Column(Modifier.padding(20.dp)) {
                    Text(stringResource(R.string.total_balance), style = MaterialTheme.typography.titleSmall)
                    // One total per currency; converting to € comes with exchange rates (0.4).
                    accounts.groupBy { it.currency }.forEach { (cur, list) ->
                        Text(formatMoney(list.sumOf { bal[it.id] ?: 0 }, cur), style = MaterialTheme.typography.displaySmall, fontWeight = FontWeight.SemiBold)
                    }
                    if (accounts.size > 1) accounts.forEach { a ->
                        Row(Modifier.fillMaxWidth().padding(top = 4.dp)) {
                            Text(a.name, Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium)
                            Text(formatMoney(bal[a.id] ?: 0, a.currency), style = MaterialTheme.typography.bodyMedium)
                        }
                    }
                }
            }
        }
        if (caught.isNotEmpty()) item { CaughtCard(nav, caught) }
        item {
            Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                FilledTonalButton({ nav.go(Screen.Import) }, Modifier.weight(1f)) {
                    Icon(Icons.Default.FileUpload, null); Spacer(Modifier.padding(4.dp)); Text(stringResource(R.string.import_statement))
                }
                if (!catching) OutlinedButton({ nav.go(Screen.Catching) }, Modifier.weight(1f)) {
                    Icon(Icons.Default.NotificationsActive, null); Spacer(Modifier.padding(4.dp)); Text(stringResource(R.string.catch_short))
                }
            }
        }
        item { Text(stringResource(R.string.recent), Modifier.padding(start = 20.dp, top = 20.dp, bottom = 4.dp), style = MaterialTheme.typography.titleMedium) }
        if (txns.isEmpty()) item { Text(stringResource(R.string.no_txns), Modifier.padding(20.dp), color = MaterialTheme.colorScheme.onSurfaceVariant) }
        items(txns.take(15), key = { it.id }) { t -> TxnRow(t, cats.firstOrNull { it.id == t.categoryId }) { nav.go(Screen.Edit(t.id)) } }
    }
}

@Composable
private fun CaughtCard(nav: Nav, caught: List<Caught>) {
    val ctx = LocalContext.current
    val scope = rememberCoroutineScope()
    val dao = remember { AppDb.dao(ctx) }
    Section(stringResource(R.string.caught_title)) {
        caught.forEach { c ->
            Row(Modifier.fillMaxWidth().clickable { nav.go(Screen.Edit(caught = c.id)) }.padding(start = 16.dp, end = 4.dp, top = 8.dp, bottom = 8.dp),
                verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Text(c.merchant, style = MaterialTheme.typography.bodyLarge)
                    Text(formatMoney(c.cents, "EUR"), color = if (c.cents > 0) MaterialTheme.moneyIn else MaterialTheme.colorScheme.onSurfaceVariant)
                }
                TextButton({ scope.launch { dao.setCaught(c.id, "ignored"); Notify.cancel(ctx, c.id) } }) { Text(stringResource(R.string.ignore)) }
                FilledTonalButton({ scope.launch { Notify.add(ctx, c.id); Notify.cancel(ctx, c.id) } }) { Text(stringResource(R.string.add)) }
            }
        }
        Spacer(Modifier.height(4.dp))
    }
}
