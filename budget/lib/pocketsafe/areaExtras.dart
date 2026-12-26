// PocketSafe: the new rows each Settings area shows (hidden when switched off in Features).
import 'package:budget/pocketsafe/budgetCap.dart';
import 'package:budget/functions.dart' show pushRoute;
import 'package:budget/pocketsafe/analysisPages.dart' show psBudgetsRows;
import 'package:budget/pocketsafe/autoSettings.dart';
import 'package:budget/pocketsafe/irs.dart';
import 'package:budget/pocketsafe/repeatSplits.dart';
import 'package:budget/pocketsafe/settle.dart' show psSettleRows;
import 'package:budget/pocketsafe/features.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/settingsContainers.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// The same on/off switch as in Features, shown where it belongs.
Widget psFeatureSwitch(String key, IconData icon) => SettingsContainerSwitch(
      title: "ps-f-$key".tr(),
      description: "ps-f-$key-desc".tr(),
      icon: icon,
      initialValue: psOn(key),
      onSwitched: (v) => setPsOn(key, v),
    );

List<Widget> psTransactionsAreaExtras(BuildContext context) => [
      ...psRulesRows(context),
      if (psOn("irs"))
        SettingsContainer(
          title: "ps-f-irs".tr(),
          description: "ps-f-irs-desc".tr(),
          icon: Icons.receipt_long_rounded,
          afterWidget: Icon(Icons.chevron_right_rounded),
          onTap: () => pushRoute(context, IrsPage()),
        ),
      if (psOn("repeatingSplits") && repeatSplits().isNotEmpty)
        SettingsContainer(
          title: "ps-f-repeatingSplits".tr(),
          description: "ps-f-repeatingSplits-desc".tr(),
          icon: Icons.repeat_rounded,
          afterWidget: Icon(Icons.chevron_right_rounded),
          onTap: () => pushRoute(context, RepeatSplitsPage()),
        ),
      psFeatureSwitch("categoryFirst", Icons.category_rounded),
      psFeatureSwitch("receiptQr", Icons.qr_code_scanner_rounded),
      psFeatureSwitch("mbRefs", Icons.pin_rounded),
    ];
List<Widget> psBudgetsAreaExtras(BuildContext context) => [
      SettingsHeader(title: "ps-area-more".tr()),
      ...psBudgetsRows(context),
      ...budgetCapRows(context),
      psFeatureSwitch("goalMonthly", Icons.savings_rounded),
      psFeatureSwitch("budgetSuggest", Icons.auto_graph_rounded),
    ];
List<Widget> psAutomaticAreaExtras(BuildContext context) => [...psAutomaticRows(context)];
List<Widget> psAlertsAreaExtras(BuildContext context) => [
      psFeatureSwitch("duplicates", Icons.content_copy_rounded),
      psFeatureSwitch("unusual", Icons.warning_amber_rounded),
      psFeatureSwitch("priceRise", Icons.trending_up_rounded),
      psFeatureSwitch("coverCheck", Icons.account_balance_wallet_rounded),
      if (psOn("coverCheck"))
        SettingsContainerSwitch(
          title: "ps-cover-notify".tr(),
          description: "ps-cover-notify-desc".tr(),
          icon: Icons.notifications_active_rounded,
          initialValue: appStateSettings["psCoverNotify"] != false,
          onSwitched: (v) => updateSettings("psCoverNotify", v, updateGlobalState: false),
        ),
    ];
List<Widget> psSharingAreaExtras(BuildContext context) => [
      if (psOn("settleUp")) ...[SettingsHeader(title: "ps-f-settleUp".tr()), ...psSettleRows(context)],
    ];
