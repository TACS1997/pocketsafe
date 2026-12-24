// Round-ups end to end on an in-memory database: which payments are rounded up, and what "Move now" moves.
import 'package:budget/database/tables.dart';
import 'package:budget/pocketsafe/autoFeatures.dart';
import 'package:budget/pocketsafe/autoSettings.dart' show psSaveRoundUps;
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

TransactionWallet wallet(String pk, int order, {String currency = "eur"}) =>
    TransactionWallet(walletPk: pk, name: pk, dateCreated: DateTime.now(), order: order, currency: currency, decimals: 2);

Transaction payment(String walletPk, double amount) => Transaction(
      transactionPk: "-1",
      name: "Shop",
      amount: -amount,
      note: "",
      categoryFk: "food",
      walletFk: walletPk,
      dateCreated: DateTime.now(),
      income: false,
      paid: true,
      skipPaid: false,
    );

Future pay(String walletPk, double amount) async {
  await database.createOrUpdateTransaction(payment(walletPk, amount), insert: true);
  await Future.delayed(Duration(milliseconds: 50)); // the save doesn't wait for the round-up
}

/// "account goal amount" of every line "Move now" made.
Future<List<String>> moved() async => [
      for (final t in await database.select(database.transactions).get())
        if (t.categoryFk == "0") "${t.walletFk} ${t.objectiveFk ?? "-"} ${t.amount.toStringAsFixed(2)}"
    ]..sort();

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    sharedPreferences = await SharedPreferences.getInstance();
    database = FinanceDatabase(NativeDatabase.memory());
    appStateSettings = {
      "selectedWalletPk": "nb",
      "cachedCurrencyExchange": {"eur": 0.8, "usd": 1.0},
      "customCurrencyAmounts": {},
      "sharedBudgets": false,
      // only round-ups on: the other extras send notifications
      "psFeatures": {"duplicates": false, "unusual": false, "priceRise": false, "salarySort": false, "rules": false},
      "psRoundUps": {"goals": {"trip": 100.0}, "toWalletPk": "savings"},
    };
    for (final (i, pk) in ["nb", "moey", "cash", "savings"].indexed) {
      await database.into(database.wallets).insert(wallet(pk, i));
    }
    for (final (i, pk) in ["0", "food"].indexed) {
      await database.into(database.categories).insert(
          TransactionCategory(categoryPk: pk, name: pk, dateCreated: DateTime.now(), order: i, income: false, methodAdded: null));
    }
  });
  tearDown(() => database.close());

  Future set(Map<String, dynamic> m) => savePsRoundUps({...psRoundUps(), ...m});

  void check(String name, Future Function(BuildContext context) body) => testWidgets(name, (tester) async {
        late BuildContext context;
        await tester.pumpWidget(Builder(builder: (c) {
          context = c;
          return SizedBox();
        }));
        await tester.runAsync(() => body(context));
      });

  check("one marked account: only its payments are rounded up", (context) async {
    await set({"fromWallets": ["nb"]});
    await pay("nb", 1.70);
    await pay("moey", 2.40);
    expect(psRoundUps()["pendingBy"], {"nb": 30});
    expect(psRoundUps()["pending"], 30);
  });

  check("several marked accounts: each keeps its own part, the others none", (context) async {
    await set({"fromWallets": ["nb", "moey"]});
    await pay("nb", 1.70);
    await pay("moey", 2.40);
    await pay("nb", 5.95);
    await pay("cash", 3.10);
    expect(psRoundUps()["pendingBy"], {"nb": 35, "moey": 60});
  });

  check("no marked account: all are rounded up", (context) async {
    await pay("nb", 1.70);
    await pay("moey", 2.40);
    await pay("cash", 3.10);
    expect(psRoundUps()["pendingBy"], {"nb": 30, "moey": 60, "cash": 90});
  });

  check("Move now takes each account's own part, then nothing is waiting", (context) async {
    await set({"pending": 95, "pendingBy": {"nb": 35, "moey": 60}, "fromWallets": ["nb", "moey"]});
    await psSaveRoundUps(context);
    expect(await moved(), ["moey - -0.60", "nb - -0.35", "savings trip 0.35", "savings trip 0.60"]);
    expect(psRoundUps()["pending"], 0);
    expect(psRoundUps()["pendingBy"], {});
    // the choices stay, and the next payment starts from zero
    expect(psRoundUps()["fromWallets"], ["nb", "moey"]);
    await pay("nb", 1.70);
    expect(psRoundUps()["pendingBy"], {"nb": 30});
    expect(psRoundUps()["pending"], 30);
  });

  check("Move now shares each account's part between the goals", (context) async {
    await set({"goals": {"trip": 50.0, "car": 30.0}, "pending": 300, "pendingBy": {"nb": 100, "moey": 200}});
    await psSaveRoundUps(context);
    expect(await moved(), [
      "moey - -0.40", "moey - -0.60", "moey - -1.00", //
      "nb - -0.20", "nb - -0.30", "nb - -0.50",
      "savings - 0.20", "savings - 0.40",
      "savings car 0.30", "savings car 0.60",
      "savings trip 0.50", "savings trip 1.00",
    ]);
  });

  check("Move now converts between accounts in different currencies", (context) async {
    await database.into(database.wallets).insert(wallet("dollars", 4, currency: "usd"));
    await pay("dollars", 2.50);
    await psSaveRoundUps(context);
    expect(await moved(), ["dollars - -0.50", "savings trip 0.40"]);
  });

  check("payments from the savings account itself still reach the goal", (context) async {
    await pay("savings", 1.70);
    await psSaveRoundUps(context);
    expect(await moved(), ["savings - -0.30", "savings trip 0.30"]);
  });

  check("tapping Move now twice moves the money once", (context) async {
    await set({"pending": 30, "pendingBy": {"nb": 30}});
    await Future.wait([psSaveRoundUps(context), psSaveRoundUps(context)]);
    expect(await moved(), ["nb - -0.30", "savings trip 0.30"]);
  });

  check("a payment saved while Move now runs keeps its round-up", (context) async {
    await set({"pending": 30, "pendingBy": {"nb": 30}});
    final move = psSaveRoundUps(context);
    while ((await moved()).isEmpty) {}
    await savePsRoundUps(addPendingRoundUp(psRoundUps(), "moey", 60));
    await move;
    expect(await moved(), ["nb - -0.30", "savings trip 0.30"]);
    expect(psRoundUps()["pendingBy"], {"moey": 60});
    expect(psRoundUps()["pending"], 60);
  });

  check("the total waiting is in the main currency", (context) async {
    final dollars = wallet("dollars", 4, currency: "usd"), nb = wallet("nb", 0);
    final all = AllWallets(list: [nb, dollars], indexedByPk: {"nb": nb, "dollars": dollars});
    // 20 waiting from before accounts were kept
    await set({"pending": 100, "pendingBy": {"nb": 30, "dollars": 50}});
    expect(psRoundUpsWaiting(all), closeTo(0.90, 0.0001));
  });

  test("the part of a deleted account is asked for, like the part from before accounts were kept", () {
    final (parts, noAccount) = roundUpParts({"pending": 60, "pendingBy": {"gone": 20, "nb": 30}}, {"nb", "savings"});
    expect(parts, {"nb": 30});
    expect(noAccount, 30);
  });
}
