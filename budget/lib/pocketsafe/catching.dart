import 'package:budget/pocketsafe/repeatSplits.dart' show runRepeatSplits;
import 'package:budget/pocketsafe/irs.dart' show psIrsReminder;
import 'package:budget/pocketsafe/autoSettings.dart' show psRoundUpReminder;
import 'package:budget/pocketsafe/shareInvites.dart';
import 'package:budget/pocketsafe/insights.dart';
import 'package:budget/pocketsafe/sharing.dart';
import 'package:budget/pocketsafe/splitLoans.dart';
import 'package:budget/struct/iconObjects.dart';
import 'package:flutter/scheduler.dart';
// PocketSafe purchase catching (not in Cashew): the native listener reads payment notifications; here the
// confirmed ones (Add / Edit) become transactions. Nothing is added without the user's tap.
import 'package:budget/main.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/pocketsafe/shopCategories.dart';
import 'package:budget/pocketsafe/lowBalance.dart';
import 'package:budget/pocketsafe/debts.dart';
import 'package:budget/widgets/navigationFramework.dart';
import 'package:budget/widgets/util/appLinks.dart';
import 'package:budget/pocketsafe/native.dart';
import 'package:flutter/material.dart';

bool _syncing = false;

/** PocketSafe defaults that also apply to phones that already have saved settings (once each). */
bool _seeding = false;
void applyPocketSafeDefaults() {
  translateDefaultCategoryNames().catchError((e) => print("PocketSafe category names: $e"));
  if (appStateSettings["psDefaults1"] != true) {
    updateSettings("forceSmallHeader", true, updateGlobalState: true);
    updateSettings("psDefaults1", true, updateGlobalState: false);
  }
  if (appStateSettings["psDefaults2"] != true) {
    updateSettings("showFAQAndHelpLink", false, updateGlobalState: false);
    updateSettings("showBillSplitterShortcut", true, updateGlobalState: false);
    updateSettings("psDefaults2", true, updateGlobalState: false);
  }
  if (appStateSettings["psDefaults3"] != true && !_seeding) {
    _seeding = true;
    seedShopCategories().then((done) {
      if (done) updateSettings("psDefaults3", true, updateGlobalState: false);
    }).catchError((e) => print("PocketSafe seeding: $e")).whenComplete(() => _seeding = false);
  }
}

/// Diagnostics build only (--dart-define=PS_FRAMELOG=true): logs slow frames to logcat as "PSFRAME".
void logSlowFrames() {
  if (!const bool.fromEnvironment("PS_FRAMELOG")) return;
  SchedulerBinding.instance.addTimingsCallback((timings) {
    for (final t in timings) {
      if (t.totalSpan.inMilliseconds > 8 /* 120 Hz frame budget */)
        print("PSFRAME total=${t.totalSpan.inMilliseconds} build=${t.buildDuration.inMilliseconds} raster=${t.rasterDuration.inMilliseconds}");
    }
  });
}

/// Decodes the 277 category icons in the background after start-up, a few per frame, so the icon picker and
/// category grids open without decoding them all at once (that was the lag when icons open).
Future precacheCategoryIcons() async {
  await Future.delayed(Duration(seconds: 6));
  final BuildContext? c = navigatorKey.currentContext;
  if (c == null) return;
  for (final i in iconObjects) {
    if (!c.mounted) return;
    await precacheImage(AssetImage("assets/categories/" + i.icon), c);
    await Future.delayed(Duration(milliseconds: 8));
  }
}

void initPocketSafeCatching() {
  logSlowFrames();
  applyPocketSafeDefaults();
  watchLowBalances();
  watchDebtLoans();
  migrateOldSplits();
  startSharingSync();
  precacheCategoryIcons();
  Future.delayed(Duration(seconds: 5), () async {
    await refreshRollovers();
    await showMonthlySummary();
    await startShareInviteChecks();
    await psIrsReminder();
    await psRoundUpReminder();
    await runRepeatSplits();
  });
  pocketSafeChannel.setMethodCallHandler((call) async {
    if (call.method == "caughtChanged") syncCaught();
  });
  syncCaught();
}

/** Params for Cashew's app-link "add transaction" code, with the category you used last time for this shop. */
Future<Map<String, String?>> caughtParams(Caught c) async {
  final similar = await database.getSimilarAssociatedTitles(title: c.merchant, limit: 1, tryToCompleteSearch: true);
  return {
    "title": c.merchant,
    "amount": (c.cents / 100).toString(),
    "date": c.time.toIso8601String(),
    if (similar.isNotEmpty) "categoryPk": similar.first.category.categoryPk,
  };
}

/** Adds the ones you tapped Add on, and opens the one you tapped Edit on (once the app has fully loaded). */
Future syncCaught() async {
  if (_syncing) return;
  _syncing = true;
  try {
    for (int i = 0; i < 40 && (!entireAppLoaded || navigatorKey.currentContext == null); i++) {
      await Future.delayed(Duration(milliseconds: 250));
    }
    final BuildContext? context = navigatorKey.currentContext;
    if (context == null) return;
    final List<Caught> all = await nativeCaught();
    for (final Caught c in all.where((c) => c.state == "add")) {
      final result = await processAddTransactionFromParams(context, await caughtParams(c));
      // No category chosen (new shop and the user closed the picker): it stays waiting in Purchase catching.
      await setCaughtState(c.id, result != null ? "done" : "new");
    }
    final int? editId = await takeCaughtEdit();
    final Caught? edit = all.where((c) => c.id == editId).firstOrNull;
    if (edit != null) {
      await setCaughtState(edit.id, "done");
      await syncEdit(edit);
    }
  } finally {
    _syncing = false;
  }
}

/** Opens Cashew's add-transaction page filled in with the caught payment, to check or change it before saving. */
Future syncEdit(Caught c) async {
  final BuildContext? context = navigatorKey.currentContext;
  if (context == null) return;
  await processAddTransactionRouteFromParams(context, await caughtParams(c));
}
