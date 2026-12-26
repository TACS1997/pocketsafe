// PocketSafe: before a receipt or a caught purchase is added, asks whether it's already in the app.
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart' show pushRoute;
import 'package:budget/pages/addTransactionPage.dart' show AddTransactionPage;
import 'package:budget/pocketsafe/catchingPage.dart' show caughtMoney;
import 'package:budget/pocketsafe/statementMatch.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/struct/upcomingTransactionsFunctions.dart' show markAsPaid;
import 'package:budget/widgets/globalSnackbar.dart';
import 'package:budget/widgets/openPopup.dart' show RoutesToPopAfterDelete;
import 'package:budget/widgets/openSnackbar.dart';
import 'package:drift/drift.dart' show BooleanExpressionOperators, ComparableExpr;
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// add: nothing like it, or the user said it's another one · used: it was already there, now updated · closed: no answer
enum Recorded { add, used, closed }

/// [cents] spent (0 = not known) on [date] at [title]. [note] is what the receipt or the bank said: it goes in the
/// note of the line it turns out to be. [charged]: the money left, so a scheduled line gets paid.
Future<Recorded> checkRecorded(BuildContext context,
    {required int cents, required DateTime date, required String title, required String note, bool charged = true}) async {
  const scheduled = {TransactionSpecialType.upcoming, TransactionSpecialType.subscription, TransactionSpecialType.repetitive};
  final near = await (database.select(database.transactions)
        ..where((t) =>
            t.dateCreated.isBetweenValues(date.subtract(Duration(days: 8)), date.add(Duration(days: 8))) &
            t.categoryFk.equals("0").not()))
      .get();
  final found = purchaseCandidates(
    StatementRow(date, title, title, -cents),
    [
      for (final t in near)
        if (t.walletFk != appStateSettings["psPartnerWallet"] && (t.paid || (scheduled.contains(t.type) && !t.skipPaid)))
          AppEntry(t, t.dateCreated, (t.amount * 100).round(), t.name, paid: t.paid)
    ],
  );
  if (found.isEmpty) return Recorded.add;
  if (!context.mounted) return Recorded.closed;

  final day = DateFormat.MMMd(context.locale.toString());
  final Object? answer = await showDialog(
    context: context,
    barrierDismissible: false,
    builder: (c) => AlertDialog(
      title: Text("ps-recorded-title".tr()),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text("ps-recorded-body".tr(namedArgs: {
            "what": [title, if (cents != 0) caughtMoney(context, cents), day.format(date)].join(", "),
          })),
          for (final e in found)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(e.title.trim().isEmpty ? "ps-recorded-untitled".tr() : e.title),
              subtitle: Text([
                caughtMoney(context, -e.cents),
                day.format(e.date),
                if (!e.paid) "ps-statement-scheduled".tr(),
              ].join(", ")),
              trailing: FilledButton.tonal(
                  onPressed: () => Navigator.pop(c, e.item), child: Text("ps-statement-this".tr())),
            ),
        ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(c, true), child: Text("ps-recorded-new".tr()))],
    ),
  );
  if (answer == true) return Recorded.add;
  if (answer is! Transaction) return Recorded.closed;

  if (!answer.paid && charged) await markAsPaid(transaction: answer); // also creates the next repeat
  final t = await database.getTransactionFromPk(answer.transactionPk);
  final grown = [if (t.note.trim().isNotEmpty) t.note, note.trim()].join("\n");
  await database.createOrUpdateTransaction(t.copyWith(
    dateCreated: !answer.paid && charged ? date : null, // markAsPaid moved it to today
    note: note.trim().isEmpty || t.note.contains(note.trim()) || grown.length > NOTE_LIMIT ? null : grown,
  ));
  openSnackbar(SnackbarMessage(title: "ps-recorded-used".tr(), icon: Icons.fact_check_rounded));
  // Another amount: never changed on its own, the line opens so you decide.
  if (cents != 0 && (t.amount * 100).round() != -cents && context.mounted)
    await pushRoute(context, AddTransactionPage(
        transaction: await database.getTransactionFromPk(t.transactionPk), routesToPopAfterDelete: RoutesToPopAfterDelete.One));
  return Recorded.used;
}
