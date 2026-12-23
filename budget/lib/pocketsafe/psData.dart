// PocketSafe: one shared read of all transactions for the charts and reports, cached for 30 s
// (so Home and Insights don't read the whole database again and again).
import 'package:budget/database/tables.dart';
import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:budget/pocketsafe/insightsLogic.dart' show Line;
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/pocketsafe/psWidgets.dart' show psWidgetsChanged;

class PsData {
  PsData(this.all, this.wallets, this.categories);
  final List<Transaction> all;
  final List<TransactionWallet> wallets;
  final Map<String, TransactionCategory> categories;

  /// The "Shared" account (other people's lines) counts only when chosen in Features.
  bool counts(Transaction t) => appStateSettings["psPartnerInTotals"] == true || t.walletFk != appStateSettings["psPartnerWallet"];

  Line line(Transaction t) => Line(t.name, t.amount, t.dateCreated, category: categories[t.categoryFk]?.name, wallet: t.walletFk, paid: t.paid);

  /// Every paid line that moves money (for net worth and age of money).
  late final List<Line> paid = [for (final t in all) if (t.paid && counts(t)) line(t)];

  /// Real spending and income: no transfers/corrections, loans or one-off loans.
  late final List<Line> spending = [
    for (final t in all)
      if (t.paid &&
          counts(t) &&
          t.categoryFk != "0" &&
          t.objectiveLoanFk == null &&
          t.type != TransactionSpecialType.credit &&
          t.type != TransactionSpecialType.debt)
        line(t)
  ];
}

PsData? _cache;
DateTime _cachedAt = DateTime(2000);

Future<PsData> psData({bool fresh = false}) async {
  if (!fresh && _cache != null && DateTime.now().difference(_cachedAt).inSeconds < 30) return _cache!;
  final d = PsData(
    await database.select(database.transactions).get(),
    await database.getAllWallets(),
    {for (final c in await database.getAllCategories()) c.categoryPk: c},
  );
  _cachedAt = DateTime.now();
  return _cache = d;
}

/// Drops the cached read (called by the database after any transaction change).
/// Goes up on every change, so screens like the Home insights card can reload.
final psDataVersion = ValueNotifier<int>(0);

void psDataChanged() {
  _cache = null;
  psDataVersion.value++;
  psWidgetsChanged();
}
