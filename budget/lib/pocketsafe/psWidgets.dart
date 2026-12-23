// PocketSafe: fills the home-screen info widgets (left to spend, account balances, budget progress).
import 'dart:async';

import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/pages/budgetPage.dart' show determineBudgetPolarity;
import 'package:budget/pocketsafe/holds.dart' show holdUncounted;
import 'package:budget/pocketsafe/insights.dart' show loadInsights;
import 'package:budget/pocketsafe/insightsLogic.dart' show beforePayday;
import 'package:budget/struct/currencyFunctions.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/navigationFramework.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:home_widget/home_widget.dart';
import 'package:provider/provider.dart';

Timer? _debounce;

/// After data changes: refresh the widgets a few seconds later (once, even for many changes).
void psWidgetsChanged() {
  if (getPlatform(ignoreEmulation: true) != PlatformOS.isAndroid) return;
  _debounce?.cancel();
  _debounce = Timer(Duration(seconds: 4), () => psUpdateInfoWidgets());
}

Future psUpdateInfoWidgets() async {
  if (getPlatform(ignoreEmulation: true) != PlatformOS.isAndroid) return;
  final context = navigatorKey.currentContext;
  if (context == null) return;
  try {
    final aw = Provider.of<AllWallets>(context, listen: false);
    String money(double v, {String? currency}) => convertToMoney(aw, v, currencyKey: currency);
    Future save(String k, String v) => HomeWidget.saveWidgetData<String>(k, v);

    // left to spend (selected account)
    final d = await loadInsights();
    final sel = d.forecasts.where((e) => e.key.walletPk == appStateSettings["selectedWalletPk"]).firstOrNull ?? d.forecasts.firstOrNull;
    final left = sel == null ? null : d.leftToSpend[sel.key.walletPk];
    final now = DateTime.now();
    final days = beforePayday(appStateSettings["psPayday"] ?? 0, now).difference(DateTime(now.year, now.month, now.day)).inDays + 1;
    await save("psLeftTitle", "ps-f-leftToSpend".tr() + (sel == null ? "" : " · " + sel.key.name));
    await save("psLeftBig", left == null ? "" : money(left, currency: sel!.key.currency));
    await save("psLeftLines", left == null ? "" : "ps-widget-left-lines".tr(namedArgs: {
          "day": money(left > 0 ? left / days : 0, currency: sel!.key.currency),
          "days": "$days",
          "end": money(sel.value, currency: sel.key.currency),
        }));

    // account balances (what the cards show: minus the saldo cativo not yet counted)
    final lines = <String>[];
    double total = 0;
    for (final w in await database.getAllWallets()) {
      final b = (await database.watchTotalOfWalletNoConversion(w.walletPk).first ?? 0) - holdUncounted(w.walletPk);
      total += b * amountRatioToPrimaryCurrencyGivenPk(aw, w.walletPk);
      lines.add("${w.name}: ${money(b, currency: w.currency)}");
    }
    await save("psBalancesTitle", "ps-widget-balances".tr());
    await save("psBalancesBig", money(total));
    await save("psBalancesLines", lines.take(6).join("\n"));

    // budget progress (pinned budgets)
    final budgets = await database.getAllPinnedBudgets().$2;
    final bl = <String>[];
    for (final b in budgets.take(4)) {
      final r = getBudgetDate(b, now);
      final cats = await database
          .watchTotalSpentInEachCategoryInTimeRangeFromCategories(
            allWallets: aw,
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
      final spent = cats.fold(0.0, (s, c) => s + c.total) * determineBudgetPolarity(b);
      final amount = budgetAmountToPrimaryCurrency(aw, b);
      bl.add("${b.name}: ${money(spent)} / ${money(amount)}" + (amount > 0 ? " (${(spent / amount * 100).round()}%)" : ""));
    }
    await save("psBudgetTitle", "ps-widget-budgets".tr());
    await save("psBudgetBig", bl.isEmpty ? "" : bl.first.split(": ").last);
    await save("psBudgetLines", bl.isEmpty ? "ps-widget-no-budgets".tr() : bl.join("\n"));

    for (final p in ["LeftToSpend", "Balances", "Budget"])
      await HomeWidget.updateWidget(qualifiedAndroidName: 'com.budget.tracker_app.${p}WidgetProvider');
  } catch (e) {
    print("PocketSafe widgets failed: $e");
  }
}
