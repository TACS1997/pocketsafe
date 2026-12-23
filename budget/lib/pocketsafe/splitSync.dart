// PocketSafe: split lines on loans, and syncing splits with my People.
// Settings: psSplitLines = {loanPk: [{id, title, cents, date, by}]} (each split that changed the loan),
// psSplitSync = {personId: true|false} (asked once: share this person's split loans with them?).
// A shared loan keeps its lines in shares/{id}.lines, so both phones show the same list.
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart' show convertToMoney;
import 'package:budget/pages/objectivesListPage.dart' show getIsDifferenceOnlyLoan;
import 'package:budget/pocketsafe/people.dart';
import 'package:budget/pocketsafe/sharing.dart';
import 'package:budget/pocketsafe/sharingPage.dart' show runShareJob;
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:cloud_firestore/cloud_firestore.dart' hide Transaction;
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

List<Map<String, dynamic>> splitLines(String loanPk) => [
      for (final l in ((appStateSettings["psSplitLines"] ?? {}) as Map)[loanPk] ?? []) Map<String, dynamic>.from(l)
    ];

Future _saveLines(String loanPk, List<Map<String, dynamic>> lines) {
  final m = Map<String, dynamic>.from(appStateSettings["psSplitLines"] ?? {});
  m[loanPk] = lines;
  return updateSettings("psSplitLines", m, updateGlobalState: true);
}

/// Adds a split line to a loan; uploads it if the loan is shared.
Future addSplitLine(String loanPk, String title, int cents) async {
  final line = {
    "id": Uuid().v4(),
    "title": title,
    "cents": cents,
    "date": DateTime.now().millisecondsSinceEpoch,
    "by": myEmail,
  };
  await _saveLines(loanPk, [...splitLines(loanPk), line]);
  final String? shareId = shareIdFor(loanPk, "loan");
  if (shareId == null) return;
  try {
    await (await shareDb())?.collection("shares").doc(shareId).update({
      "lines": FieldValue.arrayUnion([line])
    });
  } catch (e) {
    print("PocketSafe split line upload failed: $e");
  }
}

/// Lines from the share (the other phone's splits), merged by id.
Future mergeSplitLines(String loanPk, List remote) async {
  final local = splitLines(loanPk);
  final ids = {for (final l in local) l["id"]};
  final add = [for (final l in remote) if (!ids.contains(l["id"])) Map<String, dynamic>.from(l)];
  if (add.isNotEmpty) await _saveLines(loanPk, [...local, ...add]..sort((a, b) => (a["date"] as int).compareTo(b["date"])));
}

/// The splits on a loan's page.
class SplitLinesList extends StatelessWidget {
  const SplitLinesList({super.key, required this.loan});
  final Objective loan;
  @override
  Widget build(BuildContext context) {
    final lines = splitLines(loan.objectivePk).reversed.toList();
    if (lines.isEmpty) return SizedBox.shrink();
    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(horizontal: 20, vertical: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        TextFont(text: "ps-split-lines".tr(), fontSize: 18, fontWeight: FontWeight.bold),
        for (final l in lines)
          Padding(
            padding: const EdgeInsetsDirectional.only(top: 6),
            child: Row(children: [
              Expanded(
                child: TextFont(
                  text: "${l["title"]} · ${DateFormat.MMMd(context.locale.toString()).format(DateTime.fromMillisecondsSinceEpoch(l["date"]))}"
                      "${l["by"] != null && l["by"] != myEmail ? " · ${personLabel(l["by"])}" : ""}",
                  fontSize: 15,
                ),
              ),
              TextFont(
                text: convertToMoney(Provider.of<AllWallets>(context), (l["cents"] as num) / 100),
                fontSize: 15,
                fontWeight: FontWeight.bold,
              ),
            ]),
          ),
      ]),
    );
  }
}

/// After a split: names that aren't in People yet → "Save to People?" (one question for all of them).
Future offerSaveNames(BuildContext context, Iterable<String> names) async {
  final newNames = {for (final n in names) if (n.trim().isNotEmpty && personByName(n) == null) n.trim()}.toList();
  if (newNames.isEmpty || !context.mounted) return;
  final bool? yes = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text("ps-people".tr()),
      content: Text("ps-split-save-people-q".tr(namedArgs: {"names": newNames.join(", ")})),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text("ps-hold-counted-no".tr())),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text("save".tr())),
      ],
    ),
  );
  if (yes != true) return;
  await savePeople([...people(), for (final n in newNames) Person(id: Uuid().v4(), name: n)]);
}

/// After a split: share the split loans of my People who have a Gmail (asked once per person).
Future offerSyncSplits(BuildContext context, Iterable<String> names) async {
  final loans = await database.getAllObjectives(objectiveType: ObjectiveType.loan, isArchived: false);
  final asked = Map<String, dynamic>.from(appStateSettings["psSplitSync"] ?? {});
  for (final n in {...names}) {
    final Person? p = personByName(n);
    if (p == null || (p.email ?? "").isEmpty || !context.mounted) continue;
    final mine = loans
        .where((o) => o.name.trim().toLowerCase() == n.trim().toLowerCase() && !getIsDifferenceOnlyLoan(o))
        .where((o) => shareIdFor(o.objectivePk, "loan") == null)
        .toList();
    if (mine.isEmpty) continue;
    if (asked[p.id] == null) {
      final bool? yes = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text("ps-share-title".tr()),
          content: Text("ps-split-sync-q".tr(namedArgs: {"name": p.name})),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text("ps-hold-counted-no".tr())),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: Text("ps-share-yes".tr())),
          ],
        ),
      );
      if (yes == null) continue; // dismissed: ask again next time
      asked[p.id] = yes;
      await updateSettings("psSplitSync", asked, updateGlobalState: false);
    }
    if (asked[p.id] != true || !context.mounted) continue;
    for (final o in mine) {
      await runShareJob(
          () => shareThing(context,
              type: "loan", pk: o.objectivePk, name: o.name, colour: o.colour, meta: o.toJson(), between: true, email: p.email!),
          "ps-share-done");
    }
  }
}
