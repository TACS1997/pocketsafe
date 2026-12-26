// The real add/edit debt page on a throwaway in-memory database, with made-up people.
import 'package:budget/database/initializeDefaultDatabase.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/pages/addObjectivePage.dart';
import 'package:budget/pages/creditDebtTransactionsPage.dart' show AddLoanPopup, CreditDebtTransactions;
import 'package:budget/pages/homePage/homePagePieChart.dart';
import 'package:budget/pocketsafe/people.dart';
import 'package:budget/struct/currencyFunctions.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/defaultPreferences.dart';
import 'package:budget/struct/languageMap.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/categoryIcon.dart';
import 'package:budget/widgets/incomeExpenseTabSelector.dart';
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
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true; // one per test
    SharedPreferences.setMockInitialValues({});
    sharedPreferences = await SharedPreferences.getInstance();
    await EasyLocalization.ensureInitialized();
    await loadCurrencyJSON();
    await loadLanguageNamesJSON();
  });

  Future<void> newDatabase() async {
    appStateSettings = await getDefaultPreferences();
    database = FinanceDatabase(NativeDatabase.memory());
    await database.createOrUpdateWallet(defaultWallet());
    await database.createOrUpdateCategory(insert: true, TransactionCategory(categoryPk: "1", name: "Bills", dateCreated: DateTime(2026), order: 0, income: false));
  }

  final newDebt = AddObjectivePage(
      routesToPopAfterDelete: RoutesToPopAfterDelete.None, objectiveType: ObjectiveType.loan, selectedIncome: false);

  Future<void> start(WidgetTester t, Widget page) async {
    rootBundle.clear(); // a cached load belongs to the previous test's clock and never finishes
    t.view.physicalSize = const Size(1200, 3000);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(InitializeLocalizations(
      child: Builder(
        builder: (context) => MaterialApp(
          localizationsDelegates: context.localizationDelegates,
          supportedLocales: context.supportedLocales,
          locale: context.locale,
          builder: (_, child) => WatchSelectedWalletPk(child: WatchAllWallets(child: child!)),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => page)),
              child: Text("open"),
            ),
          ),
        ),
      ),
    ));
    await t.runAsync(() => Future.delayed(Duration(milliseconds: 500))); // translations load for real
    await t.pumpAndSettle();
    await t.tap(find.text("open"));
    await t.pumpAndSettle();
  }

  Future<void> tapText(WidgetTester t, String text) async {
    await t.tap(find.text(text).last);
    await t.pumpAndSettle();
  }

  /// Taps the Lent / Debt tabs at the top.
  Future<void> direction(WidgetTester t, String text) async {
    await t.tap(find.descendant(of: find.byType(IncomeExpenseTabSelector), matching: find.text(text)));
    await t.pumpAndSettle();
  }

  Future<void> pickType(WidgetTester t, String type) async {
    await tapText(t, "Type");
    await tapText(t, type);
  }

  /// The choice shown under the Type title.
  Finder shownType(String type) => find.descendant(of: find.byType(LoanKindSetting), matching: find.text(type));
  Finder linkRow(String text) => find.descendant(of: find.byType(LoanPersonSetting), matching: find.text(text));

  /// Name, amount, Add, category: the way it's done on the phone. Returns what was saved.
  Future<Objective> fillAndSave(WidgetTester t) async {
    await t.enterText(find.byType(EditableText).first, "Test debt");
    await t.pumpAndSettle();
    await tapText(t, "Set Amount");
    await tapText(t, "5");
    await tapText(t, "Set Amount");
    await tapText(t, "Add Loan");
    await t.tap(find.byType(CategoryIcon).last);
    await t.pumpAndSettle();
    expect(find.byType(AddObjectivePage), findsNothing);
    return (await database.getAllObjectives(objectiveType: ObjectiveType.loan)).single;
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(SizedBox());
    await t.pump(Duration(seconds: 5)); // drift closes its streams on a timer
  }

  Future<void> reopen(WidgetTester t, Objective o) async {
    await close(t);
    await start(t, AddObjectivePage(routesToPopAfterDelete: RoutesToPopAfterDelete.None, objective: o));
  }

  /// A saved debt linked to [linked], open on its edit page.
  Future<Objective> openSaved(WidgetTester t, {required String kind, required String linked, bool income = false}) async {
    await newDatabase();
    appStateSettings["psPeople"] = [
      Person(id: "p", name: "Test Person").toJson(),
      Person(id: "e", name: "Test Bank", entity: true).toJson(),
    ];
    final o = await database.getObjectiveFromRowId(await database.createOrUpdateObjective(
        insert: true,
        Objective(
            objectivePk: "-1", name: "Test debt", dateCreated: DateTime(2026), order: 0, amount: 0, income: income,
            pinned: true, archived: false, walletFk: "0", type: ObjectiveType.loan)));
    appStateSettings["psLoanKind"] = {o.objectivePk: kind};
    appStateSettings["psLoanPerson"] = {o.objectivePk: linked};
    await start(t, AddObjectivePage(routesToPopAfterDelete: RoutesToPopAfterDelete.None, objective: o));
    return o;
  }

  const loan = "Loan (bank, car…)", debt = "Debt to a person";

  testWidgets("a new debt saves the type picked and shows it when reopened", (t) async {
    await newDatabase();
    // from the add popup of the Debts page
    await start(t, Scaffold(body: AddLoanPopup(selectedTransactionType: TransactionSpecialType.debt)));
    await tapText(t, "Long term debt");
    await pickType(t, debt);
    final o = await fillAndSave(t);
    expect(o.name, "Test debt");
    expect(o.income, false);
    expect(psIsPersonDebt(o.objectivePk), true);
    await reopen(t, o);
    expect(shownType(debt), findsOneWidget);
    expect(linkRow("Person"), findsOneWidget);
    await close(t);
  });

  testWidgets("a new debt left on Loan is a loan when reopened", (t) async {
    await newDatabase();
    await start(t, newDebt);
    final o = await fillAndSave(t);
    expect(psIsPersonDebt(o.objectivePk), false);
    await reopen(t, o);
    expect(shownType(loan), findsOneWidget);
    expect(linkRow("Entity"), findsOneWidget);
    await close(t);
  });

  testWidgets("the type shown is the type saved after going to Lent and back", (t) async {
    await newDatabase();
    await start(t, newDebt);
    await pickType(t, debt);
    await direction(t, "Lent");
    expect(find.byType(LoanKindSetting), findsNothing);
    await direction(t, "Debt");
    expect(shownType(debt), findsOneWidget);
    expect(psIsPersonDebt((await fillAndSave(t)).objectivePk), true);
    await close(t);
  });

  testWidgets("switching a debt to Loan unlinks the person", (t) async {
    final o = await openSaved(t, kind: "debt", linked: "p");
    expect(linkRow("Test Person"), findsOneWidget);
    await pickType(t, loan);
    expect(linkRow("Entity"), findsOneWidget);
    expect(linkRow("Test Person"), findsNothing);
    expect(loanPerson(o.objectivePk), null);
    await close(t);
  });

  testWidgets("switching a loan to Debt unlinks the entity", (t) async {
    final o = await openSaved(t, kind: "loan", linked: "e");
    expect(linkRow("Test Bank"), findsOneWidget);
    await pickType(t, debt);
    expect(linkRow("Person"), findsOneWidget);
    expect(linkRow("Test Bank"), findsNothing);
    expect(loanPerson(o.objectivePk), null);
    await close(t);
  });

  testWidgets("picking an entity on a loan is still there when reopened", (t) async {
    final o = await openSaved(t, kind: "debt", linked: "p");
    await pickType(t, loan);
    await tapText(t, "Entity");
    expect(find.text("Test Person"), findsNothing); // only entities are offered
    await tapText(t, "Test Bank");
    await reopen(t, o);
    expect(shownType(loan), findsOneWidget);
    expect(linkRow("Test Bank"), findsOneWidget);
    await close(t);
  });

  testWidgets("a loan changed to Lent doesn't keep the entity as its person", (t) async {
    final o = await openSaved(t, kind: "loan", linked: "e");
    await direction(t, "Lent");
    await tapText(t, "Save Changes");
    expect(find.byType(AddObjectivePage), findsNothing);
    expect((await database.getObjectiveInstance(o.objectivePk)).income, true);
    expect(loanPerson(o.objectivePk), null);
    await close(t);
  });

  testWidgets("a loan or goal set to count down shows what's left, whatever the general setting", (t) async {
    final o = await openSaved(t, kind: "loan", linked: "e");
    appStateSettings["showTotalSpentForObjective"] = true;
    await tapText(t, "Count down");
    expect(psShowTotal(o), false);
    await tapText(t, "Count down");
    expect(psShowTotal(o), true);
    final goal = o.copyWith(objectivePk: "goal", type: ObjectiveType.goal, amount: 100);
    await close(t);
    await start(t, AddObjectivePage(routesToPopAfterDelete: RoutesToPopAfterDelete.None, objective: goal));
    await tapText(t, "Count down");
    expect(psShowTotal(goal), false);
    expect(psShowTotal(o), true);
    await close(t);
  });

  testWidgets("only long-term ones: opens there, split into loans, debts to people and lent", (t) async {
    final bank = await openSaved(t, kind: "loan", linked: "e");
    await close(t);
    Future add(String pk, String name, {bool income = false}) => database.createOrUpdateObjective(
        bank.copyWith(objectivePk: pk, name: name, income: income));
    await add("bank", "Car");
    await add("person", "From a friend");
    await add("lent", "To a friend", income: true);
    appStateSettings["psLoanKind"] = {"bank": "loan", "person": "debt"};
    await start(t, CreditDebtTransactions(isCredit: null));
    await t.runAsync(() => Future.delayed(Duration(milliseconds: 300))); // the tab is picked after a read
    await t.pumpAndSettle();
    // "Lent" is also the tab above and the label on its card
    double y(String text) => t.getTopLeft(text == "Lent" ? find.text(text).at(1) : find.text(text).last).dy;
    final order = ["Loans", "Car", "Debts to people", "From a friend", "Lent", "To a friend"].map(y).toList();
    expect(order, [...order]..sort());
    await close(t);
  });

  testWidgets("the home circles say which is which", (t) async {
    await newDatabase();
    await start(t, Scaffold(body: SingleChildScrollView(child: HomePagePieChart())));
    expect(find.text("Expenses"), findsOneWidget);
    await t.drag(find.text("Expenses"), Offset(-500, 0));
    await t.pumpAndSettle();
    expect(find.text("Income"), findsOneWidget);
    await close(t);
  });
}
