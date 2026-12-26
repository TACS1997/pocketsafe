// The real "not enough money" popup on a throwaway in-memory database, with made-up lines.
import 'package:budget/database/initializeDefaultDatabase.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/pages/addWalletPage.dart';
import 'package:budget/pocketsafe/coverCheck.dart';
import 'package:budget/struct/currencyFunctions.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/defaultPreferences.dart';
import 'package:budget/struct/languageMap.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/navigationFramework.dart' show entireAppLoaded, navigatorKey;
import 'package:budget/widgets/openPopup.dart' show RoutesToPopAfterDelete;
import 'package:budget/widgets/watchAllWallets.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    SharedPreferences.setMockInitialValues({});
    sharedPreferences = await SharedPreferences.getInstance();
    await EasyLocalization.ensureInitialized();
    await loadCurrencyJSON();
    await loadLanguageNamesJSON();
  });

  late String categoryPk;
  Future<void> addLine(String name, double amount, {bool paid = true}) async => await database.createOrUpdateTransaction(
      insert: true,
      Transaction(
          transactionPk: "-1", name: name, amount: amount, note: "", categoryFk: categoryPk, walletFk: "0", dateCreated: DateTime.now(),
          income: amount > 0, paid: paid, skipPaid: false, type: paid ? null : TransactionSpecialType.upcoming));

  Future<void> start(WidgetTester t) async {
    appStateSettings = await getDefaultPreferences();
    entireAppLoaded = true;
    database = FinanceDatabase(NativeDatabase.memory());
    await database.createOrUpdateWallet(defaultWallet());
    await database.createOrUpdateCategory(insert: true, TransactionCategory(categoryPk: "1", name: "Bills", dateCreated: DateTime(2026), order: 0, income: false));
    categoryPk = (await database.getAllCategories()).single.categoryPk;
    await addLine("Start", 100);
    await addLine("Insurance", -160, paid: false);
    rootBundle.clear();
    await t.pumpWidget(InitializeLocalizations(
      child: Builder(
        builder: (context) => MaterialApp(
          navigatorKey: navigatorKey,
          localizationsDelegates: context.localizationDelegates,
          supportedLocales: context.supportedLocales,
          locale: context.locale,
          builder: (_, child) => WatchSelectedWalletPk(child: WatchAllWallets(child: child!)),
          home: Text("home"),
        ),
      ),
    ));
    await t.runAsync(() => Future.delayed(Duration(milliseconds: 500)));
    await t.pumpAndSettle();
  }

  Future<void> check(WidgetTester t) async {
    checkCover(); // ends when the popup is closed
    await t.runAsync(() => Future.delayed(Duration(milliseconds: 200)));
    await t.pumpAndSettle();
  }

  final popup = find.textContaining("Insurance");

  testWidgets("warns once a day, and again when it was covered in between", (t) async {
    await start(t);
    await check(t);
    expect(find.text("Not enough money"), findsOneWidget);
    expect(popup, findsOneWidget);
    expect(find.textContaining("60"), findsWidgets); // what's missing
    await t.tap(find.text("OK"));
    await t.pumpAndSettle();
    await check(t);
    expect(popup, findsNothing);

    await addLine("Salary", 500);
    await check(t);
    expect(popup, findsNothing);
    await addLine("Shopping", -500);
    await check(t);
    expect(popup, findsOneWidget);
    await t.tap(find.text("OK")); // left open, the next test's check would wait for it
    await t.pumpAndSettle();
    await t.pumpWidget(SizedBox());
    await t.pump(Duration(seconds: 10));
  });

  testWidgets("turned off for the account on its page, it says nothing until turned on again", (t) async {
    await start(t);
    final wallet = (await database.getAllWallets()).single;
    navigatorKey.currentState!.push(MaterialPageRoute(
        builder: (_) => AddWalletPage(routesToPopAfterDelete: RoutesToPopAfterDelete.None, wallet: wallet)));
    await t.pumpAndSettle();
    final row = find.text("Warn when a scheduled payment isn't covered");
    await t.scrollUntilVisible(row, 200, scrollable: find.byType(Scrollable).first);
    await t.tap(row);
    await t.pumpAndSettle();
    expect(coverOn(wallet.walletPk), false);
    await check(t);
    expect(popup, findsNothing);
    await t.tap(row);
    await t.pumpAndSettle();
    await check(t);
    expect(popup, findsOneWidget);
    await t.tap(find.text("OK")); // left open, the next test's check would wait for it
    await t.pumpAndSettle();
    await t.pumpWidget(SizedBox());
    await t.pump(Duration(seconds: 10));
  });

  testWidgets("turned off, it says nothing", (t) async {
    await start(t);
    appStateSettings["psFeatures"] = {"coverCheck": false};
    await check(t);
    expect(popup, findsNothing);
    appStateSettings["psFeatures"] = {};
    await check(t);
    expect(popup, findsOneWidget); // it was the switch that kept it quiet
    await t.tap(find.text("OK"));
    await t.pumpAndSettle();
    await t.pumpWidget(SizedBox());
    await t.pump(Duration(seconds: 10));
  });
}
