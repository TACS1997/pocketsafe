// PocketSafe: a budget never allows more than the money there is, minus what's scheduled to be paid before payday.
// Feature "budgetCap" (on); psCapWallets = [walletPk] that count as "the money there is" (starts with the selected
// account); psCapOff = [budgetPk] of the budgets it's turned off for.
import 'dart:async';
import 'dart:math' as math;

import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart' show convertToMoney, getBudgetDate, pushRoute;
import 'package:budget/pocketsafe/features.dart';
import 'package:budget/pocketsafe/insights.dart' show leftUntilPayday;
import 'package:budget/pocketsafe/psData.dart';
import 'package:budget/struct/currencyFunctions.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/navigationFramework.dart' show entireAppLoaded, navigatorKey;
import 'package:budget/widgets/settingsContainers.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

/// Money left in the chosen accounts until payday, in the main currency. Null = not known yet, nothing is limited.
final moneyFree = ValueNotifier<double?>(null);

/// Above the app's pages: the budgets on screen redraw when the money changes.
class MoneyFree extends InheritedNotifier<ValueNotifier<double?>> {
  MoneyFree({required super.child, super.key}) : super(notifier: moneyFree);
}

/// What was spent already left the accounts, so the limit is that plus the money still free. Never raises [amount].
double capAmount(double amount, double spent, double? free) => free == null ? amount : math.min(amount, spent + math.max(0, free));

bool capOn(String budgetPk) => !((appStateSettings["psCapOff"] ?? []) as List).contains(budgetPk);

Future setCapOn(String budgetPk, bool on) => updateSettings(
    "psCapOff", [...((appStateSettings["psCapOff"] ?? []) as List).where((pk) => pk != budgetPk), if (!on) budgetPk],
    updateGlobalState: true);

/// [amount], or less when the money doesn't reach it. Only in the period going on now.
double cappedBudget(Budget b, double amount, double spent, DateTimeRange range, {BuildContext? context}) {
  context?.dependOnInheritedWidgetOfExactType<MoneyFree>();
  final now = DateTime.now();
  final current = !range.start.isAfter(now) && DateTime(range.end.year, range.end.month, range.end.day + 1).isAfter(now);
  return !current || b.income || !psOn("budgetCap") || !capOn(b.budgetPk) ? amount : capAmount(amount, spent, moneyFree.value);
}

/// Why the limit is lower than the budget; nothing when it isn't.
class CapNote extends StatelessWidget {
  const CapNote({required this.budget, required this.spent, required this.range, required this.color, super.key});
  final Budget budget;
  final double spent;
  final DateTimeRange range;
  final Color color;
  @override
  Widget build(BuildContext context) {
    final wallets = Provider.of<AllWallets>(context);
    final amount = budgetAmountToPrimaryCurrency(wallets, budget);
    if (amount - cappedBudget(budget, amount, spent, range, context: context) < 0.005) return SizedBox.shrink();
    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(horizontal: 6, vertical: 2),
      child: TextFont(
        text: "ps-cap-note".tr(namedArgs: {"amount": convertToMoney(wallets, amount)}),
        fontSize: 13,
        maxLines: 3,
        textAlign: TextAlign.center,
        textColor: color,
      ),
    );
  }
}

Timer? _soon;

void startBudgetCap() {
  psDataVersion.addListener(refreshMoneyFree);
  AppLifecycleListener(onResume: refreshMoneyFree); // another day may have passed
  refreshMoneyFree();
}

/// One reading for a run of changes.
void refreshMoneyFree() {
  _soon?.cancel();
  _soon = Timer(Duration(milliseconds: 300), readMoneyFree);
}

Future readMoneyFree() async {
  final context = navigatorKey.currentContext;
  if (!entireAppLoaded || context == null) {
    _soon = Timer(Duration(milliseconds: 500), readMoneyFree);
    return;
  }
  if (appStateSettings["psCapWallets"] == null)
    await updateSettings("psCapWallets", [appStateSettings["selectedWalletPk"]], updateGlobalState: false);
  final chosen = appStateSettings["psCapWallets"] as List;
  final data = await psData();
  double? free;
  for (final w in data.wallets) {
    if (!chosen.contains(w.walletPk)) continue;
    final left = await leftUntilPayday(data, w, DateTime.now());
    if (!context.mounted) return;
    free = (free ?? 0) + left * amountRatioToPrimaryCurrencyGivenPk(Provider.of<AllWallets>(context, listen: false), w.walletPk);
  }
  moneyFree.value = free; // none of the accounts exists any more: nothing to limit by
}

/// Settings → Budgets: the switch and which accounts count.
List<Widget> budgetCapRows(BuildContext context) {
  final chosen = (appStateSettings["psCapWallets"] ?? [appStateSettings["selectedWalletPk"]]) as List;
  final names = [for (final w in Provider.of<AllWallets>(context).list) if (chosen.contains(w.walletPk)) w.name];
  return [
    SettingsContainerSwitch(
      title: "ps-f-budgetCap".tr(),
      description: "ps-f-budgetCap-desc".tr(),
      icon: Icons.vertical_align_top_rounded,
      initialValue: psOn("budgetCap"),
      onSwitched: (v) async {
        await setPsOn("budgetCap", v);
        refreshMoneyFree();
      },
    ),
    if (psOn("budgetCap"))
      SettingsContainer(
        title: "ps-cap-accounts".tr(),
        description: names.isEmpty ? "ps-cap-none".tr() : names.join(", "),
        icon: Icons.account_balance_wallet_rounded,
        afterWidget: Icon(Icons.chevron_right_rounded),
        onTap: () => pushRoute(context, CapAccountsPage()),
      ),
  ];
}

class CapAccountsPage extends StatelessWidget {
  const CapAccountsPage({super.key});
  @override
  Widget build(BuildContext context) {
    List chosen() => (appStateSettings["psCapWallets"] ?? [appStateSettings["selectedWalletPk"]]) as List;
    return PageFramework(
      title: "ps-cap-accounts".tr(),
      dragDownToDismiss: true,
      horizontalPaddingConstrained: true,
      listWidgets: [
        Padding(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 18, vertical: 8),
          child: TextFont(text: "ps-cap-accounts-desc".tr(), fontSize: 15, maxLines: 10),
        ),
        for (final w in Provider.of<AllWallets>(context).list)
          SettingsContainerSwitch(
            key: ValueKey(w.walletPk),
            title: w.name,
            icon: Icons.account_balance_wallet_rounded,
            initialValue: chosen().contains(w.walletPk),
            onSwitched: (on) async {
              await updateSettings("psCapWallets", [...chosen().where((pk) => pk != w.walletPk), if (on) w.walletPk], updateGlobalState: true);
              refreshMoneyFree();
            },
          ),
        SizedBox(height: 40),
      ],
    );
  }
}
