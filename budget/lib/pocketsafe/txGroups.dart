// PocketSafe: linked groups of transactions (a purchase + its card fees). The lines stay as they are, so totals,
// budgets and bank-statement matching don't change; lists show the group as one row: the biggest line's title and
// category, the group's total. Tapping it lists the parts. Setting psTxGroups: {groupId: [transactionPk, ...]}.
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/pages/addTransactionPage.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/openSnackbar.dart';
import 'package:budget/widgets/globalSnackbar.dart';
import 'package:budget/widgets/openPopup.dart' show RoutesToPopAfterDelete;
import 'package:budget/widgets/settingsContainers.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:budget/widgets/transactionEntry/transactionEntry.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

Map<String, List<String>> psTxGroups() =>
    {for (final e in Map<String, dynamic>.from(appStateSettings["psTxGroups"] ?? {}).entries) e.key: List<String>.from(e.value)};

Future _save(Map<String, List<String>> g) => updateSettings("psTxGroups", g, updateGlobalState: true);

/// Groups [pks] together; any groups they were already in join this one.
Future psGroupTransactions(List<String> pks) async {
  if (pks.length < 2) return;
  final g = psTxGroups();
  final members = {...pks};
  for (final id in g.keys.toList()) {
    if (g[id]!.any(members.contains)) members.addAll(g.remove(id)!);
  }
  g[DateTime.now().microsecondsSinceEpoch.toString()] = members.toList();
  await _save(g);
  openSnackbar(SnackbarMessage(title: "ps-group-done".tr(namedArgs: {"n": members.length.toString()}), icon: Icons.link_rounded));
}

Future psUngroup(String groupId) async => _save(psTxGroups()..remove(groupId));

/// Pure part, tested: which listed rows a group collapses into. Returns {lead pk: (groupId, member pks listed)}
/// and the set of pks to hide. The lead is the member with the biggest amount (either sign).
(Map<String, (String, List<String>)>, Set<String>) psGroupLayout(Map<String, List<String>> groups, Map<String, double> listed) {
  final leads = <String, (String, List<String>)>{};
  final hide = <String>{};
  for (final e in groups.entries) {
    final here = e.value.where(listed.containsKey).toList();
    if (here.length < 2) continue;
    here.sort((a, b) => listed[b]!.abs().compareTo(listed[a]!.abs()));
    leads[here.first] = (e.key, here);
    hide.addAll(here.skip(1));
  }
  return (leads, hide);
}

/// The list as it should show: grouped members hidden, each lead carrying its group's total.
/// shortcut: sums the raw amounts, so a group mixing account currencies shows a wrong total; convert if that ever happens.
(List<TransactionWithCategory>, Map<String, String>) psCollapseGroups(List<TransactionWithCategory> data) {
  final groups = psTxGroups();
  if (groups.isEmpty) return (data, {});
  // Only plain lines: an upcoming/subscription row has pay buttons that would save the display copy.
  final (leads, hide) = psGroupLayout(groups, {for (final t in data) if (t.transaction.type == null) t.transaction.transactionPk: t.transaction.amount});
  if (leads.isEmpty) return (data, {});
  final amount = {for (final t in data) t.transaction.transactionPk: t.transaction.amount};
  final out = <TransactionWithCategory>[];
  final groupOf = <String, String>{};
  for (final t in data) {
    final pk = t.transaction.transactionPk;
    if (hide.contains(pk)) continue;
    final lead = leads[pk];
    if (lead == null) {
      out.add(t);
      continue;
    }
    groupOf[pk] = lead.$1;
    final total = lead.$2.fold<double>(0, (s, m) => s + amount[m]!);
    out.add(TransactionWithCategory(
      category: t.category,
      transaction: t.transaction.copyWith(amount: total, name: "${t.transaction.name.trim().isEmpty ? t.category.name : t.transaction.name} (+${lead.$2.length - 1})"),
      wallet: t.wallet,
      budget: t.budget,
      objective: t.objective,
      subCategory: t.subCategory,
      objectiveLoan: t.objectiveLoan,
    ));
  }
  return (out, groupOf);
}

/// A group's parts: each opens as usual; "Ungroup" splits them back into separate rows.
class TxGroupPage extends StatelessWidget {
  const TxGroupPage({required this.groupId, super.key});
  final String groupId;

  @override
  Widget build(BuildContext context) {
    final pks = psTxGroups()[groupId] ?? [];
    return PageFramework(
      title: "ps-group-title".tr(),
      dragDownToDismiss: true,
      horizontalPaddingConstrained: true,
      listWidgets: [
        FutureBuilder<List<Transaction?>>(
          future: Future.wait(pks.map((pk) => database.getTransactionFromPk(pk).then<Transaction?>((t) => t, onError: (_) => null))),
          builder: (context, snap) {
            final parts = (snap.data ?? []).whereType<Transaction>().toList()..sort((a, b) => b.amount.abs().compareTo(a.amount.abs()));
            final total = parts.fold<double>(0, (s, t) => s + t.amount);
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsetsDirectional.symmetric(horizontal: 18, vertical: 8),
                child: TextFont(text: "ps-group-total".tr(namedArgs: {"amount": convertToMoney(Provider.of<AllWallets>(context), total)}), fontSize: 18, fontWeight: FontWeight.bold),
              ),
              for (final t in parts)
                FutureBuilder<TransactionCategory>(
                  future: database.getCategoryInstance(t.categoryFk),
                  builder: (context, c) => c.data == null
                      ? SizedBox(height: 60)
                      : TransactionEntry(
                          transaction: t,
                          category: c.data,
                          openPage: AddTransactionPage(transaction: t, routesToPopAfterDelete: RoutesToPopAfterDelete.One),
                          listID: "psTxGroup",
                          allowSelect: false,
                        ),
                ),
              SizedBox(height: 12),
              SettingsContainer(
                title: "ps-group-ungroup".tr(),
                icon: Icons.link_off_rounded,
                onTap: () async {
                  await psUngroup(groupId);
                  if (context.mounted) Navigator.of(context).pop();
                },
              ),
            ]);
          },
        ),
      ],
    );
  }
}
