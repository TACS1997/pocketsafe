import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/pages/addTransactionPage.dart';
import 'package:budget/pages/addWalletPage.dart';
import 'package:budget/pocketsafe/catchingPage.dart';
import 'package:budget/pocketsafe/splitModel.dart';
import 'package:budget/pocketsafe/splitStore.dart';
import 'package:budget/colors.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/framework/popupFramework.dart';
import 'package:budget/widgets/globalSnackbar.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/openSnackbar.dart';
import 'package:budget/widgets/selectAmount.dart';
import 'package:budget/widgets/selectChips.dart';
import 'package:budget/widgets/settingsContainers.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:budget/widgets/util/appLinks.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' as intl;
import 'package:provider/provider.dart';

String _who(SplitData d, String id) => id == me ? "ps-split-me".tr() : d.name(id);

/// "Ana owes you €8" / "You owe Ana €8" / "All settled".
String balanceText(BuildContext context, String name, int b) => b == 0
    ? "ps-split-settled".tr()
    : b > 0
        ? "ps-split-owes-you".tr(namedArgs: {"name": name, "amount": caughtMoney(context, b)})
        : "ps-split-you-owe".tr(namedArgs: {"name": name, "amount": caughtMoney(context, -b)});

Future<String?> askText(BuildContext context, String title, {String initial = ""}) {
  final c = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(title),
      content: TextField(controller: c, autofocus: true, textCapitalization: TextCapitalization.sentences),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: Text("cancel".tr())),
        FilledButton.tonal(onPressed: () => Navigator.pop(d, c.text.trim()), child: Text("ok".tr())),
      ],
    ),
  );
}

Future<double?> askAmount(BuildContext context, String title, {double initial = 0}) async {
  double amount = initial;
  bool done = false;
  await openBottomSheet(
    context,
    PopupFramework(
      title: title,
      child: SelectAmount(
        amountPassed: initial == 0 ? "0" : initial.toString(),
        allowZero: true,
        onlyShowCurrencyIcon: true,
        setSelectedAmount: (a, _) => amount = a.abs(),
        next: () {
          done = true;
          popRoute(context);
        },
        nextLabel: "set-amount".tr(),
      ),
    ),
  );
  return done ? amount : null;
}

/// PocketSafe: people, groups, balances (Splitwise-like).
class SplitHomePage extends StatefulWidget {
  const SplitHomePage({super.key});
  @override
  State<SplitHomePage> createState() => _SplitHomePageState();
}

class _SplitHomePageState extends State<SplitHomePage> {
  SplitData d = SplitData.load();
  void refresh() => setState(() => d = SplitData.load());

  Future addPerson() async {
    final name = await askText(context, "ps-split-new-person".tr());
    if (name == null || name.isEmpty) return;
    d.people.add(SplitPerson(SplitData.newId(), name));
    await d.save();
    refresh();
  }

  Future addGroup() async {
    final name = await askText(context, "ps-split-new-group".tr());
    if (name == null || name.isEmpty) return;
    d.groups.add(SplitGroup(SplitData.newId(), name, d.people.map((p) => p.id).toList()));
    await d.save();
    refresh();
  }

  @override
  Widget build(BuildContext context) {
    final int total = d.people.fold(0, (a, p) => a + balanceWith(p.id, d.entries, d.settlements));
    return PageFramework(
      title: "ps-split-title".tr(),
      dragDownToDismiss: true,
      actions: [IconButton(tooltip: "ps-split-new-person".tr(), icon: Icon(Icons.person_add_rounded), onPressed: addPerson)],
      listWidgets: [
        Padding(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 18, vertical: 6),
          child: TextFont(
            text: d.people.isEmpty ? "ps-split-intro".tr() : balanceText(context, "ps-split-everyone".tr(), total),
            fontSize: 16,
            maxLines: 4,
          ),
        ),
        Padding(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 18, vertical: 6),
          child: FilledButton.icon(
            onPressed: d.people.isEmpty
                ? addPerson
                : () async {
                    await pushRoute(context, SplitEntryPage());
                    refresh();
                  },
            icon: Icon(d.people.isEmpty ? Icons.person_add_rounded : Icons.call_split_rounded),
            label: Text(d.people.isEmpty ? "ps-split-new-person".tr() : "ps-split-new-entry".tr()),
          ),
        ),
        if (d.people.isNotEmpty) SettingsHeader(title: "ps-split-people".tr()),
        for (final p in d.people)
          SettingsContainer(
            title: p.name,
            description: balanceText(context, p.name, balanceWith(p.id, d.entries, d.settlements)),
            icon: Icons.person_rounded,
            onTap: () async {
              await pushRoute(context, SplitPersonPage(personId: p.id));
              refresh();
            },
          ),
        SettingsHeader(title: "ps-split-groups".tr()),
        for (final g in d.groups)
          SettingsContainer(
            title: g.name,
            description: g.members.map((m) => _who(d, m)).join(", "),
            icon: Icons.groups_rounded,
            onTap: () async {
              await pushRoute(context, SplitGroupPage(groupId: g.id));
              refresh();
            },
          ),
        SettingsContainer(title: "ps-split-new-group".tr(), icon: Icons.group_add_rounded, onTap: addGroup),
        SizedBox(height: 40),
      ],
    );
  }
}

/// History with one person and "settle up".
class SplitPersonPage extends StatefulWidget {
  const SplitPersonPage({required this.personId, super.key});
  final String personId;
  @override
  State<SplitPersonPage> createState() => _SplitPersonPageState();
}

class _SplitPersonPageState extends State<SplitPersonPage> {
  SplitData d = SplitData.load();

  Future settle() async {
    final int b = balanceWith(widget.personId, d.entries, d.settlements);
    final String name = d.name(widget.personId);
    final double? amount = await askAmount(context, "ps-split-settle".tr(), initial: b.abs() / 100);
    if (amount == null || amount == 0) return;
    final int cents = (amount * 100).round();
    final bool theyPay = b > 0; // who pays whom follows the balance (they owe me → they pay me)
    d.settlements.add(Settlement(
        id: SplitData.newId(), date: DateTime.now(), from: theyPay ? widget.personId : me, to: theyPay ? me : widget.personId, cents: cents));
    await d.save();
    // The money: optional, into/out of an account
    final wallets = Provider.of<AllWallets>(context, listen: false);
    final TransactionWallet? wallet = wallets.indexedByPk[appStateSettings["selectedWalletPk"]];
    if (wallet != null) {
      if (theyPay) {
        // Paid back: back in the account, not income
        await createCorrectionTransaction(cents / 100, wallet, title: "ps-split-paid-you".tr(namedArgs: {"name": name}));
      } else {
        // You paying your part: spending, in the category you pick
        final picked = await selectCategorySequence(context,
            selectedCategory: null, setSelectedCategory: (_) {}, selectedSubCategory: null, setSelectedSubCategory: (_) {},
            selectedIncomeInitial: false, allowReorder: false, fullSnap: true,
            subtitle: "ps-split-pay-category".tr());
        if (picked.main != null)
          await processAddTransactionFromParams(context, {
            "title": "ps-split-you-paid".tr(namedArgs: {"name": name}),
            "amount": (-cents / 100).toString(),
            "walletPk": wallet.walletPk,
            "categoryPk": picked.main!.categoryPk,
            if (picked.sub != null) "subcategoryPk": picked.sub!.categoryPk,
          }, quiet: true);
      }
    }
    setState(() => d = SplitData.load());
  }

  Future rename() async {
    final p = d.people.firstWhere((p) => p.id == widget.personId);
    final name = await askText(context, "ps-split-rename".tr(), initial: p.name);
    if (name == null || name.isEmpty) return;
    p.name = name;
    await d.save();
    setState(() {});
  }

  Future delete() async {
    if (balanceWith(widget.personId, d.entries, d.settlements) != 0) {
      openSnackbar(SnackbarMessage(title: "ps-split-cant-delete".tr(), icon: Icons.warning_rounded));
      return;
    }
    d.people.removeWhere((p) => p.id == widget.personId);
    for (final g in d.groups) g.members.remove(widget.personId);
    await d.save();
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final String name = d.name(widget.personId);
    final int b = balanceWith(widget.personId, d.entries, d.settlements);
    final entries = d.entries.where((e) => e.paidBy == widget.personId || e.shares.containsKey(widget.personId)).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    final pays = d.settlements.where((s) => s.from == widget.personId || s.to == widget.personId).toList();
    final day = intl.DateFormat.MMMd(context.locale.toString());
    return PageFramework(
      title: name,
      dragDownToDismiss: true,
      actions: [
        IconButton(tooltip: "ps-split-rename".tr(), icon: Icon(Icons.edit_rounded), onPressed: rename),
        IconButton(tooltip: "delete".tr(), icon: Icon(Icons.delete_rounded), onPressed: delete),
      ],
      listWidgets: [
        Padding(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 18, vertical: 8),
          child: TextFont(text: balanceText(context, name, b), fontSize: 22, fontWeight: FontWeight.bold, maxLines: 3),
        ),
        if (b != 0)
          Padding(
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 18),
            child: FilledButton(onPressed: settle, child: Text("ps-split-settle".tr())),
          ),
        SettingsHeader(title: "ps-split-history".tr()),
        for (final e in entries)
          SettingsContainer(
            title: e.title,
            description: day.format(e.date) +
                " · " +
                "ps-split-paid-by".tr(namedArgs: {"name": _who(d, e.paidBy), "amount": caughtMoney(context, e.total)}),
            icon: Icons.receipt_long_rounded,
          ),
        for (final s in pays)
          SettingsContainer(
            title: "ps-split-payment".tr(namedArgs: {"from": _who(d, s.from), "to": _who(d, s.to)}),
            description: day.format(s.date) + " · " + caughtMoney(context, s.cents),
            icon: Icons.handshake_rounded,
          ),
        SizedBox(height: 40),
      ],
    );
  }
}

/// A group: its members' totals and the fewest payments to clear it.
class SplitGroupPage extends StatefulWidget {
  const SplitGroupPage({required this.groupId, super.key});
  final String groupId;
  @override
  State<SplitGroupPage> createState() => _SplitGroupPageState();
}

class _SplitGroupPageState extends State<SplitGroupPage> {
  SplitData d = SplitData.load();
  SplitGroup get g => d.groups.firstWhere((g) => g.id == widget.groupId);

  Future record(Settlement s) async {
    d.settlements.add(Settlement(id: SplitData.newId(), date: DateTime.now(), from: s.from, to: s.to, cents: s.cents, groupId: g.id));
    await d.save();
    setState(() => d = SplitData.load());
  }

  @override
  Widget build(BuildContext context) {
    final entries = d.entries.where((e) => e.groupId == g.id).toList()..sort((a, b) => b.date.compareTo(a.date));
    final net = netBalances(entries, d.settlements.where((s) => s.groupId == g.id).toList());
    final payments = simplify(net);
    final day = intl.DateFormat.MMMd(context.locale.toString());
    return PageFramework(
      title: g.name,
      dragDownToDismiss: true,
      actions: [
        IconButton(
          tooltip: "ps-split-new-entry".tr(),
          icon: Icon(Icons.add_rounded),
          onPressed: () async {
            await pushRoute(context, SplitEntryPage(groupId: g.id));
            setState(() => d = SplitData.load());
          },
        ),
      ],
      listWidgets: [
        SelectChips<String>(
          compactTitle: "ps-split-members".tr(),
          items: d.people.map((p) => p.id).toList(),
          getLabel: (id) => d.name(id),
          getSelected: (id) => g.members.contains(id),
          onSelected: (id) async {
            g.members.contains(id) ? g.members.remove(id) : g.members.add(id);
            await d.save();
            setState(() {});
          },
        ),
        SettingsHeader(title: "ps-split-simplify".tr()),
        if (payments.isEmpty)
          Padding(
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 18),
            child: TextFont(text: "ps-split-settled".tr(), fontSize: 15),
          ),
        for (final p in payments)
          SettingsContainer(
            title: "ps-split-payment".tr(namedArgs: {"from": _who(d, p.from), "to": _who(d, p.to)}),
            description: caughtMoney(context, p.cents),
            icon: Icons.handshake_rounded,
            afterWidget: TextButton(onPressed: () => record(p), child: Text("ps-split-record".tr())),
          ),
        SettingsHeader(title: "ps-split-history".tr()),
        for (final e in entries)
          SettingsContainer(
            title: e.title,
            description: day.format(e.date) +
                " · " +
                "ps-split-paid-by".tr(namedArgs: {"name": _who(d, e.paidBy), "amount": caughtMoney(context, e.total)}),
            icon: Icons.receipt_long_rounded,
          ),
        SizedBox(height: 40),
      ],
    );
  }
}

/// New split expense. Prefilled when opened from the add-transaction screen.
class SplitEntryPage extends StatefulWidget {
  const SplitEntryPage({this.groupId, this.title, this.amount, this.categoryPk, this.walletPk, super.key});
  final String? groupId, title, categoryPk, walletPk;
  final double? amount;
  @override
  State<SplitEntryPage> createState() => _SplitEntryPageState();
}

class _SplitEntryPageState extends State<SplitEntryPage> {
  SplitData d = SplitData.load();
  late final TextEditingController title = TextEditingController(text: widget.title ?? "");
  late double amount = (widget.amount ?? 0).abs();
  String paidBy = me;
  late List<String> people = widget.groupId != null
      ? [me, ...d.groups.firstWhere((g) => g.id == widget.groupId).members]
      : [me];
  String mode = "equal";
  final Map<String, TextEditingController> values = {};
  TransactionCategory? category, subcategory;
  late String walletPk = widget.walletPk ?? appStateSettings["selectedWalletPk"];

  @override
  void initState() {
    super.initState();
    if (widget.categoryPk != null)
      database.getCategoryInstanceOrNull(widget.categoryPk!).then((c) => setState(() => category = c));
  }

  Map<String, int> shares() => splitAmounts((amount * 100).round(), people, mode,
      {for (final p in people) p: (double.tryParse((values[p]?.text ?? "").replaceAll(",", ".")) ?? 0) * (mode == "exact" ? 100 : 1)});

  Future save() async {
    final s = shares();
    final int total = (amount * 100).round();
    if (title.text.trim().isEmpty || total == 0 || people.length < 2) {
      openSnackbar(SnackbarMessage(title: "ps-split-incomplete".tr(), icon: Icons.warning_rounded));
      return;
    }
    if (s.values.fold<int>(0, (a, b) => a + b) != total) {
      openSnackbar(SnackbarMessage(title: "ps-split-doesnt-add-up".tr(), icon: Icons.warning_rounded));
      return;
    }
    if (paidBy == me && category == null) {
      final picked = await selectCategorySequence(context,
          selectedCategory: null, setSelectedCategory: (_) {}, selectedSubCategory: null, setSelectedSubCategory: (_) {},
          selectedIncomeInitial: false, allowReorder: false, fullSnap: true);
      if (picked.main == null) return;
      category = picked.main;
      subcategory = picked.sub;
    }
    d.entries.add(SplitEntry(
        id: SplitData.newId(), date: DateTime.now(), title: title.text.trim(), paidBy: paidBy, shares: s,
        groupId: widget.groupId, categoryPk: category?.categoryPk));
    await d.save();
    if (paidBy == me) {
      // Your share is your spending; the friends' part leaves the account too, but as money they owe you.
      final int mine = s[me] ?? 0;
      if (mine > 0)
        await processAddTransactionFromParams(context, {
          "title": title.text.trim(),
          "amount": (-mine / 100).toString(),
          "walletPk": walletPk,
          "categoryPk": category!.categoryPk,
          if (subcategory != null) "subcategoryPk": subcategory!.categoryPk,
        }, quiet: true);
      final TransactionWallet? wallet = Provider.of<AllWallets>(context, listen: false).indexedByPk[walletPk];
      if (wallet != null && total - mine > 0)
        await createCorrectionTransaction(-(total - mine) / 100, wallet,
            title: "ps-split-lent-part".tr(namedArgs: {"title": title.text.trim()}));
    }
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final allPeople = [me, ...d.people.map((p) => p.id)];
    final s = shares();
    return PageFramework(
      title: "ps-split-new-entry".tr(),
      dragDownToDismiss: true,
      listWidgets: [
        Padding(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 18, vertical: 6),
          child: TextField(controller: title, decoration: InputDecoration(labelText: "title".tr()), textCapitalization: TextCapitalization.sentences),
        ),
        SettingsContainer(
          title: "amount".tr(),
          description: caughtMoney(context, (amount * 100).round()),
          icon: Icons.euro_rounded,
          onTap: () async {
            final a = await askAmount(context, "amount".tr(), initial: amount);
            if (a != null) setState(() => amount = a);
          },
        ),
        SelectChips<String>(
          compactTitle: "ps-split-who-paid".tr(),
          allowMultipleSelected: false,
          items: allPeople,
          getLabel: (id) => _who(d, id),
          getSelected: (id) => id == paidBy,
          onSelected: (id) => setState(() {
            paidBy = id;
            if (!people.contains(id)) people.add(id);
          }),
        ),
        SelectChips<String>(
          compactTitle: "ps-split-with".tr(),
          items: allPeople,
          getLabel: (id) => _who(d, id),
          getSelected: (id) => people.contains(id),
          onSelected: (id) => setState(() => people.contains(id) ? people.remove(id) : people.add(id)),
        ),
        SelectChips<String>(
          compactTitle: "ps-split-how".tr(),
          allowMultipleSelected: false,
          items: ["equal", "exact", "percent", "shares"],
          getLabel: (m) => "ps-split-mode-$m".tr(),
          getSelected: (m) => m == mode,
          onSelected: (m) => setState(() => mode = m),
        ),
        for (final p in people)
          Padding(
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 22, vertical: 2),
            child: Row(children: [
              Expanded(child: TextFont(text: _who(d, p), fontSize: 16)),
              if (mode != "equal")
                SizedBox(
                  width: 90,
                  child: TextField(
                    controller: values.putIfAbsent(p, () => TextEditingController()),
                    keyboardType: TextInputType.numberWithOptions(decimal: true),
                    textAlign: TextAlign.end,
                    decoration: InputDecoration(suffixText: mode == "percent" ? "%" : mode == "shares" ? "×" : "€"),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              SizedBox(width: 12),
              TextFont(text: caughtMoney(context, s[p] ?? 0), fontSize: 16, fontWeight: FontWeight.bold),
            ]),
          ),
        if (paidBy == me)
          SettingsContainer(
            title: "category".tr().capitalizeFirst,
            description: category == null ? "ps-cards-choose-category".tr() : category!.name + (subcategory == null ? "" : " → " + subcategory!.name),
            icon: Icons.category_rounded,
            onTap: () async {
              final picked = await selectCategorySequence(context,
                  selectedCategory: category, setSelectedCategory: (_) {}, selectedSubCategory: subcategory, setSelectedSubCategory: (_) {},
                  selectedIncomeInitial: false, allowReorder: false, fullSnap: true);
              if (picked.main != null) setState(() {
                category = picked.main;
                subcategory = picked.sub;
              });
            },
          ),
        if (paidBy == me && Provider.of<AllWallets>(context).list.length > 1)
          SelectChips<TransactionWallet>(
            compactTitle: "account".tr(),
            allowMultipleSelected: false,
            items: Provider.of<AllWallets>(context).list,
            getLabel: (w) => w.name,
            getSelected: (w) => w.walletPk == walletPk,
            onSelected: (w) => setState(() => walletPk = w.walletPk),
          ),
        Padding(
          padding: const EdgeInsetsDirectional.all(18),
          child: FilledButton(onPressed: save, child: Text("save".tr())),
        ),
      ],
    );
  }
}
