import 'dart:async';
// PocketSafe: Insights (More → Insights, Home card, summary on the 1st): month-end forecast per account,
// spending per category vs last month, payments that look like subscriptions, and budget rollover.
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/colors.dart';
import 'package:budget/pages/budgetPage.dart' show determineBudgetPolarity;
import 'package:budget/pocketsafe/holds.dart';
import 'package:budget/pocketsafe/insightsLogic.dart';
import 'package:budget/pocketsafe/insightsMore.dart';
import 'package:budget/pocketsafe/features.dart';
import 'package:budget/pocketsafe/psData.dart' show PsData, psData, psDataVersion;
import 'package:budget/struct/currencyFunctions.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/navigationFramework.dart';
import 'package:budget/widgets/openSnackbar.dart';
import 'package:budget/widgets/globalSnackbar.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:budget/pocketsafe/cardColours.dart';
import 'package:drift/drift.dart' hide Column;
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

int? repeatDays(Transaction t) {
  if (t.type != TransactionSpecialType.subscription && t.type != TransactionSpecialType.repetitive) return null;
  final int n = t.periodLength ?? 1;
  switch (t.reoccurrence) {
    case BudgetReoccurence.daily:
      return n;
    case BudgetReoccurence.weekly:
      return 7 * n;
    case BudgetReoccurence.monthly:
      return n == 1 ? 30 : 30 * n; // shortcut: every n>1 months counted as 30n days, fine for a month-end forecast
    case BudgetReoccurence.yearly:
      return 365 * n;
    default:
      return null;
  }
}

/// The scheduled payments and income of an account still to come (overdue ones too).
Iterable<Transaction> scheduledOf(PsData data, String walletPk) => data.all.where((t) =>
    t.walletFk == walletPk &&
    !t.paid &&
    t.skipPaid != true &&
    [TransactionSpecialType.upcoming, TransactionSpecialType.subscription, TransactionSpecialType.repetitive].contains(t.type));

class InsightsData {
  InsightsData(this.forecasts, this.changes, this.subscriptions, this.subscriptionTx, {this.leftToSpend = const {}});
  final Map<String, double> leftToSpend; // walletPk → what's left until payday after the bills
  final List<MapEntry<TransactionWallet, double>> forecasts;
  final List<Change> changes;
  final List<Line> subscriptions;
  final Map<Line, Transaction> subscriptionTx;
}

/// The account's money minus every payment scheduled before payday (income to come isn't counted).
Future<double> leftUntilPayday(PsData data, TransactionWallet w, DateTime now) async => forecast(
    (await database.watchTotalOfWalletNoConversion(w.walletPk).first ?? 0) - holdUncounted(w.walletPk),
    [
      for (final t in scheduledOf(data, w.walletPk))
        if (!t.income) Line(t.name, t.amount, t.dateCreated, paid: false, repeatDays: repeatDays(t))
    ],
    now,
    until: beforePayday(appStateSettings["psPayday"] ?? 0, now));

/// Month-to-date vs the same days of last month (or, with [fullLastMonth], last month vs the one before).
Future<InsightsData> loadInsights({bool fullLastMonth = false}) async {
  final now = DateTime.now();
  final data = await psData(); // shared, cached read
  final all = data.all;
  final cats = {for (final c in data.categories.values) c.categoryPk: c.name};
  final txOf = <Line, Transaction>{};
  Line lineOf(Transaction t) {
    final l = Line(t.name, t.amount, t.dateCreated,
        category: cats[t.categoryFk], wallet: t.walletFk, paid: t.paid, repeatDays: repeatDays(t));
    txOf[l] = t;
    return l;
  }
  bool spending(Transaction t) =>
      t.paid && t.type != TransactionSpecialType.credit && t.type != TransactionSpecialType.debt && t.categoryFk != "0" && t.objectiveLoanFk == null;
  final spend = all.where(spending).toList();
  final DateTime aStart = fullLastMonth ? DateTime(now.year, now.month - 1) : DateTime(now.year, now.month);
  final DateTime aEnd = fullLastMonth ? DateTime(now.year, now.month) : now;
  final DateTime bStart = DateTime(aStart.year, aStart.month - 1);
  final DateTime bEnd = fullLastMonth ? aStart : DateTime(bStart.year, bStart.month, now.day + 1);
  bool inRange(Transaction t, DateTime s, DateTime e) => !t.dateCreated.isBefore(s) && t.dateCreated.isBefore(e);
  final changes = categoryChanges(spend.where((t) => inRange(t, aStart, aEnd)).map(lineOf),
      spend.where((t) => inRange(t, bStart, bEnd)).map(lineOf));

  final forecasts = <MapEntry<TransactionWallet, double>>[];
  final left = <String, double>{};
  for (final w in await database.getAllWallets()) {
    final double balance = (await database.watchTotalOfWalletNoConversion(w.walletPk).first ?? 0) - holdUncounted(w.walletPk);
    final unpaid = scheduledOf(data, w.walletPk);
    forecasts.add(MapEntry(w, forecast(balance, unpaid.map(lineOf), now)));
    if (psOn("leftToSpend"))
      left[w.walletPk] = await leftUntilPayday(data, w, now);
  }

  final known = all
      .where((t) => t.type == TransactionSpecialType.subscription || t.type == TransactionSpecialType.repetitive)
      .map((t) => t.name.trim().toLowerCase())
      .toSet();
  final ignored = Set<String>.from(appStateSettings["psSubsIgnored"] ?? []);
  // paid in the past 45 days and in the two months before that: older lines can't change the answer
  final recent = now.subtract(Duration(days: 150));
  final subs = findSubscriptions(spend.where((t) => t.type == null && t.dateCreated.isAfter(recent)).map(lineOf), now, known)
      .where((l) => !ignored.contains(l.title.trim().toLowerCase()))
      .toList();
  return InsightsData(forecasts, changes, subs, txOf, leftToSpend: left);
}

String _money(BuildContext context, double v, {String? currency}) =>
    convertToMoney(Provider.of<AllWallets>(context, listen: false), v, currencyKey: currency);

String _changeText(BuildContext context, Change c) => c.before == 0
    ? "ps-ins-new".tr(namedArgs: {"cat": c.category, "amount": _money(context, c.now)})
    : "ps-ins-change".tr(namedArgs: {
        "cat": c.category,
        "pct": "${c.pct >= 0 ? "+" : ""}${c.pct.round()}%",
        "amount": _money(context, c.now),
      });

/// Turns a repeated payment into a monthly subscription, next one a month after the last.
Future makeSubscription(Transaction t) async => database.createOrUpdateTransaction(
      insert: true,
      t.copyWith(
        transactionPk: "-1",
        type: Value(TransactionSpecialType.subscription),
        reoccurrence: Value(BudgetReoccurence.monthly),
        periodLength: Value(1),
        paid: false,
        dateCreated: DateTime(t.dateCreated.year, t.dateCreated.month + 1, t.dateCreated.day),
        sharedKey: Value(null),
      ),
    );

class InsightsPage extends StatefulWidget {
  const InsightsPage({super.key});
  @override
  State<InsightsPage> createState() => _InsightsPageState();
}

class _InsightsPageState extends State<InsightsPage> {
  InsightsData? data;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future load() async {
    final d = await loadInsights();
    if (mounted) setState(() => data = d);
  }

  Widget header(String key) => Padding(
        padding: const EdgeInsetsDirectional.only(start: 20, top: 18, bottom: 4),
        child: TextFont(text: key.tr(), fontSize: 18, fontWeight: FontWeight.bold),
      );

  @override
  Widget build(BuildContext context) {
    final d = data;
    return PageFramework(
      title: "ps-insights".tr(),
      dragDownToDismiss: true,
      slivers: [
        SliverToBoxAdapter(
          child: d == null
              ? Padding(padding: const EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))
              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  header("ps-ins-forecast"),
                  Padding(
                    padding: const EdgeInsetsDirectional.symmetric(horizontal: 20),
                    child: TextFont(text: "ps-ins-forecast-desc".tr(), fontSize: 14, maxLines: 4, textColor: getColor(context, "textLight")),
                  ),
                  for (final f in d.forecasts)
                    ListTile(
                      leading: Icon(Icons.account_balance_wallet_rounded, color: HexColor(f.key.colour)),
                      title: Text(f.key.name),
                      trailing: Text(_money(context, f.value, currency: f.key.currency),
                          style: TextStyle(fontWeight: FontWeight.bold, color: f.value < 0 ? Colors.redAccent : null)),
                    ),
                  header("ps-ins-changes"),
                  if (d.changes.isEmpty)
                    Padding(padding: const EdgeInsetsDirectional.symmetric(horizontal: 20), child: Text("ps-ins-none".tr())),
                  for (final c in d.changes.take(8))
                    ListTile(
                      leading: Icon(c.now > c.before ? Icons.trending_up_rounded : Icons.trending_down_rounded,
                          color: c.now > c.before ? Colors.redAccent : Colors.green),
                      title: Text(_changeText(context, c)),
                      subtitle: Text("ps-ins-before".tr(namedArgs: {"amount": _money(context, c.before)})),
                    ),
                  header("ps-ins-subs"),
                  if (d.subscriptions.isEmpty)
                    Padding(padding: const EdgeInsetsDirectional.symmetric(horizontal: 20), child: Text("ps-ins-subs-none".tr())),
                  for (final s in d.subscriptions)
                    ListTile(
                      leading: Icon(Icons.event_repeat_rounded),
                      title: Text(s.title),
                      subtitle: Text("ps-ins-subs-desc".tr(namedArgs: {"amount": _money(context, -s.amount)})),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        IconButton(
                          tooltip: "ps-ins-subs-ignore".tr(),
                          icon: Icon(Icons.close_rounded),
                          onPressed: () async {
                            await updateSettings("psSubsIgnored",
                                [...List<String>.from(appStateSettings["psSubsIgnored"] ?? []), s.title.trim().toLowerCase()],
                                updateGlobalState: false);
                            load();
                          },
                        ),
                        FilledButton(
                          onPressed: () async {
                            await makeSubscription(d.subscriptionTx[s]!);
                            openSnackbar(SnackbarMessage(title: "ps-ins-subs-made".tr(), icon: Icons.check_circle_rounded));
                            load();
                          },
                          child: Text("ps-ins-subs-make".tr()),
                        ),
                      ]),
                    ),
                  InsightsMore(), // PocketSafe: charts and reports
                  SizedBox(height: 40),
                ]),
        ),
      ],
    );
  }
}

/// Home card: month end of the selected account and the biggest change.
class HomePageInsights extends StatefulWidget {
  const HomePageInsights({super.key});
  @override
  State<HomePageInsights> createState() => _HomePageInsightsState();
}

class _HomePageInsightsState extends State<HomePageInsights> {
  // loaded once per Home visit and again (debounced) after transactions change, not on every rebuild
  late Future<InsightsData> future = loadInsights();
  Timer? _reload;
  void _changed() {
    _reload?.cancel();
    _reload = Timer(Duration(milliseconds: 800), () {
      if (mounted) setState(() => future = loadInsights());
    });
  }

  @override
  void initState() {
    super.initState();
    psDataVersion.addListener(_changed);
  }

  @override
  void dispose() {
    psDataVersion.removeListener(_changed);
    _reload?.cancel();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 13, end: 13, bottom: 13),
      child: FutureBuilder<InsightsData>(
        future: future,
        builder: (context, snap) {
          final d = snap.data;
          final f = d?.forecasts.where((e) => e.key.walletPk == appStateSettings["selectedWalletPk"]).firstOrNull ??
              d?.forecasts.firstOrNull;
          return Material(
            color: psCardBg(context, key: "home:insights"),
            borderRadius: BorderRadius.circular(15),
            child: InkWell(
              borderRadius: BorderRadius.circular(15),
              onTap: () async {
                await pushRoute(context, InsightsPage());
                if (mounted) setState(() => future = loadInsights());
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  TextFont(text: "ps-insights".tr(), fontSize: 18, fontWeight: FontWeight.bold),
                  SizedBox(height: 6),
                  if (f != null && d!.leftToSpend[f.key.walletPk] != null)
                    Builder(builder: (context) {
                      final v = d.leftToSpend[f.key.walletPk]!;
                      final now = DateTime.now();
                      final days = beforePayday(appStateSettings["psPayday"] ?? 0, now).difference(DateTime(now.year, now.month, now.day)).inDays + 1;
                      return Padding(
                        padding: const EdgeInsetsDirectional.only(bottom: 4),
                        child: TextFont(
                          text: "ps-left-to-spend".tr(namedArgs: {
                            "amount": _money(context, v, currency: f.key.currency),
                            "day": _money(context, v > 0 ? v / days : 0, currency: f.key.currency),
                            "days": "$days",
                          }),
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          maxLines: 2,
                          textColor: v < 0 ? Colors.redAccent : null,
                        ),
                      );
                    }),
                  if (f != null)
                    TextFont(
                      text: "ps-ins-home-forecast".tr(namedArgs: {
                        "name": f.key.name,
                        "amount": _money(context, f.value, currency: f.key.currency),
                      }),
                      fontSize: 15,
                      maxLines: 2,
                    ),
                  if (d != null && d.changes.isNotEmpty)
                    TextFont(text: _changeText(context, d.changes.first), fontSize: 15, maxLines: 2),
                  if (d != null && d.subscriptions.isNotEmpty)
                    TextFont(
                        text: "ps-ins-home-subs".tr(namedArgs: {"n": d.subscriptions.length.toString()}),
                        fontSize: 15,
                        maxLines: 2),
                ]),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// On the first app open of a month: a short summary of last month.
Future showMonthlySummary() async {
  final now = DateTime.now();
  final int month = now.year * 12 + now.month;
  final int? seen = appStateSettings["psSummaryMonth"];
  if (seen == month) return;
  await updateSettings("psSummaryMonth", month, updateGlobalState: false);
  if (seen == null) return; // first run: start next month
  final BuildContext? context = navigatorKey.currentContext;
  if (context == null) return;
  final d = await loadInsights(fullLastMonth: true);
  final last = DateTime(now.year, now.month - 1);
  final spent = d.changes.fold(0.0, (s, c) => s + c.now);
  if (spent == 0 || !context.mounted) return;
  await showDialog(
    context: context,
    builder: (c) => AlertDialog(
      title: Text("ps-ins-summary".tr(namedArgs: {"month": DateFormat.MMMM(context.locale.toString()).format(last)})),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text("ps-ins-summary-spent".tr(namedArgs: {"amount": _money(context, spent)}),
            style: TextStyle(fontWeight: FontWeight.bold)),
        SizedBox(height: 8),
        for (final ch in d.changes.take(3)) Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(_changeText(context, ch))),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: Text("ok".tr())),
        FilledButton(
          onPressed: () {
            Navigator.pop(c);
            pushRoute(context, InsightsPage());
          },
          child: Text("ps-ins-see".tr()),
        ),
      ],
    ),
  );
}

// ---------- Budget rollover ----------
// psRollover: {budgetPk: start of the first period that counts (ms)};
// psRolloverCarry: {budgetPk: {period start ms: carry into that period, primary currency}}.

/// What carries into the period holding [at] (default: now).
double psRollover(Budget b, {DateTime? at}) {
  final v = (appStateSettings["psRolloverCarry"] ?? {})[b.budgetPk];
  if (v is num) return v.toDouble(); // older format: current period only
  if (v is! Map) return 0;
  return (v[getBudgetDate(b, at ?? DateTime.now()).start.millisecondsSinceEpoch.toString()] as num?)?.toDouble() ?? 0;
}

bool psRolloverOn(String budgetPk) => (appStateSettings["psRollover"] ?? {})[budgetPk] != null;

Future setPsRollover(Budget b, bool on) async {
  final m = Map<String, dynamic>.from(appStateSettings["psRollover"] ?? {});
  final DateTime cur = getBudgetDate(b, DateTime.now()).start;
  // counts from the period it's turned on in: what's left of this one goes into the next
  on ? m[b.budgetPk] = cur.millisecondsSinceEpoch : m.remove(b.budgetPk);
  await updateSettings("psRollover", m, updateGlobalState: false);
  await refreshRollovers();
}

/// Works out each rollover budget's carry from its past periods. Run at start and when a rollover changes.
Future refreshRollovers() async {
  final BuildContext? context = navigatorKey.currentContext;
  final Map on = appStateSettings["psRollover"] ?? {};
  if (context == null) return;
  final AllWallets allWallets = Provider.of<AllWallets>(context, listen: false);
  final carries = <String, Map<String, double>>{};
  for (final b in await database.getAllBudgets()) {
    if (on[b.budgetPk] == null) continue;
    final DateTime cur = getBudgetDate(b, DateTime.now()).start;
    DateTimeRange r = getBudgetDate(b, DateTime.fromMillisecondsSinceEpoch(on[b.budgetPk]));
    final spent = <double>[];
    for (int i = 0; i < 36 && r.start.isBefore(cur); i++) {
      final cats = await database
          .watchTotalSpentInEachCategoryInTimeRangeFromCategories(
            allWallets: allWallets,
            start: r.start,
            end: r.end,
            categoryFks: b.categoryFks,
            categoryFksExclude: b.categoryFksExclude,
            budgetTransactionFilters: b.budgetTransactionFilters,
            memberTransactionFilters: b.memberTransactionFilters,
            onlyShowTransactionsBelongingToBudgetPk: b.sharedKey != null || b.addedTransactionsOnly == true ? b.budgetPk : null,
            budget: b,
          )
          .first;
      spent.add(cats.fold(0.0, (s, c) => s + c.total) * determineBudgetPolarity(b));
      r = getBudgetDate(b, r.end.add(Duration(days: 1)));
    }
    final amount = budgetAmountToPrimaryCurrency(allWallets, b, withRollover: false);
    // every period from the second one gets what the ones before it left over (history shows it too)
    final m = <String, double>{};
    DateTimeRange p = getBudgetDate(b, DateTime.fromMillisecondsSinceEpoch(on[b.budgetPk]));
    for (int i = 0; i <= spent.length; i++) {
      if (i > 0) m[p.start.millisecondsSinceEpoch.toString()] = rolloverCarry(amount, spent.sublist(0, i));
      p = getBudgetDate(b, p.end.add(Duration(days: 1)));
    }
    carries[b.budgetPk] = m;
  }
  await updateSettings("psRolloverCarry", carries, updateGlobalState: true);
}
