import 'package:budget/pocketsafe/budgetCap.dart' show startBudgetCap;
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
// ones you save on the filled-in Add page become transactions. Nothing is added without the user's tap.
import 'package:budget/main.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/pocketsafe/shopCategories.dart';
import 'package:budget/pocketsafe/bankLink.dart' show startBankChecks;
import 'package:budget/pocketsafe/coverCheck.dart';
import 'package:budget/pocketsafe/lowBalance.dart';
import 'package:budget/pocketsafe/debts.dart';
import 'package:budget/widgets/navigationFramework.dart';
import 'package:budget/widgets/util/appLinks.dart';
import 'package:budget/pocketsafe/native.dart';
import 'package:budget/pocketsafe/recorded.dart';
import 'package:budget/pocketsafe/statementPage.dart' show openStatementCheck;
import 'package:budget/pocketsafe/caughtInfo.dart';
import 'package:budget/pocketsafe/autoFeatures.dart' show psRuleFor;
import 'package:budget/database/tables.dart';
import 'package:drift/drift.dart' hide Column;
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
  startBudgetCap();
  precacheCategoryIcons();
  Future.delayed(Duration(seconds: 5), () async {
    await refreshRollovers();
    await showMonthlySummary();
    await startShareInviteChecks();
    await psIrsReminder();
    await psRoundUpReminder();
    await runRepeatSplits();
    while (!entireAppLoaded) await Future.delayed(Duration(milliseconds: 500));
    startCoverCheck();
    startBankChecks();
  });
  pocketSafeChannel.setMethodCallHandler((call) async {
    if (call.method == "caughtChanged") syncCaught();
  });
  syncCaught();
}

Map<String, dynamic> psLearned(String key) => Map<String, dynamic>.from(appStateSettings[key] ?? {});
Map<String, dynamic> _learned(String key) => Map<String, dynamic>.from(appStateSettings[key] ?? {});
String? _card(Caught c) => caughtCard(c.text) == null ? null : "card:${caughtCard(c.text)}";

/** Params for Cashew's app-link "add transaction" code: the name you gave this shop before (else tidied), the
 * category you used for it, the account you used for this card or app, the time written in the text, and the
 * notification's own text as the note. */
Future<Map<String, String?>> caughtParams(Caught c) async {
  final String title = (c.named ? _learned("psCatchNames")[caughtKey(c.merchant)] : null) ?? tidyShop(c.merchant);
  final similar = await database.getSimilarAssociatedTitles(title: title, limit: 1, tryToCompleteSearch: true);
  final wallets = _learned("psCatchWallets");
  final rule = psRuleFor(title) ?? psRuleFor(c.text); // your "if this then that" rules win over what was learned
  final String? walletPk = rule?["walletPk"] ?? wallets[_card(c)] ?? wallets["app:${c.pkg}"];
  return {
    "title": title,
    "amount": (c.cents / 100).toString(),
    // A direct debit is still to come: scheduled for its day (today when the email didn't say; you can change it).
    if (c.isDebit) "type": "upcoming",
    "date": (c.isDebit ? (c.due ?? DateTime.now()).copyWith(hour: 12) : caughtTime(c.text, c.time)).toIso8601String(),
    "notes": c.text.trim(),
    if (rule?["categoryPk"] != null) "categoryPk": rule!["categoryPk"]
    // Balance Correction ("0") is never suggested: it would become a transfer to another account
    else if (similar.isNotEmpty && similar.first.category.categoryPk != "0") "categoryPk": similar.first.category.categoryPk,
    if (walletPk != null) "walletPk": walletPk,
  };
}

/** Adds the ones the old Add button left, and opens the Add page for the one you tapped (once the app has loaded). */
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
    if (edit != null) syncEdit(edit); // not awaited: the page stays open without holding up the next sync
    // A statement opened or shared from the email, or "Add" on "Your statement arrived" ("" = choose the file)
    final String? statement = await pocketSafeChannel.invokeMethod<String>("takeStatement");
    if (statement != null) openStatementCheck(context, path: statement.isEmpty ? null : statement);
  } finally {
    _syncing = false;
  }
}

/** Opens Cashew's normal Add page filled in with [params]; the transaction saved there, or null if closed without saving. */
Future<Transaction?> addViaPage(BuildContext context, Map<String, String?> params) async {
  final DateTime opened = DateTime.now().subtract(Duration(seconds: 1)); // the database keeps whole seconds
  await processAddTransactionRouteFromParams(context, params);
  return (database.select(database.transactions)
        ..where((t) => t.dateTimeModified.isBiggerOrEqualValue(opened))
        ..orderBy([(t) => OrderingTerm.asc(t.dateTimeModified)])
        ..limit(1))
      .getSingleOrNull();
}

/** Opens Cashew's add-transaction page filled in with the caught payment. Saved: done, and the account and shop name
 * you chose are learned for next time. Closed without saving: it stays waiting in Purchase catching. */
Future syncEdit(Caught c) async {
  final BuildContext? context = navigatorKey.currentContext;
  if (context == null) return;
  final params = await caughtParams(c);
  final recorded = await checkRecorded(context,
      cents: c.cents, date: DateTime.parse(params["date"]!), title: params["title"]!, note: c.text, charged: !c.isDebit);
  if (recorded == Recorded.used) await setCaughtState(c.id, "done");
  if (recorded != Recorded.add) return;
  final Transaction? saved = await addViaPage(context, params);
  if (saved == null) return;
  await setCaughtState(c.id, "done");
  final wallets = _learned("psCatchWallets")..["app:${c.pkg}"] = saved.walletFk;
  if (_card(c) != null) wallets[_card(c)!] = saved.walletFk;
  await updateSettings("psCatchWallets", wallets, updateGlobalState: false);
  if (c.named && saved.name.trim().isNotEmpty && saved.name != params["title"]) {
    await updateSettings("psCatchNames", _learned("psCatchNames")..[caughtKey(c.merchant)] = saved.name, updateGlobalState: false);
  }
}
