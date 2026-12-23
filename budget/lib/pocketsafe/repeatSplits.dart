// PocketSafe: splits that repeat every month (rent, internet). Saved from the splitter with "Repeat every month";
// on the first app open on or after that day each month the expense and everyone's share are added again.
// Setting psRepeatSplits = [{id,title,total,shares:{name:cents},paidBy,walletPk,categoryPk,subcategoryPk,day,last}].
import 'package:budget/database/tables.dart';
import 'package:budget/pocketsafe/analysisPages.dart' show psMoney;
import 'package:budget/pocketsafe/features.dart';
import 'package:budget/pocketsafe/splitLoans.dart';
import 'package:budget/pocketsafe/splitModel.dart' show me;
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:drift/drift.dart' show Value;
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:budget/pocketsafe/psForm.dart';
import 'package:uuid/uuid.dart';

List<Map<String, dynamic>> repeatSplits() =>
    [for (final x in (appStateSettings["psRepeatSplits"] ?? []) as List) Map<String, dynamic>.from(x)];
Future _save(List<Map<String, dynamic>> l) => updateSettings("psRepeatSplits", l, updateGlobalState: false);
String _month(DateTime d) => "${d.year}-${d.month}";

Future addRepeatSplit(Map<String, dynamic> t) async =>
    _save([...repeatSplits(), {...t, "id": Uuid().v4(), "day": DateTime.now().day, "last": _month(DateTime.now())}]);

Future _run(Map<String, dynamic> t) async {
  final shares = Map<String, int>.from(t["shares"]);
  final String title = t["title"];
  if (t["paidBy"] == me) {
    await database.createOrUpdateTransaction(
      insert: true,
      Transaction(
        transactionPk: "-1",
        name: title,
        amount: -(t["total"] as int) / 100,
        note: "",
        categoryFk: t["categoryPk"],
        subCategoryFk: t["subcategoryPk"],
        walletFk: t["walletPk"],
        dateCreated: DateTime.now(),
        income: false,
        paid: true,
        skipPaid: false,
      ),
    );
    for (final e in shares.entries)
      if (e.key != me) await addToSplitLoan(e.key, e.value, theyOweMe: true, walletPk: t["walletPk"], title: title);
  } else {
    await addToSplitLoan(t["paidBy"], shares[me] ?? 0, theyOweMe: false, title: title);
  }
}

/// Runs the splits due this month (called a few seconds after the app opens).
Future runRepeatSplits() async {
  if (!psOn("repeatingSplits")) return;
  final now = DateTime.now();
  final l = repeatSplits();
  bool changed = false;
  for (final t in l) {
    if (t["last"] == _month(now) || now.day < (t["day"] as int).clamp(1, DateTime(now.year, now.month + 1, 0).day)) continue;
    t["last"] = _month(now); // first, so a failure doesn't add it twice
    await _save(l);
    changed = true;
    await _run(t);
  }
  if (changed) print("PocketSafe: repeating splits added");
}

class RepeatSplitsPage extends StatefulWidget {
  const RepeatSplitsPage({super.key});
  @override
  State<RepeatSplitsPage> createState() => _RepeatSplitsPageState();
}

/// Pure: [shares] (cents) scaled to a new [total]; rounding is fixed on the first share so they add up.
Map<String, int> scaleShares(Map<String, int> shares, int total) {
  final old = shares.values.fold<int>(0, (a, b) => a + b);
  if (old == 0 || shares.isEmpty) return shares;
  final out = {for (final e in shares.entries) e.key: (e.value * total / old).round()};
  final diff = total - out.values.fold<int>(0, (a, b) => a + b);
  out[out.keys.first] = out[out.keys.first]! + diff;
  return out;
}

class _RepeatSplitsPageState extends State<RepeatSplitsPage> {
  Future _edit(Map<String, dynamic> t) async {
    final v = await psForm(context,
        title: "ps-repeat-edit".tr(),
        onDelete: () async {
          await _save(repeatSplits()..removeWhere((x) => x["id"] == t["id"]));
          if (mounted) setState(() {});
        },
        fields: [
          PsField.text("title", "ps-repeat-title".tr(), initial: t["title"], icon: Icons.title_rounded, required: true),
          PsField.money("total", "ps-repeat-total".tr(), initial: (t["total"] as int) / 100, icon: Icons.euro_rounded, required: true),
          PsField.number("day", "ps-repeat-day".tr(), initial: (t["day"] as int).toDouble(), icon: Icons.event_repeat_rounded, required: true),
        ]);
    if (v == null) return;
    final int total = ((v["total"] as num) * 100).round();
    final int day = (v["day"] as num).round().clamp(1, 31);
    await _save([
      for (final x in repeatSplits())
        if (x["id"] != t["id"])
          x
        else
          {...x, "title": (v["title"] as String).trim(), "total": total, "day": day, "shares": scaleShares(Map<String, int>.from(x["shares"]), total)}
    ]);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l = repeatSplits();
    return PageFramework(
      title: "ps-f-repeatingSplits".tr(),
      dragDownToDismiss: true,
      horizontalPaddingConstrained: true,
      listWidgets: [
        Padding(padding: const EdgeInsetsDirectional.all(18), child: TextFont(text: "ps-repeat-intro".tr(), fontSize: 15, maxLines: 5)),
        for (final t in l)
          ListTile(
            leading: Icon(Icons.repeat_rounded),
            onTap: () => _edit(t),
            title: Text(t["title"]),
            subtitle: Text("ps-repeat-when".tr(namedArgs: {
              "day": "${t["day"]}",
              "who": Map<String, dynamic>.from(t["shares"]).keys.map((k) => k == me ? "ps-me".tr() : k).join(", "),
            })),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(psMoney(context, (t["total"] as int) / 100), style: TextStyle(fontWeight: FontWeight.bold)),
              IconButton(icon: Icon(Icons.edit_rounded), tooltip: "edit".tr(), onPressed: () => _edit(t)),
            ]),
          ),
      ],
    );
  }
}
