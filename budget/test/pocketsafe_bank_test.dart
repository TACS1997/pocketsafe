// The bank connection with a made-up bank: what it sends becomes lines to compare, and nothing is added by itself.
import 'dart:convert';

import 'package:budget/pocketsafe/bankLink.dart';
import 'package:budget/pocketsafe/bankLogic.dart';
import 'package:budget/pocketsafe/native.dart';
import 'package:budget/pocketsafe/statementMatch.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map line(String amount, String way, {String status = "BOOK", String? date = "2026-12-03", String? who, List<String>? said, String? balance}) => {
      "status": status,
      "transaction_amount": {"currency": "EUR", "amount": amount},
      "credit_debit_indicator": way,
      "booking_date": date,
      if (who != null) way == "DBIT" ? "creditor" : "debtor": {"name": who},
      if (said != null) "remittance_information": said,
      if (balance != null) "balance_after_transaction": {"currency": "EUR", "amount": balance},
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group("lines", () {
    test("money out is negative, in is positive, with who and what", () {
      final rows = bankRows([
        line("12.4", "DBIT", who: "Loja Teste", said: ["Compra 1234", "Lisboa"], balance: "100.00"),
        line("1000.00", "CRDT", who: "Empresa Exemplo"),
        line("3.10", "DBIT", said: ["COMPRA 99881234 CAFE EXEMPLO"]),
      ]);
      expect([for (final r in rows) (r.cents, r.title, r.description, r.balance)], [
        (-1240, "Loja Teste", "Compra 1234 Lisboa", 10000),
        (100000, "Empresa Exemplo", "Empresa Exemplo", null),
        (-310, "COMPRA CAFE EXEMPLO", "COMPRA 99881234 CAFE EXEMPLO", null),
      ]);
      expect(rows.first.date, DateTime(2026, 12, 3));
    });
    test("pending, undated and empty ones are left out", () {
      expect(bankRows([line("1.00", "DBIT", status: "PDNG"), line("1.00", "DBIT", date: null), line("0.00", "DBIT")]), isEmpty);
    });
    test("a line already in the app isn't news; a new one and a doubtful one are", () {
      final rows = bankRows([line("12.40", "DBIT", who: "Loja Teste"), line("5.00", "DBIT", who: "Outra Loja"), line("7.00", "DBIT", who: "Padaria")]);
      final check = checkStatement(rows, [
        AppEntry("a", DateTime(2026, 12, 3), -1240, "Loja Teste"),
        AppEntry("b", DateTime(2026, 12, 2), -750, "Padaria"),
      ]);
      expect([for (final r in bankNews(check)) r.title], ["Outra Loja", "Padaria"]);
    });
  });

  test("the application id comes from the file's name", () {
    const id = "0a1b2c3d-1111-2222-3333-444455556666";
    expect(bankAppId("$id.pem"), id);
    expect(bankAppId("$id (1).pem"), id);
    expect(bankAppId("key.pem"), null);
  });

  test("days asked for: a month, more after a long absence, never over the banks' 90", () {
    final now = DateTime(2026, 12, 26, 10);
    expect(bankFrom(null, now), DateTime(2026, 11, 26));
    expect(bankFrom(now.subtract(Duration(days: 40)), now), DateTime(2026, 11, 9));
    expect(now.difference(bankFrom(DateTime(2020), now)).inDays, lessThan(90));
  });

  group("login", () {
    late List<http.Request> asked;
    final reply = <String, (int, Object)>{};
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      sharedPreferences = await SharedPreferences.getInstance();
      asked = [];
      reply.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(pocketSafeChannel, (c) async => c.method == "bankToken" ? "token" : true);
      bankClient = MockClient((r) async {
        asked.add(r);
        final (code, body) = reply[r.url.path] ?? (404, {"message": "?"});
        return http.Response(jsonEncode(body), code);
      });
      await editBank((d) => d["links"] = [
            {"session": "s1", "bank": "Banco Exemplo", "country": "PT", "accounts": [{"hash": "h", "uid": "u1", "name": "x", "walletPk": "0"}]}
          ]);
    });

    test("every page is read, with the token, and kept to compare", () async {
      var page = 0;
      bankClient = MockClient((r) async {
        asked.add(r);
        return http.Response(jsonEncode({
          "transactions": [line("${++page}.00", "DBIT", who: "Loja")],
          "continuation_key": page < 3 ? "k$page" : null,
        }), 200);
      });
      expect(await checkBanks(), null);
      expect([for (final r in asked) r.url.queryParameters["continuation_key"]], [null, "k1", "k2"]);
      expect(asked.first.url.toString(), startsWith("https://api.enablebanking.com/accounts/u1/transactions?date_from="));
      expect(asked.first.headers["Authorization"], "Bearer token");
      expect([for (final r in accountRows(bankLinks().single["accounts"].single)) r.cents], [-100, -200, -300]);
    });

    test("a permission that ended is remembered, and a failed check keeps the lines from before", () async {
      await editBank((d) => d["links"][0]["accounts"][0]["rows"] = [StatementRow(DateTime(2026, 12, 1), "a", "a", -5).toMap()]);
      reply["/accounts/u1/transactions"] = (400, {"message": "x", "error": "EXPIRED_SESSION"});
      expect((await checkBanks())!.code, "EXPIRED_SESSION");
      expect(bankExpired(bankLinks().single, DateTime.now()), true);
      expect(accountRows(bankLinks().single["accounts"].single), hasLength(1));
    });

    testWidgets("a login that this phone didn't start is ignored", (t) async {
      await t.pumpWidget(MaterialApp(home: SizedBox()));
      await editBank((d) => d["pending"] = {"state": "mine", "bank": "Banco Exemplo", "country": "PT"});
      await finishBankLogin(t.element(find.byType(SizedBox)), "pocketsafe://bank?code=c&state=other");
      expect(asked, isEmpty);
      expect(bankData()["pending"], isNotNull);
    });

    test("a refused key isn't kept", () async {
      reply["/application"] = (401, {"message": "no"});
      await expectLater(saveBankKey("pem", "id"), throwsA(isA<BankError>()));
      expect(bankData()["app"], null);
    });

    test("comes back to our page when the application allows it, else to its first address", () async {
      reply["/application"] = (200, {"redirect_urls": ["https://example.com/a", "$bankReturnPage/"], "active": true, "countries": ["PT"]});
      await saveBankKey("pem", "id");
      expect(bankData()["redirect"], "$bankReturnPage/");
      reply["/application"] = (200, {"redirect_urls": ["https://example.com/a"], "active": true});
      await bankApp();
      expect(bankData()["redirect"], "https://example.com/a");
    });
  });
}
