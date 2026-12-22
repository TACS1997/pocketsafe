import 'dart:convert';
import 'dart:io';
import 'package:budget/pocketsafe/statementCsv.dart';
import 'package:budget/pocketsafe/statementCards.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/pocketsafe/catchingPage.dart';
import 'package:budget/pocketsafe/native.dart';
import 'package:budget/pocketsafe/statementMatch.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/openSnackbar.dart';
import 'package:budget/widgets/globalSnackbar.dart';
import 'package:budget/widgets/settingsContainers.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:budget/widgets/util/appLinks.dart';
import 'package:budget/functions.dart';
import 'package:budget/database/tables.dart' show AllWallets;
import 'package:budget/widgets/framework/popupFramework.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:provider/provider.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' as intl;

/// Picks a bank statement PDF, reads it on the phone and opens the check page. Nothing is changed without a tap.
Future openStatementCheck(BuildContext context) async {
  final picked = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ["pdf", "csv"]);
  final String? path = picked?.files.single.path;
  if (path == null) return;
  if (path.toLowerCase().endsWith(".csv")) {
    // Bank CSV exports: UTF-8, or Windows-1252 from older bank sites
    final bytes = await File(path).readAsBytes();
    String text;
    try {
      text = utf8.decode(bytes);
    } catch (e) {
      text = latin1.decode(bytes);
    }
    final rows = parseStatementCsv(text);
    if (rows == null || rows.isEmpty) {
      openSnackbar(SnackbarMessage(title: "ps-statement-unknown".tr(), icon: Icons.error_outline_rounded));
      return;
    }
    await pushRoute(context, StatementCheckPage(rows: rows, addsUp: true));
    return;
  }
  Map? read;
  try {
    read = await pocketSafeChannel.invokeMethod("readStatement", {"path": path});
  } catch (e) {
    read = null;
  }
  if (read == null) {
    openSnackbar(SnackbarMessage(title: "ps-statement-unknown".tr(), icon: Icons.error_outline_rounded));
    return;
  }
  final rows = (read["rows"] as List).map((r) => StatementRow.fromNative(r as Map)).toList();
  await pushRoute(context, StatementCheckPage(rows: rows, addsUp: read["checked"] == true));
}

class StatementCheckPage extends StatefulWidget {
  const StatementCheckPage({required this.rows, required this.addsUp, super.key});
  final List<StatementRow> rows;
  final bool addsUp;
  @override
  State<StatementCheckPage> createState() => _StatementCheckPageState();
}

class _StatementCheckPageState extends State<StatementCheckPage> {
  StatementCheck<Transaction>? check;
  String walletPk = appStateSettings["selectedWalletPk"];
  String sortBy = "date"; // date | title | amount

  @override
  void initState() {
    super.initState();
    load();
  }

  Future load() async {
    final all = (await database.getAllTransactionsFromWallet(walletPk)).where((t) => t.paid);
    final app = all
        .map((t) => AppEntry<Transaction>(t, t.dateCreated, (t.amount * 100).round(), t.name))
        .toList();
    setState(() => check = checkStatement(widget.rows, app));
  }

  Future fix(RowCheck<Transaction> r) async {
    final t = r.entry!.item;
    final d = r.row.date;
    await database.createOrUpdateTransaction(t.copyWith(
      amount: r.row.cents / 100,
      dateCreated: DateTime(d.year, d.month, d.day, t.dateCreated.hour, t.dateCreated.minute),
    ));
    await load();
  }

  Future<Map<String, String?>> params(StatementRow r) async {
    final similar = await database.getSimilarAssociatedTitles(title: r.title, limit: 1, tryToCompleteSearch: true);
    return {
      "title": r.title,
      "amount": (r.cents / 100).toString(),
      "date": r.date.add(Duration(hours: 12)).toIso8601String(),
      "walletPk": walletPk,
      if (similar.isNotEmpty) "categoryPk": similar.first.category.categoryPk,
    };
  }

  Future add(StatementRow r) async {
    await processAddTransactionRouteFromParams(context, await params(r));
    await load();
  }

  /// Asks which account the statement is from (the matching is redone for it), then adds what's still missing
  /// quietly and says once at the end how many went in.
  Future addAll() async {
    final wallets = Provider.of<AllWallets>(context, listen: false).list;
    final String? picked = wallets.length < 2
        ? walletPk
        : await openBottomSheet(
            context,
            PopupFramework(
              title: "ps-statement-which-account".tr(),
              child: Column(children: [
                for (final w in wallets)
                  SettingsContainer(
                    title: w.name,
                    icon: w.walletPk == walletPk ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                    onTap: () => Navigator.pop(context, w.walletPk),
                  ),
              ]),
            ),
          );
    if (picked == null) return;
    walletPk = picked;
    await load();
    final missing = sorted(check!.rows.where((r) => r.state == RowState.missing).toList());
    if (missing.isEmpty) return;
    // One card per movement (see statementCards.dart); back stops, and the list shows what's left.
    final result = CardsResult();
    await pushRoute(context, StatementCardsPage(rows: missing.map((r) => r.row).toList(), walletPk: walletPk, result: result));
    await load();
    if (result.added + result.skipped > 0)
      openSnackbar(SnackbarMessage(
        title: "ps-statement-added".tr(namedArgs: {"added": result.added.toString(), "total": missing.length.toString()}),
        description: result.skipped > 0 ? "ps-cards-skipped".tr(namedArgs: {"n": result.skipped.toString()}) : null,
        icon: Icons.fact_check_rounded,
      ));
  }

  List<RowCheck<Transaction>> sorted(List<RowCheck<Transaction>> list) => list
    ..sort((a, b) => sortBy == "title"
        ? a.row.title.toLowerCase().compareTo(b.row.title.toLowerCase())
        : sortBy == "amount"
            ? a.row.cents.compareTo(b.row.cents)
            : a.row.date.compareTo(b.row.date));

  String day(DateTime d) => intl.DateFormat.MMMd(context.locale.toString()).format(d);

  Widget line(String title, String sub, List<Widget> buttons) => Padding(
        padding: const EdgeInsetsDirectional.symmetric(horizontal: 18, vertical: 4),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              TextFont(text: title, fontSize: 16, fontWeight: FontWeight.bold, maxLines: 2),
              TextFont(text: sub, fontSize: 13, maxLines: 3),
            ]),
          ),
          ...buttons,
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final c = check;
    final missing = sorted(c?.rows.where((r) => r.state == RowState.missing).toList() ?? []);
    final differs = sorted(c?.rows.where((r) => r.state == RowState.differs).toList() ?? []);
    final ok = c?.rows.where((r) => r.state == RowState.ok).length ?? 0;
    return PageFramework(
      title: "ps-statement-title".tr(),
      dragDownToDismiss: true,
      actions: [
        PopupMenuButton<String>(
          tooltip: "ps-sort".tr(),
          icon: Icon(Icons.sort_rounded),
          initialValue: sortBy,
          onSelected: (v) => setState(() => sortBy = v),
          itemBuilder: (_) => [
            PopupMenuItem(value: "date", child: Text("date".tr())),
            PopupMenuItem(value: "title", child: Text("ps-beneficiary".tr())),
            PopupMenuItem(value: "amount", child: Text("amount".tr())),
          ],
        ),
      ],
      listWidgets: [
        Padding(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 18, vertical: 8),
          child: TextFont(
            text: "ps-statement-summary".tr(namedArgs: {
                  "rows": widget.rows.length.toString(),
                  "ok": ok.toString(),
                }) +
                (widget.addsUp ? "" : "\n" + "ps-statement-not-checked".tr()),
            fontSize: 15,
            maxLines: 5,
          ),
        ),
        if (differs.isNotEmpty) SettingsHeader(title: "ps-statement-differs".tr()),
        for (final r in differs)
          line(
            r.row.title,
            "ps-statement-bank".tr() + ": " + caughtMoney(context, r.row.cents) + " · " + day(r.row.date) + "\n" +
                "ps-statement-app".tr() + ": " + r.entry!.title + " · " + caughtMoney(context, r.entry!.cents) +
                " · " + day(r.entry!.date),
            [FilledButton.tonal(onPressed: () => fix(r), child: Text("ps-statement-fix".tr()))],
          ),
        if (missing.isNotEmpty) SettingsHeader(title: "ps-statement-missing".tr()),
        if (missing.length > 1)
          Padding(
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 18),
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(onPressed: addAll, child: Text("ps-statement-add-all".tr())),
            ),
          ),
        for (final r in missing)
          line(r.row.title, caughtMoney(context, r.row.cents) + " · " + day(r.row.date) + "\n" + r.row.description,
              [FilledButton.tonal(onPressed: () => add(r.row), child: Text("add".tr()))]),
        if ((c?.appOnly ?? []).isNotEmpty) SettingsHeader(title: "ps-statement-app-only".tr()),
        for (final e in c?.appOnly ?? <AppEntry<Transaction>>[])
          line(e.title, caughtMoney(context, e.cents) + " · " + day(e.date), []),
        SizedBox(height: 40),
      ],
    );
  }
}
