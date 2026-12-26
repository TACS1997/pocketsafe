// The real budget card on a throwaway in-memory database, with made-up lines: €300 budget, less money than that.
import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:budget/database/initializeDefaultDatabase.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/pocketsafe/budgetCap.dart';
import 'package:budget/struct/currencyFunctions.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/defaultPreferences.dart';
import 'package:budget/struct/languageMap.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/budgetContainer.dart';
import 'package:budget/widgets/navigationFramework.dart' show entireAppLoaded, navigatorKey;
import 'package:budget/widgets/watchAllWallets.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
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

  test("the limit is what was spent plus what's free, never above the budget or below what was spent", () {
    expect(capAmount(300, 0, 87), 87);
    expect(capAmount(300, 50, 87), 137); // 87 still to spend: the 50 already left the account
    expect(capAmount(300, 250, 87), 300);
    expect(capAmount(300, 40, -20), 40); // bills take more than there is: nothing left
    expect(capAmount(300, 350, 0), 300); // already over the budget
    expect(capAmount(300, 0, null), 300);
  });

  testWidgets("€300 budget, €87 in the account, €20 still to pay: €67 left", (t) async {
    appStateSettings = await getDefaultPreferences();
    appStateSettings["showTotalSpentForBudget"] = false;
    entireAppLoaded = true;
    database = FinanceDatabase(NativeDatabase.memory());
    await database.createOrUpdateWallet(defaultWallet());
    await database.createOrUpdateWallet(insert: true, defaultWallet().copyWith(walletPk: "savings", name: "Savings"));
    await database.createOrUpdateCategory(insert: true, TransactionCategory(categoryPk: "1", name: "Food", dateCreated: DateTime(2026), order: 0, income: false));
    final category = (await database.getAllCategories()).single.categoryPk;
    final savings = (await database.getAllWallets()).firstWhere((w) => w.name == "Savings").walletPk;
    Future add(double amount, {bool paid = true, String wallet = "0"}) async => await database.createOrUpdateTransaction(
        insert: true,
        Transaction(
            transactionPk: "-1", name: "x", amount: amount, note: "", categoryFk: category, walletFk: wallet, dateCreated: DateTime.now(),
            income: amount > 0, paid: paid, skipPaid: false, type: paid ? null : TransactionSpecialType.upcoming));
    await add(100);
    await add(-13);
    await add(-20, paid: false);
    await add(5000, wallet: savings); // not chosen: doesn't raise the limit
    final now = DateTime.now();
    final budget = Budget(
        budgetPk: "b", name: "Month", amount: 300, startDate: DateTime(now.year, now.month), endDate: DateTime(now.year, now.month),
        income: false, archived: false, addedTransactionsOnly: false, periodLength: 1, reoccurrence: BudgetReoccurence.monthly,
        dateCreated: now, pinned: true, order: 0, walletFk: "0", isAbsoluteSpendingLimit: false,
        budgetTransactionFilters: [BudgetTransactionFilters.defaultBudgetTransactionFilters]);
    rootBundle.clear();
    t.view.physicalSize = Size(1080, 2340);
    t.view.devicePixelRatio = 2.6;
    addTearDown(t.view.reset);
    await t.pumpWidget(InitializeLocalizations(
      child: Builder(
        builder: (context) => MaterialApp(
          navigatorKey: navigatorKey,
          localizationsDelegates: context.localizationDelegates,
          supportedLocales: context.supportedLocales,
          locale: context.locale,
          builder: (_, child) => WatchSelectedWalletPk(child: WatchAllWallets(child: MoneyFree(child: child!))),
          home: Scaffold(body: ListView(children: [BudgetContainer(budget: budget)])),
        ),
      ),
    ));
    Future settle() async {
      for (var i = 0; i < 5; i++) {
        await t.runAsync(() => Future.delayed(Duration(milliseconds: 100)));
        await t.pump(Duration(seconds: 1));
      }
    }

    await settle();
    expect(find.textContaining("287"), findsWidgets); // not known yet: as before
    readMoneyFree(); // answered while pumping: the database lives in the test clock
    await settle();
    expect(moneyFree.value, closeTo(67, 0.001));
    expect(find.textContaining("67"), findsWidgets);
    expect(find.textContaining("The budget is"), findsOneWidget);
    if (Platform.environment["PS_SHOTS"] != null) {
      final image = await t.runAsync(() => (t.firstRenderObject(find.byType(RepaintBoundary)) as RenderRepaintBoundary).toImage());
      final png = await t.runAsync(() => image!.toByteData(format: ImageByteFormat.png));
      File("${Platform.environment["PS_SHOTS"]}/cap.png")
        ..createSync(recursive: true)
        ..writeAsBytesSync(png!.buffer.asUint8List());
    }

    await setCapOn("b", false);
    expect(cappedBudget(budget, 300, 13, DateTimeRange(start: now.subtract(Duration(days: 1)), end: now)), 300);
    await setCapOn("b", true);
    // a period that's over keeps its own limit
    expect(cappedBudget(budget, 300, 13, DateTimeRange(start: DateTime(2020), end: DateTime(2020, 1, 31))), 300);
    await t.pumpWidget(SizedBox());
    await t.pump(Duration(seconds: 3));
  });
}
