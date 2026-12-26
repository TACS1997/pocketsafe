// The real statement check page on a throwaway in-memory database, with made-up lines.
import 'package:budget/database/initializeDefaultDatabase.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart' show psMask;
import 'package:budget/pocketsafe/statementMatch.dart';
import 'package:budget/pocketsafe/statementPage.dart';
import 'package:budget/struct/currencyFunctions.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/defaultPreferences.dart';
import 'package:budget/struct/languageMap.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/navigationFramework.dart' show navigatorKey;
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
  DateTime d(int day) => DateTime(2026, 11, day);
  Future<void> addLine(String name, int cents, DateTime date, {bool paid = true, String note = ""}) async => await database.createOrUpdateTransaction(
      insert: true,
      Transaction(
          transactionPk: "-1", name: name, amount: cents / 100, note: note, categoryFk: categoryPk, walletFk: "0", dateCreated: date,
          income: cents > 0, paid: paid, skipPaid: false, type: paid ? null : TransactionSpecialType.upcoming));
  Future<Transaction> named(String name) async =>
      (await database.select(database.transactions).get()).singleWhere((t) => t.name == name);

  final rows = [
    StatementRow(d(3), "Compra Continente", "Continente", -1240, 98760),
    StatementRow(d(9), "Cobranca SDD EDP Comercial", "EDP Comercial", -4520, 94240),
    StatementRow(d(10), "Compra Cafe Central", "Cafe Central", -120, 94120),
    StatementRow(d(12), "Compra Lidl", "Lidl", -2318, 91802),
  ];

  Future<void> start(WidgetTester t) async {
    appStateSettings = await getDefaultPreferences();
    database = FinanceDatabase(NativeDatabase.memory());
    await database.createOrUpdateWallet(defaultWallet());
    await database.createOrUpdateCategory(insert: true, TransactionCategory(categoryPk: "1", name: "Bills", iconName: "groceries.png", dateCreated: DateTime(2026), order: 0, income: false));
    categoryPk = (await database.getAllCategories()).single.categoryPk;
    await addLine("Start", 100000, d(1));
    await addLine("Continente", -1240, d(3).add(Duration(hours: 9)));
    await addLine("EDP Comercial", -4520, d(6), paid: false, note: "contract 1");
    await addLine("Cafe Central", -110, d(9));
    await addLine("Cinema", -700, d(8));
    rootBundle.clear();
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 2.6;
    addTearDown(t.view.reset);
    await t.pumpWidget(InitializeLocalizations(
      child: Builder(
        builder: (context) => MaterialApp(
          navigatorKey: navigatorKey,
          debugShowCheckedModeBanner: false,
          localizationsDelegates: context.localizationDelegates,
          supportedLocales: context.supportedLocales,
          locale: context.locale,
          builder: (_, child) => WatchSelectedWalletPk(child: WatchAllWallets(child: child!)),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => StatementCheckPage(rows: rows, addsUp: true, walletPk: "0"))),
              child: Text("open"),
            ),
          ),
        ),
      ),
    ));
    await t.runAsync(() => Future.delayed(Duration(milliseconds: 500)));
    await t.pumpAndSettle();
    await t.tap(find.text("open"));
    await t.pumpAndSettle();
  }

  Future<void> tapText(WidgetTester t, String text) async {
    await t.ensureVisible(find.text(text).last);
    await t.pumpAndSettle();
    await t.tap(find.text(text).last);
    await t.pumpAndSettle();
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(SizedBox());
    await t.pump(Duration(seconds: 10));
  }

  testWidgets("each kind of line is shown, and can be settled", (t) async {
    await start(t);
    expect(find.text("To do 3"), findsOneWidget);
    expect(find.text("Checked 1"), findsOneWidget);
    expect(find.text("Only in the app 1"), findsOneWidget);

    // scheduled direct debit: paid, on the bank's day, own name and note kept
    await tapText(t, "EDP Comercial");
    await tapText(t, "Update");
    final edp = await named("EDP Comercial");
    expect((edp.paid, edp.dateCreated.day, edp.categoryFk), (true, 9, categoryPk));
    expect(edp.note, startsWith("contract 1"));

    // other amount: asked, then the bank's amount is taken
    await tapText(t, "Cafe Central");
    await tapText(t, "It's this one");
    await tapText(t, "Update");
    expect((await named("Cafe Central")).amount, -1.20);

    expect(find.text("To do 1"), findsOneWidget);
    expect(find.text("Checked 3"), findsOneWidget);
    expect((await database.select(database.transactions).get()).length, 5); // nothing doubled
    await close(t);
  });

  testWidgets("keeping mine changes nothing and is remembered", (t) async {
    await start(t);
    await tapText(t, "EDP Comercial");
    await tapText(t, "Keep mine");
    final edp = await named("EDP Comercial");
    expect((edp.paid, edp.dateCreated.day, edp.note), (false, 6, "contract 1"));
    expect((appStateSettings["psStatementLinks"] as Map).containsKey(edp.transactionPk), true);
    await close(t);
  });

  testWidgets("privacy mode hides the amounts", (t) async {
    await start(t);
    expect(find.textContaining("12.40"), findsNothing); // checked line, not under To do
    expect(find.textContaining("23.18"), findsWidgets);
    appStateSettings["psPrivacy"] = true;
    await tapText(t, "Checked 1");
    expect(find.textContaining("12.40"), findsNothing);
    expect(find.text(psMask), findsWidgets);
    await close(t);
  });
}
