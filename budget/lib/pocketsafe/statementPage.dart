import 'dart:convert';
import 'dart:io';
import 'package:budget/pocketsafe/statementCsv.dart';
import 'package:budget/pocketsafe/catching.dart' show addViaPage, psLearned;
import 'package:budget/pocketsafe/autoFeatures.dart' show psRuleFor;
import 'package:budget/pocketsafe/caughtInfo.dart' show tidyShop, caughtKey;
import 'package:budget/database/tables.dart';
import 'package:budget/pages/addTransactionPage.dart' show AddTransactionPage;
import 'package:budget/pocketsafe/catchingPage.dart';
import 'package:drift/drift.dart' show StringExpressionOperators;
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
import 'package:budget/widgets/openPopup.dart' show RoutesToPopAfterDelete;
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
  final Set<StatementRow> createNew = {}; // "Is it this one?" answered with Create new
  final Map<String, Transaction?> opened = {}; // app-only lines edited from here (null = deleted)
  final Set<String> taken = {}; // app lines matched to a row
  int? appBalance;
  String filter = "todo"; // todo | app | ok | all
  Object? openLine; // the line whose actions are open: a StatementRow, or an app-only line's pk
  final Map<StatementRow, String> suggested = {}; // category each missing line would get
  bool busy = false;

  RowCheck<Transaction> current(RowCheck<Transaction> r) => now[r.row] ?? r;
  /// To be created: not in the app, answered with Create new, or its only guess was used for another row.
  bool isMissing(RowCheck<Transaction> original) =>
      original.state == RowState.missing ||
      createNew.contains(original.row) ||
      (original.state == RowState.maybe && now[original.row] == null && taken.contains(original.entry!.item.transactionPk));
  String get newMode => appStateSettings["psStatementNew"] ?? "button";

  @override
  void initState() {
    super.initState();
    load();
  }

  /// Every line of the account, scheduled ones too (Cashew's getAllTransactionsFromWallet leaves those out).
  Future<List<Transaction>> allLines() => (database.select(database.transactions)..where((t) => t.walletFk.equals(walletPk))).get();

  AppEntry<Transaction> entryOf(Transaction t, Map links) => AppEntry(t, t.dateCreated, (t.amount * 100).round(), t.name,
      note: t.note, paid: t.paid, link: links[t.transactionPk]);

  Future load() async {
    final links = psLearned("psStatementLinks");
    const scheduled = {TransactionSpecialType.upcoming, TransactionSpecialType.subscription, TransactionSpecialType.repetitive};
    app = [
      for (final t in await allLines())
        // unpaid loans are settled ones, not scheduled payments
        if (t.paid || (scheduled.contains(t.type) && !t.skipPaid)) entryOf(t, links)
    ];
    for (final r in widget.rows) r.knownAs = psLearned("psCatchNames")[caughtKey(r.title)] ?? "";
    final c = checkStatement(widget.rows, app);
    taken.addAll([for (final r in c.rows) if (r.entry != null && r.state != RowState.maybe) r.entry!.item.transactionPk]);
    await link({for (final r in c.rows) if (r.state == RowState.ok) r.entry!.item.transactionPk: r.row});
    await refreshBalance();
    for (final r in c.rows) {
      if (r.state != RowState.missing && r.state != RowState.maybe) continue;
      if (!mounted) return; // closed while loading
      final p = await params(r.row);
      final String? category = p["subcategoryPk"] ?? p["categoryPk"];
      if (category != null) suggested[r.row] = category;
    }
    if (!mounted) return;
    setState(() {
      check = c;
      if (c.rows.every((r) => r.state == RowState.ok)) filter = "all";
      openLine = (c.rows.where((r) => r.state != RowState.ok).toList()..sort((a, b) => b.row.date.compareTo(a.row.date))).firstOrNull?.row;
    });
    if (newMode == "open") run(() => addAll(ask: false));
  }

  /// Remembers which app lines were checked against which statement rows (the newest 800).
  Future link(Map<String, StatementRow> checked) async {
    if (checked.isEmpty) return;
    final links = psLearned("psStatementLinks");
    for (final e in checked.entries) {
      links.remove(e.key); // back in at the end: the oldest go first
      links[e.key] = e.value.link;
    }
    for (final k in links.keys.take(links.length > 800 ? links.length - 800 : 0).toList()) links.remove(k);
    await updateSettings("psStatementLinks", links, updateGlobalState: false);
  }

  /// The account's balance in the app at the end of the statement's last day.
  Future refreshBalance() async {
    if (statementClosing(widget.rows) == null) return;
    final last = widget.rows.map((r) => r.date).reduce((a, b) => a.isAfter(b) ? a : b);
    final end = DateTime(last.year, last.month, last.day + 1);
    final all = await allLines();
    final sum = all.where((t) => t.paid && t.dateCreated.isBefore(end)).fold(0.0, (s, t) => s + t.amount);
    if (mounted) setState(() => appBalance = (sum * 100).round());
  }

  /// Puts the ticked bank details in the app's line. The name and category you gave it stay; the note only grows.
  Future update(RowCheck<Transaction> r) async {
    final news = r.news.difference(skip[r.row] ?? {});
    final pk = r.entry!.item.transactionPk;
    if (news.contains(RowNews.paid)) await markAsPaid(transaction: r.entry!.item); // also creates the next repeat
    final t = await database.getTransactionFromPk(pk);
    final d = r.row.date;
    final note = [if (t.note.trim().isNotEmpty) t.note, r.row.description].join("\n");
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
    await link({r.entry!.item.transactionPk: r.row});
    await refreshBalance();
    if (mounted) setState(() => done[r.row] = key);
  }

  /// "It's this one": the row becomes one with news (or is done, when the bank adds nothing).
  Future choose(StatementRow row, AppEntry<Transaction> e) async {
    final news = rowNews(row, e);
    taken.add(e.item.transactionPk);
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

  /// Runs one action at a time, so a double tap can't add or change a line twice.
  void run(Future Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => busy = false);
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
  String shownTitle(StatementRow r) =>
      psLearned("psCatchNames")[caughtKey(r.title)] ?? tidyShop(cleanStatementTitle(r.title, pt: context.locale.languageCode == "pt"));

  Future<bool> add(StatementRow r) async {
    final p = await params(r);
    final saved = await addViaPage(context, p);
    if (saved == null) return false;
    // A name you changed on the Add page is used for this bank text from then on (here and in caught notifications).
    if (saved.name.trim().isNotEmpty && saved.name != p["title"])
      await updateSettings("psCatchNames", psLearned("psCatchNames")..[caughtKey(r.title)] = saved.name, updateGlobalState: false);
    await added(r, saved);
    return true;
  }

  Future added(StatementRow r, Transaction t) async {
    suggested[r] = t.subCategoryFk ?? t.categoryFk;
    // Saved in another account: not this statement's line to compare next time.
    if (t.walletFk == walletPk) await link({t.transactionPk: r});
    await refreshBalance();
    if (mounted) setState(() => done[r] = "ps-statement-was-added");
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
    final t = (await allLines()).where((t) => t.transactionPk == pk).firstOrNull;
    await refreshBalance();
    if (mounted) setState(() => opened[pk] = t);
  }

  String day(DateTime d) => intl.DateFormat.MMMd(context.locale.toString()).format(d);

  String appLine(AppEntry<Transaction> e) =>
      caughtMoney(context, e.cents) + ", " + day(e.date) + (e.paid ? "" : ", " + "ps-statement-scheduled".tr());

  String newsText(RowCheck<Transaction> r, RowNews n) => switch (n) {
        RowNews.amount => "ps-statement-news-amount".tr(namedArgs: {"from": caughtMoney(context, r.entry!.cents), "to": caughtMoney(context, r.row.cents)}),
        RowNews.date => "ps-statement-news-date".tr(namedArgs: {"from": day(r.entry!.date), "to": day(r.row.date)}),
        RowNews.paid => "ps-statement-news-paid".tr(),
        RowNews.name => "ps-statement-news-name".tr(namedArgs: {"name": shownTitle(r.row)}),
        RowNews.note => "ps-statement-news-note".tr(namedArgs: {"text": r.row.description}),
      };

  /// One line of the list, as on a bank statement: category, name with what's left to do under it, amount.
  /// A tap opens [open] (what can be done) under the line; without it there's nothing to do.
  Widget line(Object key, {required String title, required String status, required int cents, String? categoryPk, bool ok = false, List<Widget>? open}) {
    final scheme = Theme.of(context).colorScheme;
    final expanded = open != null && openLine == key;
    return Padding(
      key: ObjectKey(key),
      padding: const EdgeInsetsDirectional.symmetric(horizontal: 10, vertical: 2),
      child: Tappable(
        borderRadius: 16,
        color: expanded ? scheme.secondaryContainer.withOpacity(0.45) : Colors.transparent,
        onTap: open == null ? null : () => setState(() => openLine = expanded ? null : key),
        child: Padding(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 8, vertical: 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              if (categoryPk != null)
                CategoryIcon(categoryPk: categoryPk, size: 24, sizePadding: 18, borderRadius: 14, margin: EdgeInsetsDirectional.zero, canEditByLongPress: false)
              else
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(color: scheme.secondaryContainer, borderRadius: BorderRadius.circular(14)),
                  child: Icon(Icons.question_mark_rounded, size: 20, color: scheme.onSecondaryContainer),
                ),
              SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  TextFont(text: title, fontSize: 16, fontWeight: FontWeight.bold, maxLines: 1, overflow: TextOverflow.ellipsis),
                  SizedBox(height: 1),
                  Row(children: [
                    if (ok) Padding(
                      padding: const EdgeInsetsDirectional.only(end: 4),
                      child: Icon(Icons.check_circle_rounded, size: 15, color: scheme.primary),
                    ),
                    Expanded(child: TextFont(text: status, fontSize: 13, maxLines: 2, textColor: ok ? getColor(context, "textLight") : scheme.primary)),
                  ]),
                ]),
              ),
              SizedBox(width: 10),
              TextFont(
                text: caughtMoney(context, cents),
                fontSize: 16,
                fontWeight: FontWeight.bold,
                textColor: cents > 0 ? getColor(context, "incomeAmount") : getColor(context, "black"),
              ),
              if (open != null)
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 4),
                  child: Icon(expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 20, color: getColor(context, "textLight")),
                ),
            ]),
            AnimatedSize(
              duration: MediaQuery.of(context).disableAnimations ? Duration.zero : Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: !expanded
                  ? SizedBox(width: double.infinity)
                  : Padding(
                      padding: const EdgeInsetsDirectional.only(top: 10),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: open),
                    ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget detail(String text) => Padding(
        padding: const EdgeInsetsDirectional.only(bottom: 8),
        child: TextFont(text: text, fontSize: 14, maxLines: 6),
      );

  Widget buttons(List<Widget> list) => Wrap(spacing: 8, runSpacing: 4, children: list);

  Widget rowWidget(RowCheck<Transaction> original) {
    final r = current(original);
    final row = r.row;
    final t = r.entry?.item;
    final appCategory = t == null ? null : t.subCategoryFk ?? t.categoryFk;
    final appTitle = (r.entry?.title ?? "").isEmpty ? shownTitle(row) : r.entry!.title;
    if (original.state == RowState.ok || done[row] != null) {
      final created = isMissing(original);
      return line(row,
          title: created ? shownTitle(row) : appTitle,
          status: (done[row] ?? "ps-statement-kept").tr(),
          cents: row.cents,
          categoryPk: created ? suggested[row] : appCategory,
          ok: true);
    }
    if (isMissing(original))
      return line(row, title: shownTitle(row), status: "ps-statement-missing".tr(), cents: row.cents, categoryPk: suggested[row], open: [
        detail(row.description),
        buttons([
          FilledButton(onPressed: () => run(() => add(row)), child: Text("add".tr())),
          if (original.state == RowState.maybe)
            TextButton(onPressed: () => run(() => pickOther(r)), child: Text("ps-statement-other".tr())),
        ]),
      ]);
    if (r.state == RowState.maybe)
      return line(row,
          title: shownTitle(row),
          status: "ps-statement-guess".tr(namedArgs: {"name": appTitle, "amount": caughtMoney(context, r.entry!.cents)}),
          cents: row.cents,
          categoryPk: appCategory,
          open: [
            detail("ps-statement-bank".tr() + ": " + shownTitle(row) + ", " + caughtMoney(context, row.cents) + ", " + day(row.date) + "\n" +
                "ps-statement-app".tr() + ": " + appTitle + ", " + appLine(r.entry!)),
            buttons([
              FilledButton(onPressed: () => run(() => choose(row, r.entry!)), child: Text("ps-statement-this".tr())),
              TextButton(onPressed: () => run(() => pickOther(r)), child: Text("ps-statement-other".tr())),
              TextButton(onPressed: () => setState(() => createNew.add(row)), child: Text("ps-statement-create".tr())),
            ]),
          ]);
    final off = skip[row] ?? {};
    return line(row,
        title: appTitle,
        status: (r.news.contains(RowNews.paid) ? "ps-statement-status-paid" : "ps-statement-news").tr(),
        cents: row.cents,
        categoryPk: appCategory,
        open: [
          Wrap(spacing: 8, children: [
            for (final n in r.news)
              FilterChip(
                label: Text(newsText(r, n), maxLines: 2, overflow: TextOverflow.ellipsis),
                selected: !off.contains(n),
                onSelected: (on) => setState(() => skip[row] = on ? off.difference({n}) : {...off, n}),
              ),
          ]),
          SizedBox(height: 4),
          buttons([
            FilledButton(onPressed: off.length == r.news.length ? null : () => run(() => update(r)), child: Text("ps-statement-update".tr())),
            TextButton(
              onPressed: () => run(() {
                skip[row] = {...r.news};
                return update(r);
              }),
              child: Text("ps-statement-keep".tr()),
            ),
          ]),
        ]);
  }

  Widget appOnlyWidget(AppEntry<Transaction> e) {
    final pk = e.item.transactionPk;
    final gone = opened.containsKey(pk) && opened[pk] == null;
    final shown = opened[pk] == null ? e : entryOf(opened[pk]!, const {});
    return line(pk,
        title: shown.title.isEmpty ? "ps-statement-no-name".tr() : shown.title,
        status: (gone ? "ps-statement-removed" : "ps-statement-app-only").tr(),
        cents: shown.cents,
        categoryPk: shown.item.subCategoryFk ?? shown.item.categoryFk,
        ok: gone,
        open: gone
            ? null
            : [
                detail("ps-statement-app-only-desc".tr()),
                buttons([FilledButton.tonal(onPressed: () => run(() => openAppOnly(e)), child: Text("ps-statement-open".tr()))]),
              ]);
  }

  /// The difference to the bank, big; or how many are checked, when the file has no balance.
  Widget header(int checked) {
    final bank = statementClosing(widget.rows);
    final known = bank != null && appBalance != null;
    final diff = known ? bank - appBalance! : 0;
    final summary = "ps-statement-summary".tr(namedArgs: {"rows": widget.rows.length.toString(), "ok": checked.toString()});
    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(horizontal: 18, vertical: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (known) ...[
          TextFont(text: "ps-statement-balance-diff".tr(), fontSize: 14, textColor: getColor(context, "textLight")),
          Row(children: [
            Expanded(child: TextFont(text: caughtMoney(context, diff.abs()), fontSize: 34, fontWeight: FontWeight.bold, maxLines: 1, autoSizeText: true)),
            SizedBox(width: 12),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              TextFont(text: "ps-statement-bank".tr() + " " + caughtMoney(context, bank), fontSize: 14),
              TextFont(text: "ps-statement-app".tr() + " " + caughtMoney(context, appBalance!), fontSize: 14),
            ]),
          ]),
          SizedBox(height: 4),
          TextFont(text: (diff == 0 ? "ps-statement-balance-ok" : "ps-statement-balance-off").tr(), fontSize: 13, maxLines: 4),
          SizedBox(height: 4),
        ],
        if (!known || !widget.addsUp) TextFont(text: summary + (widget.addsUp ? "" : "\n" + "ps-statement-not-checked".tr()), fontSize: known ? 13 : 16, maxLines: 5),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = check?.rows ?? <RowCheck<Transaction>>[];
    bool settled(RowCheck<Transaction> r) => r.state == RowState.ok || done.containsKey(r.row);
    final appOnly = [for (final e in check?.appOnly ?? <AppEntry<Transaction>>[]) if (!taken.contains(e.item.transactionPk)) e];
    final checked = rows.where(settled).length;
    final newsLeft = rows.where((r) => !settled(r) && r.state == RowState.news).toList();
    final counts = {"todo": rows.length - checked, "app": appOnly.length, "ok": checked, "all": rows.length + appOnly.length};
    // "To do" keeps the ones done on this visit, with their ✓, so the list doesn't move under your finger.
    final List<(DateTime, String, int, Widget Function())> shown = [
      for (final r in rows)
        if (filter == "all" || (filter == "todo" && r.state != RowState.ok) || (filter == "ok" && settled(r)))
          (r.row.date, r.row.title.toLowerCase(), r.row.cents, () => rowWidget(r)),
      if (filter == "all" || filter == "app")
        for (final e in appOnly) (DateTime(e.date.year, e.date.month, e.date.day), e.title.toLowerCase(), e.cents, () => appOnlyWidget(e)),
    ]..sort((a, b) => sortBy == "title" ? a.$2.compareTo(b.$2) : sortBy == "amount" ? a.$3.compareTo(b.$3) : b.$1.compareTo(a.$1));
    return PageFramework(
      title: "ps-statement-title".tr(),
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
      staticOverlay: waiting.length < 2
          ? null
          : Align(
              alignment: AlignmentDirectional.bottomCenter,
              child: SaveBottomButton(
                label: (newMode == "one" ? "ps-statement-add-all" : "ps-statement-create-all").tr(namedArgs: {"n": waiting.length.toString()}),
                disabled: busy,
                onTap: () => run(addAll),
              ),
            ),
      listWidgets: [
        header(checked),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 18, vertical: 4),
          child: Row(spacing: 8, children: [
            for (final f in ["todo", "app", "ok", "all"])
              if (f != "app" || appOnly.isNotEmpty)
                ChoiceChip(
                  showCheckmark: false,
                  label: Text("ps-statement-filter-$f".tr(namedArgs: {"n": counts[f].toString()})),
                  selected: filter == f,
                  onSelected: (_) => setState(() => filter = f),
                ),
          ]),
        ),
        if (filter == "todo" && newsLeft.length > 1)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Padding(
              padding: const EdgeInsetsDirectional.symmetric(horizontal: 10),
              child: TextButton(
                onPressed: busy
                    ? null
                    : () => run(() async {
                          for (final r in newsLeft) {
                            if (!mounted) return;
                            await update(r);
                          }
                        }),
                child: Text("ps-statement-update-all".tr(namedArgs: {"n": newsLeft.length.toString()})),
              ),
            ),
          ),
        if (check != null && shown.isEmpty)
          Padding(
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 18, vertical: 40),
            child: TextFont(text: "ps-statement-nothing".tr(), fontSize: 16, textAlign: TextAlign.center, maxLines: 3),
          ),
        for (var i = 0; i < shown.length; i++) ...[
          if (sortBy == "date" && (i == 0 || shown[i - 1].$1 != shown[i].$1))
            Padding(padding: const EdgeInsetsDirectional.only(top: 10), child: DateDivider(date: shown[i].$1)),
          shown[i].$4(),
        ],
        SizedBox(height: 100), // room for the button at the bottom
      ],
    );
  }
}
