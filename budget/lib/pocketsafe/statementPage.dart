import 'dart:convert';
import 'dart:io';
import 'package:budget/pocketsafe/statementCsv.dart';
import 'package:budget/pocketsafe/catching.dart' show addViaPage, psLearned;
import 'package:budget/pocketsafe/autoFeatures.dart' show psRuleFor;
import 'package:budget/pocketsafe/caughtInfo.dart' show tidyShop, caughtKey;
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
    final String? walletPk = await pickStatementWallet(context, "csv:" + (statementBank(text) ?? text.split("\n").first.trim()), statementBank(text));
    if (walletPk == null) return;
    await pushRoute(context, StatementCheckPage(rows: rows, addsUp: true, walletPk: walletPk));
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
  final String? walletPk = await pickStatementWallet(context, "pdf:novobanco", "novobanco");
  if (walletPk == null) return;
  await pushRoute(context, StatementCheckPage(rows: rows, addsUp: read["checked"] == true, walletPk: walletPk));
}

/// Which account the statement is from, asked once, before anything is compared or added. The one chosen last time
/// for this kind of file (or whose name has the bank's name) comes first and is marked.
Future<String?> pickStatementWallet(BuildContext context, String key, String? bank) async {
  final wallets = Provider.of<AllWallets>(context, listen: false).list;
  if (wallets.isEmpty) return appStateSettings["selectedWalletPk"];
  String plain(String s) => s.toLowerCase().replaceAll(" ", "");
  final String guess = psLearned("psStatementWallets")[key] ??
      wallets.where((w) => bank != null && plain(w.name).contains(plain(bank))).firstOrNull?.walletPk ??
      appStateSettings["selectedWalletPk"];
  if (wallets.length < 2) return wallets.first.walletPk;
  final ordered = [...wallets.where((w) => w.walletPk == guess), ...wallets.where((w) => w.walletPk != guess)];
  final String? picked = await openBottomSheet(
    context,
    PopupFramework(
      title: "ps-statement-which-account".tr(),
      child: Column(children: [
        for (final w in ordered)
          SettingsContainer(
            title: w.name,
            icon: w.walletPk == guess ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
            onTap: () => Navigator.pop(context, w.walletPk),
          ),
      ]),
    ),
  );
  if (picked != null) await updateSettings("psStatementWallets", psLearned("psStatementWallets")..[key] = picked, updateGlobalState: false);
  return picked;
}

class StatementCheckPage extends StatefulWidget {
  const StatementCheckPage({required this.rows, required this.addsUp, required this.walletPk, super.key});
  final List<StatementRow> rows;
  final bool addsUp;
  final String walletPk; // every comparison and every line added uses this account
  @override
  State<StatementCheckPage> createState() => _StatementCheckPageState();
}

class _StatementCheckPageState extends State<StatementCheckPage> {
  StatementCheck<Transaction>? check;
  late final String walletPk = widget.walletPk;
  String sortBy = "date"; // date | title | amount
  // Lines added or fixed here stay where they are with a ✓; the matching is only redone when the account changes,
  // so adding one line never makes another one jump or vanish.
  final Set<StatementRow> added = {}, fixed = {};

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
    setState(() => fixed.add(r.row));
  }

  /// The normal Add page's fields from the statement: name, amount, day, account, the category you used for this
  /// name before (with its subcategory) and the bank's full description as the note.
  Future<Map<String, String?>> params(StatementRow r) async {
    final title = shownTitle(r);
    final similar = await database.getSimilarAssociatedTitles(title: title, limit: 1, tryToCompleteSearch: true);
    final rule = psRuleFor(title) ?? psRuleFor(r.description); // its category only: the account is the one you chose
    final TransactionCategory? cat = rule?["categoryPk"] != null
        ? await database.getCategoryInstanceOrNull(rule!["categoryPk"])
        : similar.firstOrNull?.category;
    // Never suggest Balance Correction ("0"): the app treats it as a transfer and pairs it with another account.
    return {
      "title": title,
      "amount": (r.cents / 100).toString(),
      "date": r.date.add(Duration(hours: 12)).toIso8601String(),
      "walletPk": walletPk,
      if (r.description != title) "notes": r.description, // the bank's own text, now that the name is cleaned
      if (cat != null && cat.categoryPk != "0") "categoryPk": cat.mainCategoryPk ?? cat.categoryPk,
      if (cat?.mainCategoryPk != null) "subcategoryPk": cat!.categoryPk,
    };
  }

  /// The name you gave this line before, else the bank's text without its codes, tidied.
  String shownTitle(StatementRow r) =>
      psLearned("psCatchNames")[caughtKey(r.title)] ?? tidyShop(cleanStatementTitle(r.title, pt: context.locale.languageCode == "pt"));

  Future<bool> add(StatementRow r) async {
    final p = await params(r);
    final saved = await addViaPage(context, p);
    if (saved == null) return false;
    // A name you changed on the Add page is used for this bank text from then on (here and in caught notifications).
    if (saved.name.trim().isNotEmpty && saved.name != p["title"])
      await updateSettings("psCatchNames", psLearned("psCatchNames")..[caughtKey(r.title)] = saved.name, updateGlobalState: false);
    setState(() => added.add(r));
    return true;
  }

  /// Opens the normal Add page for each missing line in turn: saving opens the next, going back stops.
  Future addAll() async {
    final todo = sorted(check!.rows.where((r) => r.state == RowState.missing && !added.contains(r.row)).toList());
    var n = 0;
    for (final r in todo) {
      if (!mounted || !await add(r.row)) break;
      n++;
    }
    if (n > 0 && mounted)
      openSnackbar(SnackbarMessage(
        title: "ps-statement-added".tr(namedArgs: {"added": n.toString(), "total": todo.length.toString()}),
        icon: Icons.fact_check_rounded,
      ));
  }

  Widget done(String key) => Padding(
        padding: const EdgeInsetsDirectional.symmetric(horizontal: 12),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.check_circle_rounded, color: Theme.of(context).colorScheme.primary, size: 20),
          SizedBox(width: 4),
          TextFont(text: key.tr(), fontSize: 14),
        ]),
      );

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
    final waiting = missing.where((r) => !added.contains(r.row)).length;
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
            [fixed.contains(r.row) ? done("ps-statement-fixed") : FilledButton.tonal(onPressed: () => fix(r), child: Text("ps-statement-fix".tr()))],
          ),
        if (missing.isNotEmpty) SettingsHeader(title: "ps-statement-missing".tr()),
        if (waiting > 1)
          Padding(
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 18),
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(onPressed: addAll, child: Text("ps-statement-add-all".tr())),
            ),
          ),
        for (final r in missing)
          line(shownTitle(r.row), caughtMoney(context, r.row.cents) + " · " + day(r.row.date) + "\n" + r.row.description, [
            added.contains(r.row)
                ? done("ps-statement-was-added")
                : FilledButton.tonal(onPressed: () => add(r.row), child: Text("add".tr())),
          ]),
        if ((c?.appOnly ?? []).isNotEmpty) SettingsHeader(title: "ps-statement-app-only".tr()),
        for (final e in c?.appOnly ?? <AppEntry<Transaction>>[])
          line(e.title, caughtMoney(context, e.cents) + " · " + day(e.date), []),
        SizedBox(height: 40),
      ],
    );
  }
}
