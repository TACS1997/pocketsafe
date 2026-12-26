// PocketSafe: "Share with CavyLife". CavyLife's shopping list compares its total with what is left here.
// psShareCavy = ids shared: "left" (left to spend) or a budget's pk; none by default. The amounts are written with the
// widgets' data (psWidgets.dart) and given out by ShareProvider.kt, only to CavyLife.
import 'dart:convert';

import 'package:budget/database/tables.dart';
import 'package:budget/pocketsafe/psWidgets.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/settingsContainers.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:home_widget/home_widget.dart';

List<String> sharedWithCavy() => List<String>.from(appStateSettings["psShareCavy"] ?? []);

/// Budgets with something to spend: not the archived ones, nor the ones that count income.
bool shareableBudget(Budget b) => !b.archived && !b.income;

/// What CavyLife gets. [left]: id → (name, amount, currency code), whatever could be worked out; only the chosen ones leave.
String shareJson(List<String> chosen, Map<String, (String, double, String)> left, DateTime now) => jsonEncode([
      for (final id in chosen)
        if (left[id] case (final name, final amount, final currency))
          {"id": id, "name": name, "left": (amount * 100).round() / 100, "currency": currency.toUpperCase(), "at": now.millisecondsSinceEpoch},
    ]);

class ShareCavyPage extends StatelessWidget {
  const ShareCavyPage({super.key});

  Future _set(String id, bool on) async {
    await updateSettings("psShareCavy", [...sharedWithCavy().where((e) => e != id), if (on) id], updateGlobalState: false);
    // Turned off: gone at once, even if the amounts below can't be worked out now.
    if (!on) await HomeWidget.saveWidgetData<String>("psShareCavy", "[]");
    await psUpdateInfoWidgets();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Budget>>(
        future: database.getAllBudgets(),
        builder: (context, snap) => PageFramework(
          title: "ps-cavy-title".tr(),
          dragDownToDismiss: true,
          horizontalPaddingConstrained: true,
          listWidgets: [
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 18, end: 18, bottom: 12),
              child: TextFont(text: "ps-cavy-explain".tr(), fontSize: 14, maxLines: 12),
            ),
            if (snap.hasData) ...[
              _row("left", "ps-f-leftToSpend".tr(), Icons.account_balance_wallet_rounded),
              for (final b in snap.data!.where(shareableBudget)) _row(b.budgetPk, b.name, Icons.donut_small_rounded),
            ],
            SizedBox(height: 40),
          ],
        ),
      );

  Widget _row(String id, String name, IconData icon) => SettingsContainerSwitch(
        key: ValueKey(id),
        title: name,
        icon: icon,
        initialValue: sharedWithCavy().contains(id),
        onSwitched: (v) => _set(id, v),
      );
}
