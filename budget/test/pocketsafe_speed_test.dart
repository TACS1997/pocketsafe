import 'dart:io';
import 'package:budget/database/initializeDefaultDatabase.dart';
import 'package:budget/database/platform/shared.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The app's real connection, on a file (the other tests use one in memory).
void main() {
  test("a file made before the index opens with its data, uses the index, and reads see the last write", () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = Directory.systemTemp.createTempSync("pstest");
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        MethodChannel("plugins.flutter.io/path_provider"), (_) async => dir.path);

    database = await constructDb("db");
    await database.createOrUpdateWallet(defaultWallet().copyWith(walletPk: "a", name: "Old"));
    await database.customStatement("DROP INDEX ps_tx_wallet");
    await database.close();

    database = await constructDb("db");
    expect((await database.getAllWallets()).single.name, "Old");
    final plan = await database.customSelect("EXPLAIN QUERY PLAN SELECT * FROM transactions WHERE wallet_fk = 'a'").get();
    expect(plan.single.data["detail"], contains("ps_tx_wallet"));

    int signals = 0;
    final sub = database.watchAllForAutoSync().listen((_) => signals++);
    await Future.delayed(Duration(milliseconds: 50));
    expect(signals, 1);
    for (var i = 0; i < 20; i++) {
      await database.createOrUpdateWallet(defaultWallet().copyWith(walletPk: "a", name: "New $i"));
      expect((await database.getAllWallets()).single.name, "New $i");
    }
    await Future.delayed(Duration(milliseconds: 50));
    expect(signals, greaterThan(1));
    await sub.cancel();
    await database.close();
    dir.deleteSync(recursive: true);
  });
}
