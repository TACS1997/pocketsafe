// The real "Already recorded?" question on a throwaway in-memory database, with made-up lines.
import 'package:budget/database/initializeDefaultDatabase.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/pocketsafe/recorded.dart';
import 'package:budget/pocketsafe/statementMatch.dart';
import 'package:budget/struct/currencyFunctions.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/defaultPreferences.dart';
import 'package:budget/struct/languageMap.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/navigationFramework.dart' show snackbarKey;
import 'package:budget/widgets/globalSnackbar.dart';
import 'package:budget/widgets/navigationFramework.dart' show entireAppLoaded, navigatorKey;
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
    rootBundle.clear();
    await t.pumpWidget(InitializeLocalizations(
      child: Builder(
        builder: (context) => MaterialApp(
          navigatorKey: navigatorKey,
          localizationsDelegates: context.localizationDelegates,
          supportedLocales: context.supportedLocales,
          locale: context.locale,
          builder: (_, child) => WatchSelectedWalletPk(child: WatchAllWallets(child: Stack(children: [child!, GlobalSnackbar(key: snackbarKey)]))),
          home: Text("home"),
        ),
      ),
    ));
    await t.runAsync(() => Future.delayed(Duration(milliseconds: 500)));
    await t.pumpAndSettle();
  }

  Recorded? answer;
  Future<void> ask(WidgetTester t, int cents, String title, {String note = "Bread 1,99"}) async {
    answer = null;
    checkRecorded(navigatorKey.currentContext!, cents: cents, date: DateTime.now(), title: title, note: note).then((v) => answer = v);
    await t.runAsync(() => Future.delayed(Duration(milliseconds: 200)));
    await t.pumpAndSettle();
  }
  Future<void> press(WidgetTester t, String text) async {
    await t.tap(find.text(text));
    await t.runAsync(() => Future.delayed(Duration(milliseconds: 300)));
    await t.pumpAndSettle();
  }
  Future<List<Transaction>> lines() => database.select(database.transactions).get();
  Future<void> end(WidgetTester t) async {
    await t.pump(Duration(seconds: 5)); // the message at the top goes away by itself
    await t.pumpAndSettle();
    await t.pumpWidget(SizedBox());
    await t.pump(Duration(seconds: 10));
  }

  test("which lines a purchase could already be", () {
    final day = DateTime(2026, 12, 20);
    AppEntry<String> e(String title, int cents, int daysAgo, {bool paid = true}) =>
        AppEntry(title, day.subtract(Duration(days: daysAgo)), cents, title, paid: paid);
    List<String> of(int cents, List<AppEntry<String>> app) =>
        [for (final c in purchaseCandidates(StatementRow(day, "Mercado Azul", "Mercado Azul", cents), app)) c.item];
    expect(of(-500, [e("Other", -500, 3)]), ["Other"]); // same amount, another name
    expect(of(-500, [e("Other", -500, 4)]), isEmpty);
    expect(of(-500, [e("Mercado", -700, 1)]), ["Mercado"]); // same shop, another amount
    expect(of(-500, [e("Mercado", -700, 2)]), isEmpty);
    expect(of(-500, [e("Refund", 500, 0), e("Other", -700, 0)]), isEmpty);
    expect(of(-500, [e("Mercado", -510, 6, paid: false)]), ["Mercado"]); // scheduled
    expect(of(0, [e("Mercado", -700, 0), e("Mercado", 700, 0)]), ["Mercado"]); // amount not known
    expect(of(-500, [e("Mercado", -700, 0), e("Other", -500, 0)]), ["Other", "Mercado"]); // same amount first
  });

  testWidgets("nothing like it: no question", (t) async {
    await start(t);
    await addLine("Cinema", -8);
    await ask(t, 1250, "Mercado Azul");
    expect(answer, Recorded.add);
    await end(t);
  });

  testWidgets("it's this one: no new line, the receipt goes in its note once", (t) async {
    await start(t);
    await addLine("Mercado", -12.5);
    for (var i = 0; i < 2; i++) {
      await ask(t, 1250, "Mercado Azul");
      expect(find.text("Already recorded?"), findsOneWidget);
      await press(t, "It's this one");
      expect(answer, Recorded.used);
    }
    final all = await lines();
    expect(all.single.note, "Bread 1,99");
    expect(all.single.amount, -12.5);
    await end(t);
  });

  testWidgets("another one: goes on to be added, the old line stays as it was", (t) async {
    await start(t);
    await addLine("Mercado", -12.5);
    await ask(t, 1250, "Mercado Azul");
    await press(t, "No, add it as new");
    expect(answer, Recorded.add);
    expect((await lines()).single.note, "");
    await end(t);
  });

  testWidgets("a scheduled payment that was charged gets paid, not added again", (t) async {
    await start(t);
    await addLine("Power company", -40, paid: false);
    await ask(t, 4000, "Power company", note: "Direct debit 40,00");
    await press(t, "It's this one");
    expect(answer, Recorded.used);
    expect((await lines()).single.paid, true);
    await end(t);
  });
}
