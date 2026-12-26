// PocketSafe bank connection (Enable Banking, read only). Each person has their own registration and key: its terms only
// allow the accounts of whoever registered. The key stays in BankKey.kt; here are the requests and what they brought.
//
// SharedPreferences "psBank" (not in the settings, so it never goes to Google Drive):
//   app: application id · redirect: where the bank's login comes back to · countries: [..]
//   pending: {state, bank, country} while the person is at the bank's login
//   links: [{session, bank, country, until, expired?, accounts: [{hash, uid, name, walletPk, from?, checked?, rows?, told?}]}]
//   tried: last automatic check (ms)
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:budget/functions.dart' show openUrl, pushRoute;
import 'package:budget/pocketsafe/bankLogic.dart';
import 'package:budget/pocketsafe/bankPage.dart';
import 'package:budget/pocketsafe/catching.dart' show psLearned;
import 'package:budget/pocketsafe/features.dart';
import 'package:budget/pocketsafe/native.dart';
import 'package:budget/pocketsafe/statementMatch.dart';
import 'package:budget/pocketsafe/statementPage.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/globalSnackbar.dart';
import 'package:budget/widgets/navigationFramework.dart' show entireAppLoaded, navigatorKey;
import 'package:budget/widgets/openPopup.dart';
import 'package:budget/widgets/openSnackbar.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

/// The page that brings the person back from the bank (bank.html in pocketsafe-releases).
const bankReturnPage = "https://tacs1997.github.io/pocketsafe-releases/bank";

http.Client bankClient = http.Client(); // replaced in tests
final bankChanged = ValueNotifier<int>(0); // the open page redraws

Map<String, dynamic> bankData() => jsonDecode(sharedPreferences.getString("psBank") ?? "{}");
List<Map<String, dynamic>> bankLinks() => List<Map<String, dynamic>>.from(bankData()["links"] ?? []);

/// Reads, changes and writes in one go: a check and a login can be running at the same time.
Future editBank(void Function(Map<String, dynamic> data) change) async {
  final data = bankData();
  change(data);
  await sharedPreferences.setString("psBank", jsonEncode(data));
  bankChanged.value++;
}

Future _editAccount(String hash, void Function(Map account, Map link) change) => editBank((data) {
      for (final l in data["links"] ?? []) {
        for (final a in l["accounts"]) if (a["hash"] == hash) change(a, l);
      }
    });

class BankError implements Exception {
  BankError(this.code);
  final String code; // Enable Banking's own ("EXPIRED_SESSION"), "HTTP 500", "KEY" (none on this phone), "KEY_FILE", "NET"
  bool get expired => const {"EXPIRED_SESSION", "CLOSED_SESSION", "REVOKED_SESSION", "SESSION_DOES_NOT_EXIST"}.contains(code);

  String get message => switch (code) {
        "KEY" => "ps-bank-e-key",
        "KEY_FILE" => "ps-bank-e-file",
        "NET" => "ps-bank-e-net",
        "HTTP 401" || "UNAUTHORIZED_ACCESS" || "ACCESS_DENIED" => "ps-bank-e-refused",
        "ASPSP_RATE_LIMIT_EXCEEDED" || "HTTP 429" => "ps-bank-e-limit",
        "REDIRECT_URI_NOT_ALLOWED" => "ps-bank-e-address",
        "NO_ACCOUNTS_ADDED" => "ps-bank-e-none",
        "EXPIRED_AUTHORIZATION_CODE" || "WRONG_AUTHORIZATION_CODE" => "ps-bank-e-code",
        _ => expired ? "ps-bank-e-expired" : "ps-bank-e-other",
      }
          .tr(namedArgs: {"code": code});
}

Future<Map<String, dynamic>> _call(String method, String path, {Map<String, String>? query, Map? body, String? app}) async {
  final String? token = await pocketSafeChannel.invokeMethod<String>("bankToken", {"app": app ?? bankData()["app"] ?? ""});
  if (token == null) throw BankError("KEY");
  final request = http.Request(method, Uri.https("api.enablebanking.com", path, query))
    ..headers["Authorization"] = "Bearer $token"
    ..headers["Accept"] = "application/json";
  if (body != null) {
    request.headers["Content-Type"] = "application/json";
    request.body = jsonEncode(body);
  }
  final http.Response r;
  try {
    r = await http.Response.fromStream(await bankClient.send(request)).timeout(Duration(seconds: 60));
  } catch (e) {
    throw BankError("NET");
  }
  Map<String, dynamic>? out;
  try {
    out = Map<String, dynamic>.from(jsonDecode(utf8.decode(r.bodyBytes)));
  } catch (e) {}
  if (r.statusCode ~/ 100 != 2 || out == null) throw BankError("${out?["error"] ?? "HTTP ${r.statusCode}"}");
  return out;
}

void bankSay(String title, {IconData icon = Icons.account_balance_rounded, String? description, VoidCallback? onTap, int seconds = 6}) =>
    openSnackbar(SnackbarMessage(title: title, description: description, icon: icon, onTap: onTap, timeout: Duration(seconds: seconds)));

/// Keeps the key when Enable Banking accepts it. Returns the application (name, active, redirect_urls, countries).
Future<Map<String, dynamic>> saveBankKey(String pem, String appId) async {
  if (await pocketSafeChannel.invokeMethod<bool>("bankKeySave", {"pem": pem}) != true) throw BankError("KEY_FILE");
  try {
    final app = await _call("GET", "/application", app: appId);
    await editBank((d) => d
      ..["app"] = appId
      ..["redirect"] = _redirect(app)
      ..["countries"] = app["countries"]);
    return app;
  } on BankError catch (e) {
    if (e.code != "NET") await pocketSafeChannel.invokeMethod("bankKeyClear");
    rethrow;
  }
}

/// Our page when it's one of the addresses allowed, else the first one (the person then pastes the browser's address).
String? _redirect(Map app) {
  final urls = [for (final u in (app["redirect_urls"] ?? []) as List) "$u"];
  return urls.where((u) => u.replaceFirst(RegExp(r"/$"), "") == bankReturnPage).firstOrNull ?? urls.firstOrNull;
}

/// Reads the application again: is it active, which addresses may the login come back to.
Future<Map<String, dynamic>> bankApp() async {
  final app = await _call("GET", "/application");
  await editBank((d) => d
    ..["redirect"] = _redirect(app)
    ..["countries"] = app["countries"]);
  return app;
}

Future<List<Map<String, dynamic>>> bankList(String country) async {
  final all = List<Map<String, dynamic>>.from(
      (await _call("GET", "/aspsps", query: {"country": country, "psu_type": "personal", "service": "AIS"}))["aspsps"]);
  return all.where((b) => (b["psu_types"] as List?)?.contains("personal") != false).toList()
    ..sort((a, b) => "${a["name"]}".toLowerCase().compareTo("${b["name"]}".toLowerCase()));
}

/// Opens the bank's login in the browser. [bank]: one of [bankList], or a link already made (to log in again).
Future startBankLogin(String name, String country, num? maxSeconds) async {
  await bankApp(); // the return address may have been added or changed since
  final random = Random.secure();
  final state = List.generate(32, (_) => random.nextInt(16).toRadixString(16)).join();
  final r = await _call("POST", "/auth", body: {
    "access": {"valid_until": bankUntil(maxSeconds, DateTime.now()).toIso8601String(), "balances": true, "transactions": true},
    "aspsp": {"name": name, "country": country},
    "state": state,
    "redirect_url": bankData()["redirect"],
    "psu_type": "personal",
  });
  await editBank((d) => d["pending"] = {"state": state, "bank": name, "country": country, "max": maxSeconds});
  if (!await openUrl("${r["url"]}")) bankSay("ps-bank-e-net".tr());
}

bool _finishing = false;

/// Back from the bank, with the link's or the pasted [address]: asks which PocketSafe account each one is, then checks.
Future finishBankLogin(BuildContext context, String address, {bool pasted = false}) async {
  final back = bankReturn(address);
  final pending = bankData()["pending"];
  // Android can hand the same link over twice; and nobody else's login may come in
  if (_finishing || pending == null || back.state != pending["state"]) {
    if (pasted) bankSay("ps-bank-e-code".tr());
    return;
  }
  _finishing = true;
  try {
    if (back.code == null) {
      await editBank((d) => d.remove("pending"));
      bankSay("ps-bank-cancelled".tr(), description: back.error, seconds: 10);
      return;
    }
    final s = await _call("POST", "/sessions", body: {"code": back.code});
    await editBank((d) => d.remove("pending"));
    final found = [for (final a in s["accounts"] ?? []) if (a["uid"] != null) a as Map];
    if (found.isEmpty) {
      bankSay("ps-bank-e-none".tr(), seconds: 12);
      return;
    }
    for (int i = 0; i < 40 && !entireAppLoaded; i++) await Future.delayed(Duration(milliseconds: 250));
    final known = {for (final l in bankLinks()) for (final a in l["accounts"]) a["hash"]: a};
    final accounts = <Map>[];
    for (final a in found) {
      final hash = "${a["identification_hash"] ?? a["uid"]}";
      final iban = "${a["account_id"]?["iban"] ?? ""}";
      final name = [
        "${a["product"] ?? a["details"] ?? ""}".trim(),
        if (iban.length > 4) "··${iban.substring(iban.length - 4)}",
      ].where((x) => x != "").join(" ");
      final old = known[hash];
      if (!context.mounted) return;
      final walletPk = old?["walletPk"] ??
          await pickStatementWallet(context, "bank:$hash", pending["bank"],
              title: "ps-bank-which".tr(namedArgs: {"account": "${pending["bank"]} $name"}));
      if (walletPk == null) continue; // closed: this one stays out
      accounts.add({...?old, "hash": hash, "uid": a["uid"], "name": name, "walletPk": walletPk});
    }
    if (accounts.isEmpty) return;
    final hashes = {for (final a in accounts) a["hash"]};
    await editBank((d) {
      // the same account logged in again replaces the old one
      final links = [
        for (final l in d["links"] ?? [])
          {...l as Map, "accounts": [for (final a in l["accounts"]) if (!hashes.contains(a["hash"])) a]}
      ].where((l) => (l["accounts"] as List).isNotEmpty);
      d["links"] = [
        ...links,
        {
          "session": s["session_id"], "bank": pending["bank"], "country": pending["country"], "max": pending["max"],
          "until": s["access"]?["valid_until"], "accounts": accounts,
        }
      ];
    });
    bankSay("ps-bank-connected".tr(namedArgs: {"bank": pending["bank"]}), icon: Icons.check_circle_rounded);
    if (context.mounted) pushRoute(context, BankPage());
    await checkBanks(only: hashes);
  } on BankError catch (e) {
    // without internet the login still counts: the person can paste the address or log in again
    if (e.code != "NET") await editBank((d) => d.remove("pending"));
    bankSay(e.message, seconds: 10);
  } finally {
    _finishing = false;
  }
}

final bankBusy = ValueNotifier<bool>(false);

/// Reads every connected account (or [only] these) and says how many lines may be new. Nothing is added here.
/// Returns the first problem, if any.
Future<BankError?> checkBanks({Set? only}) async {
  if (bankBusy.value) return null;
  bankBusy.value = true;
  BankError? problem;
  try {
    for (final link in bankLinks()) {
      for (final a in link["accounts"]) {
        if (only?.contains(a["hash"]) == false) continue;
        try {
          final now = DateTime.now();
          final from = bankFrom(a["checked"] == null ? null : DateTime.fromMillisecondsSinceEpoch(a["checked"]), now);
          final lines = [];
          String? next;
          var pages = 0;
          do {
            final r = await _call("GET", "/accounts/${a["uid"]}/transactions", query: {
              "date_from": from.toIso8601String().substring(0, 10),
              if (next != null) "continuation_key": next,
            });
            lines.addAll(r["transactions"] ?? []);
            next = r["continuation_key"];
          } while (next != null && ++pages < 50);
          await _editAccount(a["hash"], (a, l) {
            l.remove("expired");
            a["from"] = from.toIso8601String();
            a["checked"] = now.millisecondsSinceEpoch;
            a["rows"] = [for (final r in bankRows(lines)) r.toMap()];
          });
        } on BankError catch (e) {
          problem ??= e;
          if (e.expired) await _editAccount(a["hash"], (a, l) => l["expired"] = true);
        }
      }
    }
  } finally {
    bankBusy.value = false;
  }
  return problem;
}

List<StatementRow> accountRows(Map account) => [for (final r in account["rows"] ?? []) StatementRow.fromNative(r)];

/// The days the bank answered for: up to its last line, so what you paid since isn't called missing.
(DateTime, DateTime) accountPeriod(Map account) {
  final from = DateTime.tryParse(account["from"] ?? "") ?? DateTime.now();
  return (from, accountRows(account).fold(from, (last, r) => r.date.isAfter(last) ? r.date : last));
}

/// The bank lines of [account] that aren't in the app, or have to be asked.
Future<List<StatementRow>> accountNews(Map account) async {
  final rows = accountRows(account);
  if (rows.isEmpty) return [];
  final period = accountPeriod(account);
  knowNames(rows);
  final check = checkStatement(rows, await statementEntries(account["walletPk"], psLearned("psBankLinks"), rows, period), period: period);
  return bankNews(check);
}

/// The bank and the app side by side, as in the statement check. Nothing is added without a tap there.
Future openBankCheck(BuildContext context, Map account) async {
  if (await database.getWalletInstanceOrNull(account["walletPk"]) == null) {
    bankSay("ps-bank-no-account".tr());
    return;
  }
  if (!context.mounted) return;
  await pushRoute(context, StatementCheckPage(
      rows: accountRows(account), addsUp: true, live: true, walletPk: account["walletPk"], period: accountPeriod(account)));
  final left = [for (final r in await accountNews(account)) r.link];
  await _editAccount(account["hash"], (a, _) => a["told"] = left); // seen: not announced again
}

Future removeBankLink(Map link) async {
  try {
    await _call("DELETE", "/sessions/${link["session"]}");
  } on BankError catch (e) {
    if (e.code == "NET") rethrow; // the bank must hear it, or the permission stays until it runs out
  }
  await editBank((d) => d["links"] = [for (final l in d["links"] ?? []) if (l["session"] != link["session"]) l]);
}

Future removeBankKey() async {
  await pocketSafeChannel.invokeMethod("bankKeyClear");
  await sharedPreferences.remove("psBank");
  bankChanged.value++;
}

bool bankExpired(Map link, DateTime now) =>
    link["expired"] == true || DateTime.tryParse(link["until"] ?? "")?.isBefore(now) == true;

/// When the app opens or comes back: at most every 6 hours, since many banks allow 4 of these a day.
void startBankChecks() {
  AppLifecycleListener(onResume: _autoCheck);
  _autoCheck();
}

Future _autoCheck() async {
  if (!psOn("bankSync") || appStateSettings["hasOnboarded"] != true) return;
  if (bankLinks().isEmpty) return _suggest();
  final now = DateTime.now();
  if (now.millisecondsSinceEpoch - (bankData()["tried"] ?? 0) < Duration(hours: 6).inMilliseconds) return;
  await editBank((d) => d["tried"] = now.millisecondsSinceEpoch);
  await checkBanks();
  void open() {
    final context = navigatorKey.currentContext;
    if (context != null) pushRoute(context, BankPage());
  }

  // Only what wasn't announced before: a line you decided to leave out isn't repeated every day.
  for (final link in bankLinks()) {
    var fresh = 0;
    for (final a in link["accounts"]) {
      final news = (await accountNews(a)).map((r) => r.link).toList();
      fresh += news.where((l) => a["told"]?.contains(l) != true).length;
      await _editAccount(a["hash"], (a, _) => a["told"] = news);
    }
    if (fresh > 0) bankSay("ps-bank-news".tr(namedArgs: {"n": "$fresh", "bank": link["bank"]}), description: "ps-bank-news-tap".tr(), seconds: 10, onTap: open);
    if (bankExpired(link, now.add(Duration(days: 7))))
      bankSay((bankExpired(link, now) ? "ps-bank-ended" : "ps-bank-ending").tr(namedArgs: {"bank": link["bank"]}),
          description: "ps-bank-again-tap".tr(), icon: Icons.login_rounded, seconds: 10, onTap: open);
  }
}

/// Once per phone: offers the bank connection to whoever hasn't set it up.
Future _suggest() async {
  final context = navigatorKey.currentContext;
  if (context == null || appStateSettings["psBankAsked"] == true) return;
  if (await pocketSafeChannel.invokeMethod<bool>("bankKeyHas") != false) return; // has a key, or isn't Android
  await updateSettings("psBankAsked", true, updateGlobalState: false);
  if (!context.mounted) return;
  final yes = await openPopup(
    context,
    title: "ps-bank-suggest".tr(),
    description: "ps-bank-suggest-desc".tr(),
    icon: Icons.account_balance_rounded,
    onCancel: () => Navigator.pop(context, false),
    onCancelLabel: "ps-bank-not-now".tr(),
    onSubmit: () => Navigator.pop(context, true),
    onSubmitLabel: "ps-bank-see-how".tr(),
  );
  if (yes == true && context.mounted) pushRoute(context, BankSetupPage());
}
