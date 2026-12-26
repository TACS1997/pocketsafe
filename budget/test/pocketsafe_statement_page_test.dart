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

  Future<void> start(WidgetTester t, {bool private = false, String bankText = "Compra Cafe Central", DateTime? coffeeDay, List<StatementRow>? rows, bool live = false, Future Function()? more}) async {
    rows ??= [
      StatementRow(d(3), "Compra Continente", "Continente", -1240, 98760),
      StatementRow(d(9), "Cobranca SDD EDP Comercial", "EDP Comercial", -4520, 94240),
      StatementRow(d(10), bankText, bankText == "Compra Cafe Central" ? "Cafe Central" : "Cafe Bica Dupla", -120, 94120),
      StatementRow(d(12), "Compra Lidl", "Lidl", -2318, 91802),
    ];
    appStateSettings = await getDefaultPreferences();
    appStateSettings["psPrivacy"] = private;
    database = FinanceDatabase(NativeDatabase.memory());
    await database.createOrUpdateWallet(defaultWallet());
    await database.createOrUpdateCategory(insert: true, TransactionCategory(categoryPk: "1", name: "Bills", iconName: "groceries.png", dateCreated: DateTime(2026), order: 0, income: false));
    categoryPk = (await database.getAllCategories()).single.categoryPk;
    await addLine("Start", 100000, d(1));
    await addLine("Continente", -1240, d(3).add(Duration(hours: 9)));
    await addLine("EDP Comercial", -4520, d(6), paid: false, note: "contract 1");
    await addLine("Cafe Central", -110, coffeeDay ?? d(9));
    await addLine("Cinema", -700, d(8));
    await more?.call();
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
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => StatementCheckPage(rows: rows!, addsUp: true, live: live, walletPk: "0"))),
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
    expect(find.text("Review 2"), findsOneWidget);
    expect(find.text("New 1"), findsOneWidget);
    expect(find.text("Right 1"), findsOneWidget);
    expect(find.text("App only 2"), findsOneWidget); // Start and Cinema
    // the balances at the end of the month: 1000 - 12.40 - 1.10 - 7
    expect(find.text("Bank, Nov 30"), findsOneWidget);
    expect(find.text("€918.02"), findsOneWidget);
    expect(find.text("€979.50"), findsOneWidget);

    // other amount: "It's this one" takes the bank's amount and the header follows
    await t.tap(find.text("It's this one"));
    await t.pumpAndSettle();
    expect((await named("Cafe Central")).amount, -1.20);
    expect(find.text("€979.40"), findsOneWidget);

    // scheduled direct debit: paid, own date kept because its cell was tapped, own note kept
    await tapText(t, "Nov 6");
    await tapText(t, "Update");
    final edp = await named("EDP Comercial");
    expect((edp.paid, edp.dateCreated.day, edp.categoryFk), (true, 6, categoryPk));
    expect(edp.note, startsWith("contract 1"));
    expect(find.text("€934.20"), findsOneWidget);

    expect(find.text("Review 0"), findsOneWidget);
    expect(find.text("Right 3"), findsOneWidget);
    await tapText(t, "New 1");
    expect(find.text("Lidl"), findsOneWidget);
    expect((await database.select(database.transactions).get()).length, 5); // nothing doubled
    await close(t);
  });

  testWidgets("the bank's text can be changed before it goes in the note", (t) async {
    await start(t, bankText: "Compra Bica Dupla");
    await t.tap(find.byIcon(Icons.edit_rounded).first);
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), "Two coffees");
    await tapText(t, "Save");
    await t.tap(find.text("It's this one"));
    await t.pumpAndSettle();
    expect((await named("Cafe Central")).note, "Two coffees");
    await close(t);
  });

  testWidgets("keeping mine changes nothing and is remembered", (t) async {
    await start(t);
    await tapText(t, "Keep mine");
    final edp = await named("EDP Comercial");
    expect((edp.paid, edp.dateCreated.day, edp.note), (false, 6, "contract 1"));
    expect((appStateSettings["psStatementLinks"] as Map).containsKey(edp.transactionPk), true);
    await close(t);
  });

  testWidgets("a payment dated the next month but matched counts in the month's balance", (t) async {
    await start(t, coffeeDay: DateTime(2026, 12, 1), rows: [
      StatementRow(d(12), "Compra Lidl", "Lidl", -2318, 1000),
      StatementRow(d(30), "Compra Cafe Central", "Cafe Central", -110, 890),
    ]);
    expect(find.text("€979.50"), findsOneWidget);
    await close(t);
  });

  testWidgets("left in the middle, it continues where it was or starts over after a warning", (t) async {
    Future<void> leave() async {
      navigatorKey.currentState!.pop();
      await t.pumpAndSettle();
    }

    Future<void> reopen() async {
      openStatementCheck(navigatorKey.currentContext!, path: "none.csv");
      await t.pumpAndSettle();
    }

    await start(t);
    // the amount in the app is kept (it isn't the bank's), and one detail of the other line is unticked
    await tapText(t, "-€1.10");
    await tapText(t, "It's this one");
    expect((await named("Cafe Central")).amount, -1.10);
    await tapText(t, "Nov 6");
    await leave();

    await reopen();
    expect(find.textContaining("Lines left: 2"), findsOneWidget);
    await tapText(t, "Start a new one");
    expect(find.textContaining("will be lost"), findsOneWidget);
    await tapText(t, "Cancel"); // back to the choice
    await tapText(t, "Continue where I left off");
    expect(find.text("Review 1"), findsOneWidget); // the coffee isn't asked again
    expect(find.text("New 1"), findsOneWidget);
    expect(find.text("Right 2"), findsOneWidget);
    expect(find.text("App only 2"), findsOneWidget);
    await tapText(t, "Update");
    expect((await named("EDP Comercial")).dateCreated.day, 6); // still unticked

    // a line deleted meanwhile is compared again
    final coffee = await named("Cafe Central");
    await leave();
    await (database.delete(database.transactions)..where((x) => x.transactionPk.equals(coffee.transactionPk))).go();
    await reopen();
    await tapText(t, "Continue where I left off");
    expect(find.text("Review 0"), findsOneWidget);
    expect(find.text("New 2"), findsOneWidget);
    await close(t);
  });

  testWidgets("a finished check isn't offered again", (t) async {
    await start(t, rows: [StatementRow(d(3), "Compra Continente", "Continente", -1240, 98760)]);
    expect(sharedPreferences.getString("psStatementOpen"), null);
    await close(t);
  });

  testWidgets("privacy mode hides the amounts", (t) async {
    await start(t, private: true);
    expect(find.textContaining("€"), findsNothing);
    expect(find.text(psMask), findsWidgets);
    await close(t);
  });

  testWidgets("from the bank: your own names are right, a divided payment is asked, and a new one opens to be seen first", (t) async {
    await start(t, live: true, more: () async {
      await addLine("Jantar", -2500, d(14));
      await addLine("Comida", -1000, d(20));
      await addLine("Casa", -2000, d(20));
    }, rows: [
      StatementRow(d(15), "COMPRA TASCA EXEMPLO", "TASCA EXEMPLO", -2500),
      StatementRow(d(20), "COMPRA HIPER EXEMPLO", "HIPER EXEMPLO", -3000),
      StatementRow(d(22), "COMPRA LOJA NOVA", "LOJA NOVA", -999),
    ]);
    expect(find.text("Review 1"), findsOneWidget);
    expect(find.text("New 1"), findsOneWidget);
    await tapText(t, "It's these");
    expect(find.text("Right 2"), findsOneWidget);
    expect({for (final n in ["Comida", "Casa"]) (await named(n)).amount}, {-10.0, -20.0}); // as they were
    expect((appStateSettings["psBankLinks"] as Map).length, 3);

    // a right one still offers the bank's text
    await tapText(t, "Right 2");
    await tapText(t, "Jantar");
    await tapText(t, "Update");
    expect((await named("Jantar")).note, "COMPRA TASCA EXEMPLO");

    await tapText(t, "New 1");
    await tapText(t, "Loja Nova");
    await t.pump(Duration(seconds: 2));
    expect(find.text("Add Transaction"), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.textContaining("9.99"), findsWidgets);
    await close(t);
  });
}
