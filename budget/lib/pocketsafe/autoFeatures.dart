// PocketSafe: things that happen when a transaction is saved: rules (before), alerts, round-ups and
// salary sorting (after). Each one can be switched off in Settings → Features.
// Settings: psRules = [{contains, categoryPk, walletPk}], psRoundUps = {goalPk, fromWalletPk, toWalletPk, pending},
// psSalary = {walletPk, min, toWalletPk, splits: [{goalPk, pct}]}, psUnusualWarned = {categoryPk: "yyyy-mm"}.
import 'package:budget/database/tables.dart';
import 'package:budget/pocketsafe/features.dart';
import 'package:budget/pocketsafe/sharing.dart' show myEmail;
import 'package:budget/struct/currencyFunctions.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/notificationsGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/navigationFramework.dart';
import 'package:drift/drift.dart' hide Column;
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:budget/pocketsafe/analysisPages.dart' show psMoneyNoContext;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

// ---------- Rules ----------

List<Map<String, dynamic>> psRules() =>
    [for (final r in (appStateSettings["psRules"] ?? []) as List) Map<String, dynamic>.from(r)];
Future savePsRules(List<Map<String, dynamic>> r) => updateSettings("psRules", r, updateGlobalState: false);

/// The first rule whose word is in [text] (null when rules are off or none fits).
Map<String, dynamic>? psRuleFor(String text) {
  if (!psOn("rules")) return null;
  final title = text.toLowerCase();
  for (final r in psRules()) {
    final String w = (r["contains"] ?? "").toString().toLowerCase().trim();
    if (w.isNotEmpty && title.contains(w)) return r;
  }
  return null;
}

/// First rule whose word is in the title sets the category and/or account (caught, CSV and e-mail lines only).
Transaction psApplyRules(Transaction t) {
  const auto = [MethodAdded.appLink, MethodAdded.csv, MethodAdded.email];
  if (!auto.contains(t.methodAdded)) return t;
  final r = psRuleFor(t.name);
  if (r != null) {
    return t.copyWith(
      categoryFk: r["categoryPk"] ?? t.categoryFk,
      subCategoryFk: r["categoryPk"] == null ? Value(t.subCategoryFk) : Value(null),
      walletFk: r["walletPk"] ?? t.walletFk,
    );
  }
  return t;
}

// ---------- After a new transaction ----------

Future _notify(int id, String title, String body) => flutterLocalNotificationsPlugin.show(
      id,
      title,
      body,
      NotificationDetails(
          android: AndroidNotificationDetails("psAlerts", "Alerts", importance: Importance.high, priority: Priority.high)),
    );

String _eur(double v) => psMoneyNoContext(v.abs());

Future psAfterInsert(Transaction t) async {
  try {
    if (t.sharedKey != null && t.transactionOwnerEmail != null && t.transactionOwnerEmail != myEmail) return; // the other phone's line
    if (t.categoryFk == "0") return; // balance corrections and transfers
    if (t.methodAdded == MethodAdded.csv) return; // imported history
    if (t.dateCreated.difference(DateTime.now()).inDays.abs() > 3) return; // back-dated or far-future lines
    if (!t.income && t.amount < 0 && t.paid) {
      if (psOn("duplicates")) await _checkDuplicate(t);
      if (psOn("unusual")) await _checkUnusual(t);
      if (psOn("priceRise")) await _checkPriceRise(t);
      if (psOn("roundUps")) await _addRoundUp(t);
    }
    if (t.amount > 0 && t.paid && psOn("salarySort")) await _offerSalarySort(t);
  } catch (e) {
    print("PocketSafe after-insert failed: $e");
  }
}

Future<List<Transaction>> _between(DateTime a, DateTime b, {String? walletPk, String? categoryPk}) =>
    (database.select(database.transactions)
          ..where((x) =>
              x.dateCreated.isBetweenValues(a, b) &
              x.paid.equals(true) &
              (walletPk == null ? const Constant(true) : x.walletFk.equals(walletPk)) &
              (categoryPk == null ? const Constant(true) : x.categoryFk.equals(categoryPk))))
        .get();

Future _checkDuplicate(Transaction t) async {
  final near = await _between(
      t.dateCreated.subtract(Duration(hours: 24)), t.dateCreated.add(Duration(hours: 24)),
      walletPk: t.walletFk);
  final dup = near.where((x) =>
      x.transactionPk != t.transactionPk &&
      (x.amount - t.amount).abs() < 0.005 &&
      x.name.trim().toLowerCase() == t.name.trim().toLowerCase());
  if (dup.isEmpty) return;
  await _notify(73000 + t.transactionPk.hashCode % 1000, "ps-alert-dup-title".tr(),
      "ps-alert-dup-body".tr(namedArgs: {"title": t.name, "amount": _eur(t.amount)}));
}

/// Pure: is [thisMonth] unusual against the [previous] monthly totals (150% of the average and €20 more)?
bool isUnusual(double thisMonth, List<double> previous) {
  if (previous.where((v) => v > 0).isEmpty) return false;
  final avg = previous.fold(0.0, (a, b) => a + b) / previous.length;
  return thisMonth > avg * 1.5 && thisMonth - avg >= 20;
}

Future _checkUnusual(Transaction t) async {
  final now = t.dateCreated;
  final key = "${now.year}-${now.month}";
  final warned = Map<String, dynamic>.from(appStateSettings["psUnusualWarned"] ?? {});
  if (warned[t.categoryFk] == key) return;
  final start = DateTime(now.year, now.month - 3, 1);
  final lines = (await _between(start, DateTime(now.year, now.month + 1, 1), categoryPk: t.categoryFk))
      .where((x) => !x.income && x.amount < 0);
  double month(int back) => lines
      .where((x) => x.dateCreated.year == DateTime(now.year, now.month - back).year &&
          x.dateCreated.month == DateTime(now.year, now.month - back).month)
      .fold(0.0, (a, x) => a - x.amount);
  final thisMonth = month(0);
  if (!isUnusual(thisMonth, [month(1), month(2), month(3)])) return;
  warned[t.categoryFk] = key;
  await updateSettings("psUnusualWarned", warned, updateGlobalState: false);
  final cat = await database.getCategoryInstanceOrNull(t.categoryFk);
  await _notify(74000 + t.categoryFk.hashCode % 1000, "ps-alert-unusual-title".tr(),
      "ps-alert-unusual-body".tr(namedArgs: {"category": cat?.name ?? "", "amount": _eur(thisMonth)}));
}

/// Pure: a price rise when the earlier charges (2 or more) were steady and this one is higher.
bool isPriceRise(double newAmount, List<double> earlier) {
  if (earlier.length < 2) return false;
  final last = earlier.last;
  final steady = earlier.every((v) => (v - last).abs() <= last * 0.05);
  return steady && newAmount > last + 0.01;
}

Future _checkPriceRise(Transaction t) async {
  final earlier = (await _between(t.dateCreated.subtract(Duration(days: 100)), t.dateCreated.subtract(Duration(days: 20))))
      .where((x) => !x.income && x.transactionPk != t.transactionPk && x.name.trim().toLowerCase() == t.name.trim().toLowerCase())
      .toList()
    ..sort((a, b) => a.dateCreated.compareTo(b.dateCreated));
  final amounts = [for (final x in earlier) x.amount.abs()];
  if (!isPriceRise(t.amount.abs(), amounts)) return;
  await _notify(75000 + t.name.hashCode % 1000, "ps-alert-price-title".tr(),
      "ps-alert-price-body".tr(namedArgs: {"title": t.name, "from": _eur(amounts.last), "to": _eur(t.amount)}));
}

// ---------- Round-ups ----------

Map<String, dynamic> psRoundUps() {
  final m = Map<String, dynamic>.from(appStateSettings["psRoundUps"] ?? {});
  // before 0.18.2 there was one goal: {goalPk}; now {goals: {goalPk: percent or null}}
  if (m["goals"] == null && m["goalPk"] != null) m["goals"] = {m["goalPk"]: 100.0};
  m.remove("goalPk");
  return m;
}

/// Goals that get round-ups: {goalPk: percent, or null when not set yet (it can take the rest)}.
Map<String, double?> psRoundUpGoals() =>
    {for (final e in Map<String, dynamic>.from(psRoundUps()["goals"] ?? {}).entries) e.key: (e.value as num?)?.toDouble()};

/// The percent not given to any goal yet (never below 0).
double roundUpRest(Map<String, double?> goals, {String? except}) {
  final used = goals.entries.where((e) => e.key != except).fold(0.0, (a, e) => a + (e.value ?? 0));
  return used >= 100 ? 0 : 100 - used;
}

/// Pure: share [cents] by the goals' percents; the part no goal has goes under "" (savings without a goal).
/// Whole cents; what rounding leaves over goes to "".
Map<String, int> splitRoundUps(int cents, Map<String, double?> goals) {
  final out = <String, int>{};
  double total = 0;
  for (final e in goals.entries) {
    final p = (e.value ?? 0).clamp(0, 100 - total).toDouble();
    total += p;
    final c = (cents * p / 100).floor();
    if (c > 0) out[e.key] = c;
  }
  final int rest = cents - out.values.fold<int>(0, (a, b) => a + b);
  if (rest > 0) out[""] = rest;
  return out;
}

/// Turns round-ups on or off for one goal, with its percent (null = not set).
Future psSetRoundUpGoal(String goalPk, bool use, double? pct) async {
  final m = psRoundUps();
  final goals = Map<String, dynamic>.from(m["goals"] ?? {});
  use ? goals[goalPk] = pct : goals.remove(goalPk);
  await savePsRoundUps({...m, "goals": goals});
}
// No app-wide rebuild: only the round-ups page and its row show this, and it's saved on every new expense.
Future savePsRoundUps(Map<String, dynamic> m) => updateSettings("psRoundUps", m, updateGlobalState: false);

/// Accounts whose payments are rounded up (fromWallets); empty = every account.
List<String> psRoundUpWallets() => [for (final w in (psRoundUps()["fromWallets"] ?? []) as List) w.toString()];

/// Pure: adds [cents] waiting from [walletPk] (pendingBy keeps each account's part, pending the total).
Map<String, dynamic> addPendingRoundUp(Map<String, dynamic> m, String walletPk, int cents) {
  final by = Map<String, dynamic>.from(m["pendingBy"] ?? {});
  by[walletPk] = ((by[walletPk] ?? 0) as num).toInt() + cents;
  return {...m, "pendingBy": by, "pending": ((m["pending"] ?? 0) as num).toInt() + cents};
}

/// Pure: what waits from each account in [existing], and the cents with no account to take them from
/// (from before accounts were kept, or the account was deleted).
(Map<String, int>, int) roundUpParts(Map<String, dynamic> m, Set<String> existing) {
  final parts = {
    for (final e in Map<String, dynamic>.from(m["pendingBy"] ?? {}).entries)
      if ((e.value as num) > 0 && existing.contains(e.key)) e.key: (e.value as num).toInt()
  };
  return (parts, ((m["pending"] ?? 0) as num).toInt() - parts.values.fold<int>(0, (a, b) => a + b));
}

/// Everything waiting, in the main currency (each account's part is kept in its own).
double psRoundUpsWaiting(AllWallets? all) {
  final (parts, noAccount) = roundUpParts(psRoundUps(), all?.indexedByPk.keys.toSet() ?? {});
  return parts.entries.fold(noAccount / 100, (a, e) => a + e.value / 100 * amountRatioToPrimaryCurrencyGivenPk(all!, e.key));
}

/// Pure: cents to the next euro (0 when already round).
int roundUpCents(double amount) {
  final c = (amount.abs() * 100).round();
  return c % 100 == 0 ? 0 : 100 - c % 100;
}

Future _addRoundUp(Transaction t) async {
  final m = psRoundUps();
  if (psRoundUpGoals().isEmpty) return;
  final only = psRoundUpWallets();
  if (only.isNotEmpty && !only.contains(t.walletFk)) return;
  final c = roundUpCents(t.amount);
  if (c > 0) await savePsRoundUps(addPendingRoundUp(m, t.walletFk, c));
}

/// Money moved to savings: [amount] (in [fromWalletPk]'s currency) out of it, into [toWalletPk] linked to the goal;
/// total money unchanged.
Future psMoveToGoal({required String? goalPk, required String fromWalletPk, required String toWalletPk, required double amount, required String title}) async {
  if (goalPk == null && fromWalletPk == toWalletPk) return; // already there
  final from = (await database.getWalletInstanceOrNull(fromWalletPk))?.currency;
  final to = (await database.getWalletInstanceOrNull(toWalletPk))?.currency;
  final ratio = from == null || to == null || from == to ? 1.0 : amountRatioFromToCurrency(from, to) ?? 1.0;
  final now = DateTime.now();
  Transaction line(String wallet, double a, String? goal) => Transaction(
        transactionPk: "-1",
        name: title,
        amount: a,
        note: "",
        categoryFk: "0",
        walletFk: wallet,
        dateCreated: now,
        income: a > 0,
        paid: true,
        skipPaid: false,
        objectiveFk: goal,
      );
  await database.createOrUpdateTransaction(line(fromWalletPk, -amount, null), insert: true);
  await database.createOrUpdateTransaction(line(toWalletPk, amount * ratio, goalPk), insert: true);
}

// ---------- Salary sorting ----------

Map<String, dynamic> psSalary() => Map<String, dynamic>.from(appStateSettings["psSalary"] ?? {});
Future savePsSalary(Map<String, dynamic> m) => updateSettings("psSalary", m, updateGlobalState: false);

Future _offerSalarySort(Transaction t) async {
  final s = psSalary();
  final List splits = s["splits"] ?? [];
  if (splits.isEmpty || s["walletPk"] != t.walletFk || t.amount < ((s["min"] ?? 500) as num) || s["toWalletPk"] == null) return;
  final context = navigatorKey.currentContext;
  if (context == null) return;
  final goals = {for (final o in await database.getAllObjectives(objectiveType: ObjectiveType.goal)) o.objectivePk: o};
  final parts = [
    for (final sp in splits)
      if (goals[sp["goalPk"]] != null) (goals[sp["goalPk"]]!, (t.amount * ((sp["pct"] as num) / 100) * 100).round() / 100)
  ];
  if (parts.isEmpty) return;
  final bool? yes = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text("ps-salary-q".tr(namedArgs: {"amount": _eur(t.amount)})),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final (o, a) in parts) Text("${o.name}: ${_eur(a)}"),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text("ps-hold-keep".tr())),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text("ps-salary-do".tr())),
      ],
    ),
  );
  if (yes != true) return;
  for (final (o, a) in parts) {
    await psMoveToGoal(goalPk: o.objectivePk, fromWalletPk: t.walletFk, toWalletPk: s["toWalletPk"], amount: a, title: "ps-salary-line".tr(namedArgs: {"goal": o.name}));
  }
}
