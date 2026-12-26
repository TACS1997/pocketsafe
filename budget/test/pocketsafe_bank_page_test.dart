// The bank connection's pages on a throwaway in-memory database, with a made-up bank: guide, login, first check.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:budget/database/initializeDefaultDatabase.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/pocketsafe/bankLink.dart';
import 'package:budget/pocketsafe/bankPage.dart';
import 'package:budget/pocketsafe/native.dart';
import 'package:budget/struct/currencyFunctions.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/defaultPreferences.dart';
import 'package:budget/struct/languageMap.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/globalSnackbar.dart';
import 'package:budget/widgets/navigationFramework.dart' show entireAppLoaded, navigatorKey, snackbarKey;
import 'package:budget/widgets/watchAllWallets.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  bool hasKey = false;
  String? copied;
  final shots = Platform.environment["PS_SHOTS"]; // a folder: saves what the pages look like

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    SharedPreferences.setMockInitialValues({});
    sharedPreferences = await SharedPreferences.getInstance();
    await EasyLocalization.ensureInitialized();
    await loadCurrencyJSON();
    await loadLanguageNamesJSON();
    if (shots != null) {
      for (final f in ["Avenir", "Inter", "DMSans"]) {
        await (FontLoader(f)..addFont(File("C:/Windows/Fonts/segoeui.ttf").readAsBytes().then((b) => ByteData.view(b.buffer)))).load();
      }
    }
  });

  setUp(() async {
    hasKey = false;
    copied = null;
    entireAppLoaded = true;
    await sharedPreferences.remove("psBank");
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(pocketSafeChannel, (c) async => c.method == "bankToken" ? "token" : c.method == "bankKeyHas" ? hasKey : true);
    messenger.setMockMethodCallHandler(SystemChannels.platform, (c) async {
      if (c.method == "Clipboard.setData") copied = c.arguments["text"];
      return null;
    });
  });

  Future<BuildContext> start(WidgetTester t, Widget page, {double height = 2340}) async {
    appStateSettings = await getDefaultPreferences();
    database = FinanceDatabase(NativeDatabase.memory());
    await database.createOrUpdateWallet(defaultWallet());
    rootBundle.clear();
    t.view.physicalSize = Size(1080, height);
    t.view.devicePixelRatio = 2.6;
    addTearDown(t.view.reset);
    await t.pumpWidget(RepaintBoundary(
      key: ValueKey("shot"),
      child: InitializeLocalizations(
        child: Builder(
          builder: (context) => MaterialApp(
            navigatorKey: navigatorKey,
            debugShowCheckedModeBanner: false,
            localizationsDelegates: context.localizationDelegates,
            supportedLocales: context.supportedLocales,
            locale: context.locale,
            builder: (_, child) =>
                WatchSelectedWalletPk(child: WatchAllWallets(child: Stack(children: [child!, GlobalSnackbar(key: snackbarKey)]))),
            home: page,
          ),
        ),
      ),
    ));
    await t.runAsync(() => Future.delayed(Duration(milliseconds: 500)));
    await t.pumpAndSettle();
    return navigatorKey.currentContext!;
  }

  Future<void> shot(WidgetTester t, String name) async {
    if (shots == null) return;
    await t.runAsync(() async {
      final image = await (t.renderObject(find.byKey(ValueKey("shot"))) as RenderRepaintBoundary).toImage(pixelRatio: 1.2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      await File("$shots/$name.png").writeAsBytes(png!.buffer.asUint8List());
    });
  }

  /// The messages at the top leave one after the other, each on its own timer.
  Future<void> quiet(WidgetTester t) async {
    for (var i = 0; i < 30; i++) await t.pump(Duration(seconds: 1));
    await t.pumpAndSettle();
  }

  /// Then closes the page and waits for the pause of a long title that scrolls by itself.
  Future<void> close(WidgetTester t) async {
    await quiet(t);
    await t.pumpWidget(SizedBox());
    await t.pump(Duration(seconds: 3));
  }

  testWidgets("the guide copies every field; without a key the bank can't be chosen", (t) async {
    await start(t, BankSetupPage(), height: 7000);
    await shot(t, "guide");
    for (final (label, value) in bankFormFields) {
      expect(find.text(label), findsOneWidget);
      await t.tap(find.text(value));
      await t.pump();
      expect(copied, value);
    }
    expect(t.widget<FilledButton>(find.widgetWithText(FilledButton, "Choose your bank")).onPressed, null);
    await close(t);
  });

  testWidgets("back from the bank: connected, read once, and the new line waits to be checked", (t) async {
    hasKey = true;
    bankClient = MockClient((r) async => http.Response(
        jsonEncode(r.url.path == "/sessions"
            ? {
                "session_id": "s", "access": {"valid_until": "2099-01-01T00:00:00Z"},
                "accounts": [{"uid": "u", "identification_hash": "h", "product": "Conta Exemplo", "account_id": {"iban": "PT50000000000000000001234"}}]
              }
            : {
                "transactions": [
                  {"status": "BOOK", "credit_debit_indicator": "DBIT", "transaction_amount": {"amount": "12.40", "currency": "EUR"},
                    "booking_date": DateTime.now().toIso8601String().substring(0, 10), "creditor": {"name": "Loja Teste"}}
                ]
              }),
        200));
    final context = await start(t, SizedBox());
    await editBank((d) => d["pending"] = {"state": "st", "bank": "Banco Exemplo", "country": "PT", "max": 1});
    await finishBankLogin(context, "https://example.com/?state=st&code=c", pasted: true);
    await t.pumpAndSettle();
    expect(bankData()["pending"], null);
    expect(find.text("Conta Exemplo ··1234"), findsOneWidget);
    expect(find.textContaining("1 to check"), findsOneWidget);
    expect(await database.select(database.transactions).get(), isEmpty); // nothing added by itself
    await quiet(t);
    await shot(t, "bank");
    await t.tap(find.text("Conta Exemplo ··1234"));
    await t.pumpAndSettle();
    expect(find.text("Loja Teste"), findsWidgets);
    expect(sharedPreferences.getString("psStatementOpen"), null); // an unfinished statement check isn't replaced
    await shot(t, "check");
    await close(t);
  });

  testWidgets("another bank: link it at Enable Banking, then log in here", (t) async {
    hasKey = true;
    await start(t, BankSetupPage(more: true));
    expect(find.byType(CircleAvatar), findsNWidgets(2));
    expect(t.widget<FilledButton>(find.widgetWithText(FilledButton, "Choose your bank")).onPressed, isNotNull);
    await shot(t, "more");
    await close(t);
  });
}
