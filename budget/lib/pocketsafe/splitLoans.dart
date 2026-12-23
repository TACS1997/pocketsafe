// PocketSafe: splits live in Loans. Each friend is a loan; what they owe (or you owe them) is the loan's amount,
// so a split adds no extra lines to your accounts. Only real money moving (your payment, their repayment) is a transaction.
import 'package:budget/pocketsafe/splitSync.dart' show addSplitLine;
import 'package:budget/pocketsafe/people.dart' show people, personByName, loanPerson, setLoanPerson;
import 'package:budget/colors.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/pocketsafe/splitModel.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/pages/objectivesListPage.dart' show getIsDifferenceOnlyLoan;
import 'package:flutter/material.dart';

/// Lent loans made by splits: repayments on them count in the category's stats (Dining goes back down to your share).
List<String> psSplitLoanPks = [];

void loadSplitLoanPks() => psSplitLoanPks = List<String>.from(appStateSettings["psSplitLoans"] ?? []);

/// Groups are just saved lists of names ("Casa": Ana, Rui).
Map<String, List<String>> splitGroups() =>
    {for (final e in Map<String, dynamic>.from(appStateSettings["psSplitGroups"] ?? {}).entries) e.key: List<String>.from(e.value)};

Future saveSplitGroups(Map<String, List<String>> g) => updateSettings("psSplitGroups", g, updateGlobalState: false);

/// Names of everyone with an open loan or debt, for the "split between" list.
Future<List<String>> splitPeople() async {
  final loans = await database.getAllObjectives(objectiveType: ObjectiveType.loan, isArchived: false);
  final names = <String>{
    for (final o in loans)
      if (!getIsDifferenceOnlyLoan(o)) o.name.trim(),
    for (final g in splitGroups().values) ...g,
    for (final p in people()) p.name.trim(), // PocketSafe: my People
  };
  return names.where((n) => n.isNotEmpty).toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
}

/// Adds [cents] to the friend's loan ("they owe you", theyOweMe) or debt ("you owe them"); creates it if needed.
Future addToSplitLoan(String name, int cents, {required bool theyOweMe, String? walletPk, String? title}) async {
  if (cents <= 0) return;
  final all = await database.getAllObjectives(objectiveType: ObjectiveType.loan, isArchived: false);
  Objective? o = all
      .where((o) =>
          o.name.trim().toLowerCase() == name.trim().toLowerCase() && o.income == theyOweMe && !getIsDifferenceOnlyLoan(o))
      .firstOrNull;
  if (o == null) {
    final int rowId = await database.createOrUpdateObjective(
      insert: true,
      Objective(
        objectivePk: "-1",
        name: name.trim(),
        colour: toHexString(Colors.primaries[name.hashCode.abs() % Colors.primaries.length]),
        dateCreated: DateTime.now(),
        order: all.length,
        amount: 0,
        income: theyOweMe, // Cashew: income = lent (they pay you back)
        pinned: true,
        archived: false,
        walletFk: walletPk ?? appStateSettings["selectedWalletPk"],
        type: ObjectiveType.loan,
        iconName: "user.png",
      ),
    );
    o = await database.getObjectiveFromRowId(rowId);
  }
  // A non-difference loan's amount is what is owed on top of its transactions, so no account line is needed.
  await database.createOrUpdateObjective(o.copyWith(amount: o.amount + cents / 100));
  if (title != null) await addSplitLine(o.objectivePk, title, cents); // shows on the loan, syncs if shared
  final person = personByName(name);
  if (person != null && loanPerson(o.objectivePk) == null) await setLoanPerson(o.objectivePk, person.id);
  if (theyOweMe && !psSplitLoanPks.contains(o.objectivePk)) {
    psSplitLoanPks = [...psSplitLoanPks, o.objectivePk];
    await updateSettings("psSplitLoans", psSplitLoanPks, updateGlobalState: false);
  }
}

/// One-off: balances from the old Friends & splits page become loans and debts; old groups keep their names.
Future migrateOldSplits() async {
  loadSplitLoanPks();
  final Map? old = appStateSettings["psSplit"];
  if (old == null || appStateSettings["psSplitMigrated"] == true) return;
  final Map<String, String> names = {for (final p in (old["people"] ?? [])) p["id"]: p["name"]};
  final entries = [for (final e in (old["entries"] ?? [])) SplitEntry.fromJson(e)];
  final settlements = [for (final s in (old["settlements"] ?? [])) Settlement.fromJson(s)];
  for (final id in names.keys) {
    final int b = balanceWith(id, entries, settlements); // > 0 = they owe me
    if (b != 0) await addToSplitLoan(names[id]!, b.abs(), theyOweMe: b > 0);
  }
  await saveSplitGroups({
    for (final g in (old["groups"] ?? []))
      g["name"]: [for (final id in (g["members"] ?? [])) if (names[id] != null) names[id]!]
  });
  await updateSettings("psSplitMigrated", true, updateGlobalState: false);
}
