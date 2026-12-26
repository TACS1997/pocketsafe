import 'dart:convert';
import 'dart:io';
import 'package:budget/pocketsafe/statementCsv.dart';
import 'package:budget/pocketsafe/catching.dart' show addViaPage, psLearned;
import 'package:budget/pocketsafe/autoFeatures.dart' show psRuleFor;
import 'package:budget/pocketsafe/caughtInfo.dart' show tidyShop, caughtKey;
import 'package:budget/database/tables.dart';
import 'package:budget/pages/addTransactionPage.dart' show AddTransactionPage;
import 'package:budget/pocketsafe/catchingPage.dart';
import 'package:drift/drift.dart' show BooleanExpressionOperators, ComparableExpr, StringExpressionOperators;
import 'package:budget/struct/upcomingTransactionsFunctions.dart' show markAsPaid;
import 'package:budget/pocketsafe/native.dart';
import 'package:budget/pocketsafe/statementMatch.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/colors.dart' show getColor;
import 'package:budget/widgets/categoryIcon.dart';
import 'package:budget/widgets/dateDivider.dart';
import 'package:budget/widgets/saveBottomButton.dart';
import 'package:budget/widgets/tappable.dart';
import 'package:budget/widgets/openSnackbar.dart';
import 'package:budget/widgets/openPopup.dart' show RoutesToPopAfterDelete, openPopup;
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
/// [path]: a file already chosen (opened or shared from the email).
Future openStatementCheck(BuildContext context, {String? path}) async {
  final unfinished = await savedStatement();
  if (unfinished != null) {
    final bool? resume = await askContinue(context, unfinished);
    if (resume == null) return;
    if (resume) {
      await pushRoute(context, StatementCheckPage.resume(unfinished));
      return;
    }
    // The old one is only replaced when the new one opens: cancelling the file picker loses nothing.
  }
  path ??= (await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ["pdf", "csv"]))?.files.single.path;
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
  await pushRoute(context, StatementCheckPage(
      rows: rows,
      addsUp: read["checked"] == true,
      walletPk: walletPk,
      period: read["from"] == null || read["to"] == null ? null : (statementDay(read["from"]), statementDay(read["to"]))));
}

/// The check left in the middle (its own key on this phone, not in the settings: those are saved whole on every change).
const _savedKey = "psStatementOpen";

Future<Map<String, dynamic>?> savedStatement() async {
  try {
    final Map<String, dynamic>? saved = jsonDecode(sharedPreferences.getString(_savedKey) ?? "null");
    // from the database: the provider's list is still empty when a shared file starts the app
    final wallet = saved == null ? null : await database.getWalletInstanceOrNull(saved["walletPk"]);
    return wallet == null ? null : (saved!..["account"] = wallet.name);
  } catch (e) {
    return null;
  }
}

/// true = continue the unfinished check, false = start a new one, null = neither.
Future<bool?> askContinue(BuildContext context, Map<String, dynamic> saved) async {
  final format = intl.DateFormat.MMMd(context.locale.toString());
  while (true) {
    final bool? resume = await openBottomSheet(
      context,
      PopupFramework(
        title: "ps-statement-unfinished".tr(),
        subtitle: "ps-statement-unfinished-desc".tr(namedArgs: {
          "account": saved["account"],
          "from": format.format(DateTime.parse(saved["from"])),
          "to": format.format(DateTime.parse(saved["to"])),
          "n": saved["left"].toString(),
        }),
        child: Column(children: [
          SettingsContainer(
            title: "ps-statement-continue".tr(),
            icon: Icons.play_arrow_rounded,
            onTap: () => Navigator.pop(context, true),
          ),
          SettingsContainer(
            title: "ps-statement-start-new".tr(),
            icon: Icons.note_add_rounded,
            onTap: () => Navigator.pop(context, false),
          ),
        ]),
      ),
    );
    final touched = (saved["rows"] as List).any((r) => ["pk", "skip", "note"].any((k) => r[k] != null));
    if (resume != false || !touched) return resume;
    final sure = await openPopup(
      context,
      title: "ps-statement-start-new-q".tr(),
      description: "ps-statement-start-new-desc".tr(),
      icon: Icons.warning_amber_rounded,
      onCancel: () => Navigator.pop(context, false),
      onCancelLabel: "cancel".tr(),
      onSubmit: () => Navigator.pop(context, true),
      onSubmitLabel: "ps-statement-start-new".tr(),
    );
    if (sure == true) return false;
  }
}

/// Which account the statement is from, asked once, before anything is compared or added. The one chosen last time
/// for this kind of file (or whose name has the bank's name) comes first and is marked.
/// [title]: which account it is, when the question alone doesn't say.
Future<String?> pickStatementWallet(BuildContext context, String key, String? bank, {String? title}) async {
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
      title: title ?? "ps-statement-which-account".tr(),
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

/// What the app has in the account, ready to compare: scheduled lines too (Cashew's getAllTransactionsFromWallet leaves
/// those out). [links]: the bank lines each one was checked against before.
/// Only the days that [rows] and [period] could be compared with.
Future<List<AppEntry<Transaction>>> statementEntries(String walletPk, Map links, List<StatementRow> rows, (DateTime, DateTime) period) async {
  final days = [period.$1, period.$2, for (final r in rows) r.date]..sort();
  const scheduled = {TransactionSpecialType.upcoming, TransactionSpecialType.subscription, TransactionSpecialType.repetitive};
  return [
    for (final t in await (database.select(database.transactions)
          ..where((t) =>
              t.walletFk.equals(walletPk) &
              t.dateCreated.isBetweenValues(days.first.subtract(Duration(days: 9)), days.last.add(Duration(days: 9)))))
        .get())
      // unpaid loans are settled ones, not scheduled payments
      if (t.paid || (scheduled.contains(t.type) && !t.skipPaid)) entryOf(t, links)
  ];
}

/// The names you gave these shops before: when adding one, or when answering "It's this one" (psBankNames).
void knowNames(List<StatementRow> rows) {
  final caught = psLearned("psCatchNames"), said = psLearned("psBankNames");
  for (final r in rows) r.knownAs = "${caught[caughtKey(r.title)] ?? ""} ${said[caughtKey(r.title)] ?? ""}".trim();
}

AppEntry<Transaction> entryOf(Transaction t, Map links) => AppEntry(t, t.dateCreated, (t.amount * 100).round(), t.name,
    note: t.note, paid: t.paid, link: links[t.transactionPk]);

class StatementCheckPage extends StatefulWidget {
  const StatementCheckPage({required this.rows, required this.addsUp, required this.walletPk, this.period, this.live = false, super.key})
      : saved = null;

  /// The check left in the middle, as [_StatementCheckPageState.save] wrote it.
  StatementCheckPage.resume(Map<String, dynamic> this.saved, {super.key})
      : rows = [for (final r in saved["rows"]) StatementRow.fromNative(r)],
        addsUp = saved["addsUp"],
        walletPk = saved["walletPk"],
        live = false,
        period = (DateTime.parse(saved["from"]), DateTime.parse(saved["to"]));

  /// Lines read from the bank connection, not a file. They can be read again, so the check isn't kept for later (it would
  /// replace a statement's), and nothing is created before a tap. The bank dates a line differently there than on its
  /// statement, so the two remember their checked lines apart.
  final bool live;

  final Map<String, dynamic>? saved;
  final (DateTime, DateTime)? period; // the days printed on the statement
  final List<StatementRow> rows;
  final bool addsUp;
  final String walletPk; // every comparison and every line added uses this account
  @override
  State<StatementCheckPage> createState() => _StatementCheckPageState();
}

/// How "Not in the app" lines are created (setting psStatementNew): button = one tap creates the ones whose category
/// is known, the rest open the Add page · one = every line opens it · open = the known ones as soon as the page opens.
const _newModes = ["button", "one", "open"];

class _StatementCheckPageState extends State<StatementCheckPage> {
  late final String walletPk = widget.walletPk;
  String sortBy = "date"; // date | title | amount
  // The matching is done once: lines keep their place and get a ✓ when done, so nothing jumps or vanishes.
  StatementCheck<Transaction>? check;
  List<AppEntry<Transaction>> app = [];
  final Map<StatementRow, RowCheck<Transaction>> now = {}; // rows answered under "Is it this one?"
  final Map<StatementRow, String> done = {}; // row → the ✓ text's key
  final Map<StatementRow, Set<RowNews>> skip = {}; // bank details unticked by the user
  final Map<StatementRow, String> bankNote = {}; // the bank's text as changed by the user, for the note
  final Map<String, Transaction?> opened = {}; // app-only lines edited from here (null = deleted)
  final Set<String> taken = {}; // app lines matched to a row
  final Map<StatementRow, String> matched = {}; // row → the app line you chose, corrected or added for it
  int? appBalance;
  late final (DateTime, DateTime) period = widget.period ?? statementPeriod(widget.rows);
  String tab = "review"; // review | new | ok | app
  final Map<StatementRow, String> suggested = {}; // category each missing line would get
  final Map<StatementRow, String> titles = {}; // shownTitle, worked out once
  Map<String, TransactionCategory> categories = {}; // so no icon reads the database by itself
  bool busy = false;

  RowCheck<Transaction> current(RowCheck<Transaction> r) => now[r.row] ?? r;
  /// To be created: not in the app, or its only guess was used for another row.
  bool isMissing(RowCheck<Transaction> original) =>
      original.state == RowState.missing ||
      (original.state == RowState.maybe && now[original.row] == null && original.lines.any((e) => taken.contains(e.item.transactionPk)));

  /// From the bank connection, a line found with the right amount is right: its day at the bank and the bank's text only
  /// matter if you want them (tap it). On a statement every difference is still asked.
  bool quiet(RowCheck<Transaction> r) =>
      widget.live && r.state == RowState.news && r.news.difference({RowNews.note, RowNews.date}).isEmpty;
  String get newMode => appStateSettings["psStatementNew"] ?? "button";

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    save(); // every answer goes through here, so leaving at any moment loses nothing
  }

  /// Keeps the check for the next time, until every line of the statement is settled.
  void save() {
    final rows = check?.rows;
    if (rows == null || widget.live) return;
    final left = rows.where((r) => r.state != RowState.ok && !done.containsKey(r.row)).length;
    if (left == 0) {
      sharedPreferences.remove(_savedKey);
      return;
    }
    sharedPreferences.setString(_savedKey, jsonEncode({
      "walletPk": walletPk,
      "addsUp": widget.addsUp,
      "from": period.$1.toIso8601String(),
      "to": period.$2.toIso8601String(),
      "left": left,
      "tab": tab,
      "sortBy": sortBy,
      "rows": [
        for (final r in widget.rows)
          {
            ...r.toMap(),
            if (matched[r] != null) "pk": matched[r],
            if (done[r] != null) "done": done[r],
            if (skip[r]?.isNotEmpty == true) "skip": [for (final n in skip[r]!) n.name],
            if (bankNote[r] != null) "note": bankNote[r],
          }
      ],
    }));
  }

  /// Puts back the answers of a check left in the middle. Returns the rows that need no matching; one whose app line
  /// was deleted since is compared again.
  Future<Map<StatementRow, RowCheck<Transaction>>> restore(Map links) async {
    final saved = (widget.saved?["rows"] ?? []) as List;
    final pks = [for (final m in saved) if (m["pk"] != null) m["pk"] as String];
    // by key, not by account: a line can be added to another one
    final lines = {
      for (final t in await (database.select(database.transactions)..where((t) => t.transactionPk.isIn(pks))).get()) t.transactionPk: t
    };
    final fixed = <StatementRow, RowCheck<Transaction>>{};
    for (final (i, m) in saved.indexed) {
      final row = widget.rows[i];
      if (m["skip"] != null) skip[row] = {for (final n in m["skip"]) RowNews.values.byName(n)};
      if (m["note"] != null) bankNote[row] = m["note"];
      final t = lines[m["pk"]];
      if (t == null) continue;
      if (m["done"] != null) taken.addAll([for (final l in links.entries) if (l.value == row.link) l.key]); // all of a divided one
      matched[row] = t.transactionPk;
      taken.add(t.transactionPk);
      suggested[row] = t.subCategoryFk ?? t.categoryFk;
      if (m["done"] != null) done[row] = m["done"];
      final e = entryOf(t, links);
      final news = m["done"] != null ? <RowNews>{} : rowNews(row, e);
      fixed[row] = RowCheck(row, news.isEmpty ? RowState.ok : RowState.news, e, news);
    }
    return fixed;
  }

  late final String linksKey = widget.live ? "psBankLinks" : "psStatementLinks";

  Future load() async {
    final links = psLearned(linksKey);
    app = await statementEntries(walletPk, links, widget.rows, period);
    categories = {for (final c in await database.select(database.categories).get()) c.categoryPk: c};
    knowNames(widget.rows);
    final fixed = await restore(links);
    app.removeWhere((e) => taken.contains(e.item.transactionPk));
    final fresh = checkStatement([for (final r in widget.rows) if (!fixed.containsKey(r)) r], app, period: period);
    final found = {...fixed, for (final r in fresh.rows) r.row: quiet(r) ? RowCheck(r.row, RowState.ok, r.entry, r.news) : r};
    final c = StatementCheck([for (final r in widget.rows) found[r]!], fresh.appOnly);
    taken.addAll([for (final r in c.rows) if (r.state != RowState.maybe) for (final e in r.lines) e.item.transactionPk]);
    await link({for (final r in c.rows) if (r.state == RowState.ok && !done.containsKey(r.row)) for (final e in r.lines) e.item.transactionPk: r.row});
    await refreshBalance();
    if (!mounted) return; // closed while loading
    setState(() {
      check = c;
      final states = {for (final r in c.rows) r.state};
      tab = states.contains(RowState.news) || states.contains(RowState.maybe)
          ? "review"
          : states.contains(RowState.missing) ? "new" : c.appOnly.isNotEmpty ? "app" : "ok";
      tab = widget.saved?["tab"] ?? tab;
      sortBy = widget.saved?["sortBy"] ?? sortBy;
    });
    if (newMode == "open" && !widget.live) run(() => addAll(ask: false));
    // the lines are already on screen: their likely categories follow, all at once
    final likely = <StatementRow, String>{};
    for (final r in c.rows) {
      if (r.state != RowState.missing && r.state != RowState.maybe) continue;
      if (!mounted) return;
      final p = await params(r.row);
      final String? category = p["subcategoryPk"] ?? p["categoryPk"];
      if (category != null) likely[r.row] = category;
    }
    if (mounted && likely.isNotEmpty) setState(() => likely.forEach((r, c) => suggested.putIfAbsent(r, () => c)));
  }

  /// Remembers which app lines were checked against which statement rows (the newest 800).
  Future link(Map<String, StatementRow> checked) async {
    if (checked.isEmpty) return;
    final links = psLearned(linksKey);
    for (final e in checked.entries) {
      links.remove(e.key); // back in at the end: the oldest go first
      links[e.key] = e.value.link;
    }
    for (final k in links.keys.take(links.length > 800 ? links.length - 800 : 0).toList()) links.remove(k);
    await updateSettings(linksKey, links, updateGlobalState: false);
  }

  /// The account's balance in the app at the end of the statement: its lines up to then, plus the ones matched to it
  /// that you dated a little later, minus the ones already found on the next statement. Shown at the next setState.
  Future refreshBalance() async {
    final end = DateTime(period.$2.year, period.$2.month, period.$2.day + 1);
    final links = psLearned(linksKey);
    final tx = database.transactions;
    // runs after every answer, so it reads only the three columns it needs
    final lines = await (database.selectOnly(tx)
          ..addColumns([tx.transactionPk, tx.dateCreated, tx.amount])
          ..where(tx.walletFk.equals(walletPk) & tx.paid.equals(true)))
        .get();
    double sum = 0;
    for (final l in lines) {
      final pk = l.read(tx.transactionPk)!;
      if (taken.contains(pk) || (l.read(tx.dateCreated)!.isBefore(end) && linkDay(links[pk])?.isBefore(end) != false))
        sum += l.read(tx.amount)!;
    }
    appBalance = (sum * 100).round();
  }

  /// Puts the ticked bank details in the app's line. The name and category you gave it stay; the note only grows.
  Future update(RowCheck<Transaction> r) async {
    final news = r.news.difference(skip[r.row] ?? {});
    final pk = r.entry!.item.transactionPk;
    taken.add(pk);
    if (r.state == RowState.maybe) await learn(r.row, r.entry!.title);
    if (news.contains(RowNews.paid)) await markAsPaid(transaction: r.entry!.item); // also creates the next repeat
    final t = await database.getTransactionFromPk(pk);
    final d = r.row.date;
    final note = [if (t.note.trim().isNotEmpty) t.note, noteOf(r.row)].join("\n");
    await database.createOrUpdateTransaction(t.copyWith(
      amount: news.contains(RowNews.amount) ? r.row.cents / 100 : null,
      dateCreated: news.contains(RowNews.date)
          ? DateTime(d.year, d.month, d.day, t.dateCreated.hour, t.dateCreated.minute)
          : news.contains(RowNews.paid)
              ? r.entry!.date // markAsPaid moved it to today
              : null,
      name: news.contains(RowNews.name) ? shownTitle(r.row) : null,
      note: news.contains(RowNews.note) && note.length <= NOTE_LIMIT ? note : null,
    ));
    await finish(r, news.isEmpty ? "ps-statement-kept" : "ps-statement-updated");
  }

  Future finish(RowCheck<Transaction> r, String key) async {
    await link({for (final e in r.lines) e.item.transactionPk: r.row});
    await refreshBalance();
    settle(r.row, r.entry!.item.transactionPk, key);
  }

  void settle(StatementRow row, String pk, String key) {
    matched[row] = pk;
    done[row] = key;
    mounted ? setState(() {}) : save(); // closed meanwhile: the line was changed all the same
  }

  /// The next time this shop comes, the name you use for it is known. Your own lines and titles stay as they are.
  Future learn(StatementRow row, String title) async {
    final name = nameToLearn(row, title);
    if (name == null) return;
    final names = psLearned("psBankNames");
    final before = names[caughtKey(row.title)] ?? "";
    if (before.length + name.length < 200)
      await updateSettings("psBankNames", names..[caughtKey(row.title)] = "$before $name".trim(), updateGlobalState: false);
  }

  /// "It's these": one payment that you keep as several lines. Nothing in them changes.
  Future chooseParts(RowCheck<Transaction> r) async {
    taken.addAll([for (final e in r.lines) e.item.transactionPk]);
    final names = {for (final e in r.lines) e.title.trim()};
    if (names.length == 1) await learn(r.row, names.single);
    await finish(r, "ps-statement-kept");
  }

  /// "It's this one": the row becomes one with news (or is done, when the bank adds nothing).
  Future choose(StatementRow row, AppEntry<Transaction> e) async {
    final news = rowNews(row, e);
    await learn(row, e.title);
    taken.add(e.item.transactionPk);
    matched[row] = e.item.transactionPk;
    final r = RowCheck(row, news.isEmpty ? RowState.ok : RowState.news, e, news);
    setState(() => now[row] = r);
    if (news.isEmpty) await finish(r, "ps-statement-kept");
  }

  Future pickOther(RowCheck<Transaction> r) async {
    final list = rowCandidates(r.row, app.where((e) => !taken.contains(e.item.transactionPk)));
    final AppEntry<Transaction>? e = await openBottomSheet(
      context,
      PopupFramework(
        title: "ps-statement-which".tr(),
        subtitle: shownTitle(r.row) + " · " + caughtMoney(context, r.row.cents) + " · " + day(r.row.date),
        child: Column(children: [
          for (final e in list.take(20))
            SettingsContainer(
              title: e.title.isEmpty ? "ps-statement-no-name".tr() : e.title,
              description: appLine(e),
              icon: e.paid ? Icons.receipt_rounded : Icons.event_rounded,
              onTap: () => Navigator.pop(context, e),
            ),
        ]),
      ),
    );
    if (e != null) await choose(r.row, e);
  }

  /// Runs one action at a time, so a double tap can't add or change a line twice. It redraws nothing itself: each
  /// redraw of the whole page is felt.
  void run(Future Function() action) async {
    if (busy) return;
    busy = true;
    try {
      await action();
    } finally {
      busy = false;
    }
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
  String shownTitle(StatementRow r) => titles[r] ??=
      psLearned("psCatchNames")[caughtKey(r.title)] ?? tidyShop(cleanStatementTitle(r.title, pt: context.locale.languageCode == "pt"));

  Future<bool> add(StatementRow r) async {
    final p = await params(r);
    final saved = await addViaPage(context, p);
    if (saved == null) return false;
    // A name you changed on the Add page is used for this bank text from then on (here and in caught notifications).
    if (saved.name.trim().isNotEmpty && saved.name != p["title"]) {
      await updateSettings("psCatchNames", psLearned("psCatchNames")..[caughtKey(r.title)] = saved.name, updateGlobalState: false);
      titles.clear();
    }
    await added(r, saved);
    return true;
  }

  Future added(StatementRow r, Transaction t) async {
    taken.add(t.transactionPk);
    suggested[r] = t.subCategoryFk ?? t.categoryFk;
    // Saved in another account: not this statement's line to compare next time.
    if (t.walletFk == walletPk) await link({t.transactionPk: r});
    await refreshBalance();
    settle(r, t.transactionPk, "ps-statement-was-added");
  }

  List<StatementRow> get waiting => [
        for (final r in check?.rows ?? <RowCheck<Transaction>>[])
          if (!done.containsKey(r.row) && isMissing(r)) r.row
      ];

  /// Creates the missing lines whose category is known (unless the mode is one by one); with [ask], the others open the
  /// Add page in turn: saving opens the next, going back stops.
  Future addAll({bool ask = true}) async {
    final todo = waiting;
    final open = <StatementRow>[];
    var n = 0;
    for (final r in todo) {
      final p = await params(r);
      if (!mounted) return;
      if (newMode == "one" || p["categoryPk"] == null) {
        open.add(r);
        continue;
      }
      final t = await processAddTransactionFromParams(context, p, quiet: true);
      if (t == null) {
        open.add(r);
        continue;
      }
      await added(r, t);
      n++;
    }
    if (ask) {
      for (final r in open) {
        if (!mounted || !await add(r)) break;
        n++;
      }
    }
    if (n > 0 && mounted)
      openSnackbar(SnackbarMessage(
        title: "ps-statement-added".tr(namedArgs: {"added": n.toString(), "total": todo.length.toString()}),
        icon: Icons.fact_check_rounded,
      ));
  }

  Future openAppOnly(AppEntry<Transaction> e) async {
    final pk = e.item.transactionPk;
    await pushRoute(context, AddTransactionPage(transaction: opened[pk] ?? e.item, routesToPopAfterDelete: RoutesToPopAfterDelete.One));
    final t = await (database.select(database.transactions)..where((t) => t.transactionPk.equals(pk) & t.walletFk.equals(walletPk)))
        .getSingleOrNull();
    await refreshBalance();
    if (mounted) setState(() => opened[pk] = t);
  }

  String day(DateTime d) => intl.DateFormat.MMMd(context.locale.toString()).format(d);

  String appLine(AppEntry<Transaction> e) =>
      caughtMoney(context, e.cents) + ", " + day(e.date) + (e.paid ? "" : ", " + "ps-statement-scheduled".tr());

  /// The bank's text that would go in the note, as you left it.
  String noteOf(StatementRow r) => bankNote[r] ?? r.description;

  Future editNote(StatementRow r) async {
    final text = TextEditingController(text: noteOf(r));
    final bool? save = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text("ps-statement-note-edit".tr()),
        content: TextField(controller: text, autofocus: true, minLines: 1, maxLines: 5),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text("cancel".tr())),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text("save".tr())),
        ],
      ),
    );
    if (save != true || !mounted) return;
    setState(() {
      final off = {...?skip[r]};
      // emptied: nothing to add to the note
      text.text.trim().isEmpty ? off.add(RowNews.note) : off.remove(RowNews.note);
      if (text.text.trim().isNotEmpty) bankNote[r] = text.text.trim();
      skip[r] = off;
    });
  }

  Widget icon(String? categoryPk) => categoryPk != null
      ? CategoryIcon(categoryPk: categoryPk, category: categories[categoryPk], size: 24, sizePadding: 18, borderRadius: 14, margin: EdgeInsetsDirectional.zero, canEditByLongPress: false)
      : Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(color: Theme.of(context).colorScheme.secondaryContainer, borderRadius: BorderRadius.circular(14)),
          child: Icon(Icons.question_mark_rounded, size: 20, color: Theme.of(context).colorScheme.onSecondaryContainer),
        );

  /// A line with nothing to compare: new, checked, or only in the app.
  Widget line(Object key,
      {required String title, required String text, required int cents, String? categoryPk, bool ok = false, IconData? action, VoidCallback? onTap}) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      key: ObjectKey(key),
      padding: const EdgeInsetsDirectional.symmetric(horizontal: 10),
      child: Tappable(
        borderRadius: 16,
        color: Colors.transparent,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 8, vertical: 8),
          child: Row(children: [
            icon(categoryPk),
            SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                TextFont(text: title, fontSize: 16, fontWeight: FontWeight.bold, marquee: true),
                if (text != "") TextFont(text: text, fontSize: 13, textColor: getColor(context, "textLight"), marquee: true),
              ]),
            ),
            SizedBox(width: 10),
            TextFont(
              text: caughtMoney(context, cents),
              fontSize: 16,
              fontWeight: FontWeight.bold,
              textColor: cents > 0 ? getColor(context, "incomeAmount") : getColor(context, "black"),
            ),
            if (ok || action != null) SizedBox(width: 8),
            if (ok)
              Icon(Icons.check_circle_rounded, size: 20, color: scheme.primary)
            else if (action != null)
              Icon(action, size: 24, color: scheme.primary),
          ]),
        ),
      ),
    );
  }

  /// One detail, bank and app side by side. When they differ, the tinted one is what the line will keep: tap to change.
  Widget compare(RowCheck<Transaction> r, String label, String bank, String app, RowNews detail, {VoidCallback? onEdit}) {
    final scheme = Theme.of(context).colorScheme;
    final differs = r.news.contains(detail);
    final off = skip[r.row] ?? {};
    Widget cell(String text, bool isBank) {
      final chosen = differs && off.contains(detail) != isBank;
      return Expanded(
        child: Semantics(
          button: differs,
          selected: chosen,
          child: Tappable(
            borderRadius: 10,
            color: chosen ? scheme.secondaryContainer : Colors.transparent,
            onTap: !differs ? null : () => setState(() => skip[r.row] = isBank ? off.difference({detail}) : {...off, detail}),
            child: Container(
              constraints: BoxConstraints(minHeight: differs ? 44 : 32),
              alignment: AlignmentDirectional.centerStart,
              padding: const EdgeInsetsDirectional.symmetric(horizontal: 10),
              child: TextFont(
                text: text == "" ? "–" : text,
                fontSize: 15,
                fontWeight: chosen ? FontWeight.bold : FontWeight.normal,
                textColor: chosen ? scheme.onSecondaryContainer : getColor(context, differs ? "textLight" : "black"),
                marquee: true,
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(vertical: 2),
      child: Row(children: [
        SizedBox(width: 54, child: TextFont(text: label, fontSize: 13, textColor: getColor(context, "textLight"))),
        cell(bank, true),
        if (onEdit != null)
          IconButton(tooltip: "ps-statement-note-edit".tr(), icon: Icon(Icons.edit_rounded, size: 18), onPressed: onEdit),
        SizedBox(width: 6),
        cell(app, false),
      ]),
    );
  }

  /// A line of the statement next to the app's: what the bank says, what you have, and which one stays.
  Widget card(RowCheck<Transaction> r) {
    final row = r.row;
    final e = r.entry!;
    final guess = r.state == RowState.maybe;
    final off = skip[row] ?? {};
    final bankTitle = shownTitle(row);
    Widget head(String text) => Expanded(
          child: Padding(
            padding: const EdgeInsetsDirectional.only(start: 10),
            child: TextFont(text: text, fontSize: 13, textColor: getColor(context, "textLight")),
          ),
        );
    return Padding(
      key: ObjectKey(row),
      padding: const EdgeInsetsDirectional.symmetric(horizontal: 18, vertical: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          icon(e.item.subCategoryFk ?? e.item.categoryFk),
          SizedBox(width: 12),
          Expanded(child: TextFont(text: guess || e.title.isEmpty ? bankTitle : e.title, fontSize: 17, fontWeight: FontWeight.bold, marquee: true)),
        ]),
        SizedBox(height: 6),
        Row(children: [SizedBox(width: 54), head("ps-statement-bank".tr()), SizedBox(width: 6), head("ps-statement-app".tr())]),
        compare(r, "ps-statement-amount".tr(), caughtMoney(context, row.cents), caughtMoney(context, e.cents), RowNews.amount),
        compare(r, "ps-statement-date".tr(), day(row.date), day(e.date), RowNews.date),
        if (!e.paid) compare(r, "ps-statement-status".tr(), "ps-statement-paid".tr(), "ps-statement-scheduled".tr(), RowNews.paid),
        if (guess || r.news.contains(RowNews.name)) compare(r, "ps-statement-name".tr(), bankTitle, e.title, RowNews.name),
        if (r.news.contains(RowNews.note))
          compare(r, "ps-statement-note".tr(), noteOf(row), e.note.replaceAll("\n", " "), RowNews.note, onEdit: () => editNote(row)),
        SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 4, children: [
          FilledButton(
            onPressed: !guess && off.containsAll(r.news) ? null : () => run(() => update(r)),
            child: Text((guess ? "ps-statement-this" : "ps-statement-update").tr()),
          ),
          if (guess) ...[
            TextButton(onPressed: () => run(() => pickOther(r)), child: Text("ps-statement-other".tr())),
            TextButton(onPressed: () => run(() => add(row)), child: Text("ps-statement-create".tr())),
          ] else
            TextButton(
              onPressed: () => run(() {
                skip[row] = {...r.news};
                return update(r);
              }),
              child: Text("ps-statement-keep".tr()),
            ),
        ]),
        Divider(height: 20, color: getColor(context, "dividerColor")),
      ]),
    );
  }

  /// One payment that may be several lines of the app.
  Widget partsCard(RowCheck<Transaction> r) => Column(
        key: ObjectKey(r.row),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          line(r.row, title: shownTitle(r.row), text: day(r.row.date), cents: r.row.cents, categoryPk: suggested[r.row]),
          Padding(
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 18, vertical: 4),
            child: TextFont(
                text: "ps-statement-parts-q".tr(namedArgs: {"n": r.parts.length.toString()}), fontSize: 15, maxLines: 3),
          ),
          for (final e in r.parts)
            line(e.item.transactionPk,
                title: e.title.isEmpty ? "ps-statement-no-name".tr() : e.title,
                text: day(e.date),
                cents: e.cents,
                categoryPk: e.item.subCategoryFk ?? e.item.categoryFk),
          Padding(
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 18, vertical: 4),
            child: Wrap(spacing: 8, runSpacing: 4, children: [
              FilledButton(onPressed: () => run(() => chooseParts(r)), child: Text("ps-statement-these".tr())),
              TextButton(onPressed: () => run(() => pickOther(r)), child: Text("ps-statement-other".tr())),
              TextButton(onPressed: () => run(() => add(r.row)), child: Text("ps-statement-create".tr())),
            ]),
          ),
          Divider(height: 20, indent: 18, endIndent: 18, color: getColor(context, "dividerColor")),
        ],
      );

  Widget rowWidget(RowCheck<Transaction> original) {
    final r = current(original);
    final row = r.row;
    final asked = now.containsKey(row) && !done.containsKey(row); // a right one you tapped to see the bank's details
    final finished = (original.state == RowState.ok && !asked) || done.containsKey(row);
    if (!finished && !isMissing(original)) return r.parts.isNotEmpty ? partsCard(r) : card(r);
    final more = widget.live && finished && !done.containsKey(row) && r.news.isNotEmpty;
    // else it's a new line, or several: those keep the bank's name
    final t = finished && done[row] != "ps-statement-was-added" && r.parts.isEmpty ? r.entry?.item : null;
    return line(row,
        title: t == null || t.name.isEmpty ? shownTitle(row) : t.name,
        text: !finished
            ? row.description
            : r.parts.isNotEmpty
                ? "ps-statement-parts".tr(namedArgs: {"n": r.parts.length.toString()})
                : more ? "ps-statement-kept".tr() + ". " + row.description : (done[row] ?? "ps-statement-kept").tr(),
        cents: row.cents,
        categoryPk: t == null ? suggested[row] ?? r.entry?.item.categoryFk : t.subCategoryFk ?? t.categoryFk,
        ok: finished,
        action: Icons.add_circle_outline_rounded,
        onTap: more
            ? () => setState(() => now[row] = RowCheck(row, RowState.news, r.entry, r.news))
            : finished ? null : () => run(() => add(row)));
  }

  Widget appOnlyWidget(AppEntry<Transaction> e) {
    final pk = e.item.transactionPk;
    final gone = opened.containsKey(pk) && opened[pk] == null;
    final shown = opened[pk] == null ? e : entryOf(opened[pk]!, const {});
    // Paid in the month's last days: the bank often books it in the next month.
    final late = period.$2.difference(shown.date).inDays < 3 && period.$2.difference(period.$1).inDays > 20;
    return line(pk,
        title: shown.title.isEmpty ? "ps-statement-no-name".tr() : shown.title,
        text: gone ? "ps-statement-removed".tr() : late ? "ps-statement-next".tr() : "",
        cents: shown.cents,
        categoryPk: shown.item.subCategoryFk ?? shown.item.categoryFk,
        ok: gone,
        action: Icons.chevron_right_rounded,
        onTap: gone ? null : () => run(() => openAppOnly(e)));
  }

  /// The account at the end of the statement: the bank's balance and the app's, which follows every change made here.
  Widget header(bool allDone) {
    final bank = statementClosing(widget.rows);
    final app = appBalance;
    final diff = bank == null || app == null ? null : bank - app;
    final scheme = Theme.of(context).colorScheme;
    Widget side(String who, String amount) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextFont(
              text: "ps-statement-at".tr(namedArgs: {"who": who.tr(), "day": day(period.$2)}),
              fontSize: 13,
              textColor: scheme.onSecondaryContainer,
              marquee: true,
            ),
            TextFont(text: amount, fontSize: 24, fontWeight: FontWeight.bold, textColor: scheme.onSecondaryContainer, marquee: true),
          ]),
        );
    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(horizontal: 18, vertical: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(color: scheme.secondaryContainer, borderRadius: BorderRadius.circular(18)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              side("ps-statement-bank", bank == null ? "–" : caughtMoney(context, bank)),
              SizedBox(width: 12),
              side("ps-statement-app", app == null ? "–" : caughtMoney(context, app)),
            ]),
            if (check != null) ...[
              SizedBox(height: 8),
              TextFont(
                text: bank == null
                    ? widget.live ? "ps-bank-no-balance".tr() : "ps-statement-bank".tr() + ": " + "ps-statement-no-balance".tr()
                    : diff == 0
                        ? "ps-statement-balance-ok".tr()
                        : "ps-statement-diff".tr(namedArgs: {"amount": caughtMoney(context, (diff ?? 0).abs())}),
                fontSize: 15,
                fontWeight: FontWeight.bold,
                textColor: scheme.onSecondaryContainer,
              ),
            ],
          ]),
        ),
        for (final note in [
          if (allDone && diff != null && diff != 0) "ps-statement-balance-off",
          if (!widget.addsUp) "ps-statement-not-checked",
        ])
          Padding(padding: const EdgeInsetsDirectional.only(top: 8), child: TextFont(text: note.tr(), fontSize: 13, maxLines: 4)),
      ]),
    );
  }

  Widget tabs(Map<String, int> counts) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(horizontal: 10),
      child: Row(children: [
        for (final e in counts.entries)
          Expanded(
            child: Semantics(
              button: true,
              selected: tab == e.key,
              child: Tappable(
                color: Colors.transparent,
                borderRadius: 10,
                onTap: () => setState(() => tab = e.key),
                child: Container(
                  height: 48,
                  padding: const EdgeInsetsDirectional.symmetric(horizontal: 4),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(width: 3, color: tab == e.key ? scheme.primary : Colors.transparent)),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: TextFont(
                      text: "ps-statement-tab-${e.key}".tr(namedArgs: {"n": e.value.toString()}),
                      fontSize: 15,
                      fontWeight: tab == e.key ? FontWeight.bold : FontWeight.normal,
                      textColor: tab == e.key ? scheme.primary : getColor(context, "textLight"),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = check?.rows ?? <RowCheck<Transaction>>[];
    bool settled(RowCheck<Transaction> r) => r.state == RowState.ok || done.containsKey(r.row);
    bool review(RowCheck<Transaction> r) => r.state == RowState.news || r.state == RowState.maybe;
    final appOnly = [for (final e in check?.appOnly ?? <AppEntry<Transaction>>[]) if (!taken.contains(e.item.transactionPk)) e];
    final newsLeft = rows.where((r) => !settled(r) && r.state == RowState.news).toList();
    final counts = {
      "review": rows.where((r) => review(r) && !settled(r)).length,
      "new": rows.where((r) => r.state == RowState.missing && !settled(r)).length,
      "ok": rows.where(settled).length,
      "app": appOnly.length,
    };
    // Review and New keep the ones done on this visit, with their ✓, so the list doesn't move under your finger.
    final List<(DateTime, String, int, Widget Function(), Object)> shown = [
      for (final r in rows)
        if (tab == "review" ? review(r) : tab == "new" ? r.state == RowState.missing : tab == "ok" && settled(r))
          (r.row.date, r.row.title.toLowerCase(), r.row.cents, () => rowWidget(r), r.row),
      if (tab == "app")
        for (final e in appOnly) (DateTime(e.date.year, e.date.month, e.date.day), e.title.toLowerCase(), e.cents, () => appOnlyWidget(e), e),
    ]..sort((a, b) => sortBy == "title" ? a.$2.compareTo(b.$2) : sortBy == "amount" ? a.$3.compareTo(b.$3) : b.$1.compareTo(a.$1));
    return PageFramework(
      title: (widget.live ? "ps-bank-check-title" : "ps-statement-title").tr(),
      dragDownToDismiss: true,
      actions: [
        PopupMenuButton<String>(
          tooltip: "ps-statement-new-mode".tr(),
          icon: Icon(Icons.playlist_add_rounded),
          initialValue: newMode,
          onSelected: (v) async {
            await updateSettings("psStatementNew", v, updateGlobalState: false);
            if (mounted) setState(() {});
          },
          itemBuilder: (_) => [
            PopupMenuItem(enabled: false, child: Text("ps-statement-new-mode".tr())),
            for (final m in _newModes) PopupMenuItem(value: m, child: Text("ps-statement-new-$m".tr())),
          ],
        ),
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
      staticOverlay: tab != "new" || waiting.length < 2
          ? null
          : Align(
              alignment: AlignmentDirectional.bottomCenter,
              child: SaveBottomButton(
                label: (newMode == "one" ? "ps-statement-add-all" : "ps-statement-create-all").tr(namedArgs: {"n": waiting.length.toString()}),
                onTap: () => run(addAll),
              ),
            ),
      listWidgets: [
        header(counts["review"] == 0 && counts["new"] == 0),
        tabs(counts),
        if (tab == "review" && newsLeft.length > 1)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Padding(
              padding: const EdgeInsetsDirectional.symmetric(horizontal: 10),
              child: TextButton(
                onPressed: () => run(() async {
                          for (final r in newsLeft) {
                            if (!mounted) return;
                            await update(r);
                          }
                        }),
                child: Text("ps-statement-update-all".tr(namedArgs: {"n": newsLeft.length.toString()})),
              ),
            ),
          ),
        if (tab == "app" && shown.isNotEmpty)
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 18, end: 18, top: 12),
            child: TextFont(text: "ps-statement-app-only-desc".tr(), fontSize: 13, maxLines: 4),
          ),
        if (check != null && shown.isEmpty)
          Padding(
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 18, vertical: 40),
            child: TextFont(text: "ps-statement-nothing".tr(), fontSize: 16, textAlign: TextAlign.center, maxLines: 3),
          ),
        for (var i = 0; i < shown.length; i++) ...[
          // the cards under Review show their date themselves
          if (tab != "review" && sortBy == "date" && (i == 0 || shown[i - 1].$1 != shown[i].$1))
            Padding(padding: const EdgeInsetsDirectional.only(top: 10), child: DateDivider(date: shown[i].$1)),
          Builder(key: ObjectKey(shown[i].$5), builder: (_) => shown[i].$4()), // only the ones on screen are built
        ],
        SizedBox(height: 100), // room for the button at the bottom
      ],
    );
  }
}
