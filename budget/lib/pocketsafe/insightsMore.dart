// PocketSafe: the extra cards at the bottom of Insights: net worth chart, spending calendar, no-spend days,
// age of money, unplanned spending, household view, and links to the other reports.
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart' show pushRoute;
import 'package:budget/pocketsafe/analysis.dart';
import 'package:budget/pocketsafe/analysisPages.dart';
import 'package:budget/pocketsafe/features.dart';
import 'package:budget/pocketsafe/irs.dart';
import 'package:budget/pocketsafe/people.dart' show personLabel, shareMembers;
import 'package:budget/pocketsafe/psData.dart';
import 'package:budget/pocketsafe/sharing.dart' show psInShare, shareLinks, shareType;
import 'package:budget/pocketsafe/wishlist.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// Spending this month outside every budget (a budget for "all categories" covers everything).
double unplannedSpending(PsData d, List<Budget> budgets, DateTime now) {
  final active = budgets.where((b) => !b.archived && !b.income && !b.addedTransactionsOnly).toList();
  bool covered(String cat) => active.any((b) =>
      ((b.categoryFks ?? []).isEmpty && !(b.categoryFksExclude ?? []).contains(cat)) || (b.categoryFks ?? []).contains(cat));
  double sum = 0;
  for (final t in d.all) {
    if (!t.paid || t.income || t.amount >= 0 || t.categoryFk == "0" || t.objectiveLoanFk != null) continue;
    if (t.type == TransactionSpecialType.credit || t.type == TransactionSpecialType.debt || !d.counts(t)) continue;
    if (t.dateCreated.year != now.year || t.dateCreated.month != now.month) continue;
    if (!covered(t.categoryFk)) sum -= t.amount;
  }
  return sum;
}

class _More {
  _More(this.d, this.budgets, this.shareNames);
  final PsData d;
  final List<Budget> budgets;
  final Map<String, String> shareNames;
}

Future<_More> _load() async {
  final d = await psData();
  final names = <String, String>{};
  for (final e in shareLinks().entries) {
    final type = shareType(e.key);
    names[e.key] = type == "wallet"
        ? (await database.getWalletInstanceOrNull(e.value))?.name ?? "?"
        : type == "budget"
            ? (await database.getBudgetInstance(e.value)).name
            : (await database.getObjectiveInstance(e.value)).name;
  }
  return _More(d, await database.getAllBudgets(), names);
}

class InsightsMore extends StatefulWidget {
  const InsightsMore({super.key});
  @override
  State<InsightsMore> createState() => _InsightsMoreState();
}

class _InsightsMoreState extends State<InsightsMore> {
  late final Future<_More> future = _load();
  DateTime month = DateTime(DateTime.now().year, DateTime.now().month);

  Widget link(String feature, IconData icon, Widget page) => ListTile(
        leading: Icon(icon),
        title: Text("ps-f-$feature".tr()),
        subtitle: Text("ps-f-$feature-desc".tr(), maxLines: 2),
        trailing: Icon(Icons.chevron_right_rounded),
        onTap: () => pushRoute(context, page),
      );

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_More>(
      future: future,
      builder: (context, snap) {
        final m = snap.data;
        if (m == null) return Padding(padding: const EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()));
        final now = DateTime.now();
        final daily = dailySpend(m.d.spending, month);
        final isThisMonth = month.year == now.year && month.month == now.month;
        final (noDays, streak) = noSpendDays(daily, isThisMonth ? now : DateTime(month.year, month.month + 1, 0));
        final age = psOn("ageOfMoney") ? ageOfMoney(m.d.paid) : null;
        final unplanned = psOn("unplanned") ? unplannedSpending(m.d, m.budgets, now) : 0.0;
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (psOn("netWorthChart")) ...[
            psHeader("ps-f-netWorthChart"),
            NetWorthChart(points: netWorthByMonth(m.d.paid, now)),
          ],
          if (psOn("heatmap") || psOn("noSpend")) ...[
            psHeader(psOn("heatmap") ? "ps-f-heatmap" : "ps-f-noSpend"),
            MonthPicker(month: month, onChanged: (v) => setState(() => month = v)),
            if (psOn("heatmap")) SpendingHeatmap(month: month, daily: daily, lines: m.d.spending),
            if (psOn("noSpend"))
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 20, end: 20, top: 10),
                child: TextFont(
                  text: "ps-nospend".tr(namedArgs: {"n": "$noDays"}) +
                      (isThisMonth && streak > 1 ? " · " + "ps-nospend-streak".tr(namedArgs: {"n": "$streak"}) : ""),
                  fontSize: 15,
                  maxLines: 2,
                ),
              ),
          ],
          if (age != null || unplanned > 0) psHeader("ps-more-numbers"),
          if (age != null)
            ListTile(
              leading: Icon(Icons.hourglass_bottom_rounded),
              title: Text("ps-f-ageOfMoney".tr()),
              subtitle: Text("ps-age-desc".tr()),
              trailing: TextFont(text: age.round() == 1 ? "ps-day-one".tr() : "ps-days".tr(namedArgs: {"n": "${age.round()}"}), fontSize: 16, fontWeight: FontWeight.bold),
            ),
          if (unplanned > 0)
            ListTile(
              leading: Icon(Icons.help_outline_rounded),
              title: Text("ps-f-unplanned".tr()),
              subtitle: Text("ps-f-unplanned-desc".tr()),
              trailing: TextFont(text: psMoney(context, unplanned), fontSize: 16, fontWeight: FontWeight.bold),
            ),
          if (psOn("household") && m.shareNames.isNotEmpty) ...[
            psHeader("ps-f-household"),
            for (final e in m.shareNames.entries)
              Builder(builder: (context) {
                final lines = m.d.all.where((t) =>
                    t.paid && t.amount < 0 && t.dateCreated.year == now.year && t.dateCreated.month == now.month && psInShare(e.key, t));
                final total = lines.fold(0.0, (a, t) => a - t.amount);
                final byWho = <String, double>{};
                for (final t in lines) {
                  final who = t.transactionOwnerEmail == null ? "ps-me".tr() : personLabel(t.transactionOwnerEmail!).split("@").first;
                  byWho[who] = (byWho[who] ?? 0) - t.amount;
                }
                return ListTile(
                  leading: Icon(Icons.family_restroom_rounded),
                  title: Text(e.value),
                  subtitle: Text([
                    (shareMembers()[e.key] ?? []).map((x) => personLabel(x).split("@").first).join(", "),
                    for (final w in byWho.entries) "${w.key}: ${psMoney(context, w.value)}",
                  ].where((s) => s.isNotEmpty).join(" · ")),
                  trailing: TextFont(text: psMoney(context, total), fontSize: 16, fontWeight: FontWeight.bold),
                );
              }),
          ],
          psHeader("ps-more-reports"),
          if (psOn("reports")) link("reports", Icons.summarize_rounded, ReportsPage()),
          if (psOn("moneyFlow")) link("moneyFlow", Icons.account_tree_rounded, MoneyFlowPage()),
          if (psOn("perShop")) link("perShop", Icons.storefront_rounded, PerShopPage()),
          if (psOn("billCalendar")) link("billCalendar", Icons.calendar_month_rounded, BillCalendarPage()),
          if (psOn("debtPlanner")) link("debtPlanner", Icons.trending_down_rounded, DebtPlannerPage()),
          if (psOn("irs")) link("irs", Icons.receipt_long_rounded, IrsPage()),
          if (psOn("wishlist")) link("wishlist", Icons.favorite_border_rounded, WishlistPage()),
          if (psOn("warranty")) link("warranty", Icons.verified_user_rounded, WarrantyPage()),
        ]);
      },
    );
  }
}
