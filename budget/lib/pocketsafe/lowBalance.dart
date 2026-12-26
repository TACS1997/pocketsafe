import 'dart:async';

import 'package:budget/functions.dart' show psMask, psPrivate;
import 'package:budget/database/tables.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/notificationsGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// PocketSafe: per-account "warn me below €X". Settings: psLowBalance = {walletPk: limit},
/// psLowBalanceWarned = [walletPk] (warned once until the balance is back above the limit).
Map<String, double> lowBalanceLimits() => {
      for (final e in Map<String, dynamic>.from(appStateSettings["psLowBalance"] ?? {}).entries)
        e.key: (e.value as num).toDouble()
    };

Future setLowBalanceLimit(String walletPk, double? limit) async {
  final limits = lowBalanceLimits();
  if (limit == null) {
    limits.remove(walletPk);
  } else {
    limits[walletPk] = limit;
  }
  await updateSettings("psLowBalance", limits, updateGlobalState: false);
  watchLowBalances();
}

final List<StreamSubscription> _subs = [];

/// (Re)starts one balance watcher per account that has a limit.
Future watchLowBalances() async {
  for (final s in _subs) {
    await s.cancel();
  }
  _subs.clear();
  final limits = lowBalanceLimits();
  if (limits.isEmpty) return;
  final List<TransactionWallet> wallets = await database.getAllWallets();
  for (final w in wallets.where((w) => limits.containsKey(w.walletPk))) {
    _subs.add(database.watchTotalOfWalletNoConversion(w.walletPk).listen((total) {
      checkLowBalance(w, total ?? 0, lowBalanceLimits()[w.walletPk]);
    }));
  }
}

Future checkLowBalance(TransactionWallet w, double balance, double? limit) async {
  if (limit == null) return;
  final warned = List<String>.from(appStateSettings["psLowBalanceWarned"] ?? []);
  if (balance >= limit) {
    if (warned.remove(w.walletPk)) await updateSettings("psLowBalanceWarned", warned, updateGlobalState: false);
    return;
  }
  if (warned.contains(w.walletPk)) return;
  warned.add(w.walletPk);
  await updateSettings("psLowBalanceWarned", warned, updateGlobalState: false);
  await flutterLocalNotificationsPlugin.show(
    71000 + w.walletPk.hashCode % 1000,
    "ps-low-balance-title".tr(namedArgs: {"account": w.name}),
    "ps-low-balance-body".tr(namedArgs: {
      "balance": (psPrivate ? psMask : balance.toStringAsFixed(2)) + " " + (w.currency ?? "").toUpperCase(),
      "limit": limit.toStringAsFixed(2) + " " + (w.currency ?? "").toUpperCase(),
    }),
    NotificationDetails(
      android: AndroidNotificationDetails("lowBalance", "Low balance",
          importance: Importance.high, priority: Priority.high),
    ),
  );
}
