// PocketSafe: warns when an account won't have the money for a scheduled payment, up to payday (or the month's end).
// Feature "coverCheck"; psCoverNotify = also a phone notification when the app isn't on screen;
// psCoverOff = [walletPk] of the accounts turned off on their own page;
// psCoverWarned = {walletPk: "payment|its day|today"}: each payment once a day, and again if it was covered meanwhile.
import 'dart:async';

import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/pocketsafe/features.dart';
import 'package:budget/pocketsafe/holds.dart' show holdUncounted;
import 'package:budget/pocketsafe/insights.dart' show repeatDays, scheduledOf;
import 'package:budget/pocketsafe/insightsLogic.dart';
import 'package:budget/pocketsafe/psData.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/notificationsGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/navigationFramework.dart' show entireAppLoaded, navigatorKey;
import 'package:budget/widgets/openPopup.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:intl/intl.dart' as intl;
import 'package:provider/provider.dart';

bool coverOn(String walletPk) => !((appStateSettings["psCoverOff"] ?? []) as List).contains(walletPk);

Future setCoverOn(String walletPk, bool on) => updateSettings(
    "psCoverOff", [...((appStateSettings["psCoverOff"] ?? []) as List).where((pk) => pk != walletPk), if (!on) walletPk],
    updateGlobalState: false);

/// The first payment of each account that its money doesn't cover.
Future<Map<TransactionWallet, Uncovered>> uncoveredPayments(DateTime now) async {
  final data = await psData();
  final until = beforePayday(appStateSettings["psPayday"] ?? 0, now);
  final out = <TransactionWallet, Uncovered>{};
  for (final w in data.wallets) {
    if (w.walletPk == appStateSettings["psPartnerWallet"]) continue; // other people's lines
    if (!coverOn(w.walletPk)) continue;
    final lines = [
      for (final t in scheduledOf(data, w.walletPk))
        Line(t.name.trim().isEmpty ? data.categories[t.categoryFk]?.name ?? "" : t.name, t.amount, t.dateCreated,
            paid: false, repeatDays: repeatDays(t), wallet: t.transactionPk)
    ];
    if (lines.every((l) => l.amount >= 0)) continue;
    final balance = (await database.watchTotalOfWalletNoConversion(w.walletPk).first ?? 0) - holdUncounted(w.walletPk);
    final u = firstUncovered(balance, lines, now, until);
    if (u != null) out[w] = u;
  }
  return out;
}

bool _running = false;
Timer? _soon;

/// After the app has loaded: now, after every change to the transactions, and when the app comes back to the screen.
void startCoverCheck() {
  void soon() {
    _soon?.cancel();
    _soon = Timer(Duration(seconds: 2), checkCover); // one check for a run of changes
  }

  psDataVersion.addListener(soon);
  AppLifecycleListener(onResume: soon);
  soon();
}

Future checkCover() async {
  final context = navigatorKey.currentContext;
  if (_running || !psOn("coverCheck") || context == null || !entireAppLoaded) return;
  _running = true;
  try {
    final now = DateTime.now();
    final found = await uncoveredPayments(now);
    final before = Map<String, dynamic>.from(appStateSettings["psCoverWarned"] ?? {});
    String day(DateTime d) => "${d.year}-${d.month}-${d.day}";
    final warned = {for (final e in found.entries) e.key.walletPk: "${e.value.line.wallet}|${day(e.value.day)}|${day(now)}"};
    final fresh = [for (final e in found.entries) if (before[e.key.walletPk] != warned[e.key.walletPk]) e];

    final onScreen = WidgetsBinding.instance.lifecycleState != AppLifecycleState.paused &&
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.hidden;
    // Not told now: left for the popup when the app is back.
    if (fresh.isNotEmpty && !onScreen && appStateSettings["psCoverNotify"] == false) return;
    if (!context.mounted) return;
    if (before.toString() != warned.toString()) await updateSettings("psCoverWarned", warned, updateGlobalState: false);
    if (fresh.isEmpty) return;

    final wallets = Provider.of<AllWallets>(context, listen: false);
    String money(TransactionWallet w, double v) => convertToMoney(wallets, v, currencyKey: w.currency, addCurrencyName: false);
    final text = [
      for (final e in fresh)
        "ps-cover-body".tr(namedArgs: {
          "name": e.value.line.title,
          "amount": money(e.key, e.value.line.amount.abs()),
          "day": intl.DateFormat.MMMd(context.locale.toString()).format(e.value.day),
          "account": e.key.name,
          "missing": money(e.key, e.value.missing),
        })
    ].join("\n\n");
    if (onScreen) {
      await openPopup(
        context,
        icon: Icons.account_balance_wallet_rounded,
        title: "ps-cover-title".tr(),
        description: text,
        onSubmit: () => popRoute(context),
        onSubmitLabel: "ok".tr(),
      );
    } else {
      await flutterLocalNotificationsPlugin.show(
        79000,
        "ps-cover-title".tr(),
        text,
        NotificationDetails(
          android: AndroidNotificationDetails("coverCheck", "ps-f-coverCheck".tr(),
              importance: Importance.high, priority: Priority.high, styleInformation: BigTextStyleInformation(text)),
        ),
      );
    }
  } finally {
    _running = false;
  }
}
