import 'package:budget/pocketsafe/splitSync.dart';
import 'package:budget/pocketsafe/features.dart' show psOn;
import 'package:budget/pocketsafe/repeatSplits.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/pages/addTransactionPage.dart';
import 'package:budget/pages/addWalletPage.dart';
import 'package:budget/pocketsafe/catchingPage.dart';
import 'package:budget/pocketsafe/splitModel.dart';
import 'package:budget/pocketsafe/splitLoans.dart';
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

String _who(String id) => id == me ? "ps-split-me".tr() : id;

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

/// [money] false: a plain number (a percentage, rate, months or day): Cashew's numbers-only keypad, no
/// calculator keys and no currency sign; [suffix] (e.g. "%") is shown after the number.
Future<double?> askAmount(BuildContext context, String title, {double initial = 0, bool money = true, String suffix = ""}) async {
  double amount = initial;
  bool done = false;
  void finish() {
    done = true;
    popRoute(context);
  }

  await openBottomSheet(
    context,
    PopupFramework(
      title: title,
      child: money
          ? SelectAmount(
              amountPassed: initial == 0 ? "0" : removeTrailingZeroes(initial.toString()),
              allowZero: true,
              onlyShowCurrencyIcon: true,
              setSelectedAmount: (a, _) => amount = a.abs(),
              next: finish,
              nextLabel: "set-amount".tr(),
            )
          : SelectAmountValue(
              amountPassed: initial == 0 ? "" : removeTrailingZeroes(initial.toString()),
              allowZero: true,
              suffix: suffix,
              setSelectedAmount: (a, _) => amount = a.abs(),
              next: finish,
              nextLabel: "ps-form-set".tr(),
            ),
    ),
  );
  return done ? amount : null;
}

/// New split expense. Prefilled when opened from the add-transaction screen.
class SplitEntryPage extends StatefulWidget {
  const SplitEntryPage({this.title, this.amount, this.categoryPk, this.walletPk, super.key});
  final String? title, categoryPk, walletPk;
  final double? amount;
  @override
  State<SplitEntryPage> createState() => _SplitEntryPageState();
}

class _SplitEntryPageState extends State<SplitEntryPage> {
  List<String> known = [];
  Map<String, List<String>> groups = splitGroups();
  late final TextEditingController title = TextEditingController(text: widget.title ?? "");
  late double amount = (widget.amount ?? 0).abs();
  String paidBy = me;
  List<String> people = [me];
  String mode = "equal";
  final Map<String, TextEditingController> values = {};
  TransactionCategory? category, subcategory;
  late String walletPk = widget.walletPk ?? appStateSettings["selectedWalletPk"];
  bool repeat = false;

  @override
  void initState() {
    super.initState();
    splitPeople().then((n) => setState(() => known = n));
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
    if (paidBy == me) {
      // One real line for the whole amount (matches the bank); each friend's share goes to their loan.
      await processAddTransactionFromParams(context, {
        "title": title.text.trim(),
        "amount": (-total / 100).toString(),
        "walletPk": walletPk,
        "categoryPk": category!.categoryPk,
        if (subcategory != null) "subcategoryPk": subcategory!.categoryPk,
      }, quiet: true);
      for (final p in people)
        if (p != me) await addToSplitLoan(p, s[p] ?? 0, theyOweMe: true, walletPk: walletPk, title: title.text.trim());
    } else {
      // Someone else paid: your share is a debt to them, spending when you pay it.
      await addToSplitLoan(paidBy, s[me] ?? 0, theyOweMe: false, title: title.text.trim());
    }
    if (repeat)
      await addRepeatSplit({
        "title": title.text.trim(),
        "total": total,
        "shares": s,
        "paidBy": paidBy,
        "walletPk": walletPk,
        "categoryPk": category?.categoryPk,
        "subcategoryPk": subcategory?.categoryPk,
      });
    // PocketSafe: new names → People; People with a Gmail → share their loan (asked once)
    final others = [...people, paidBy].where((p) => p != me);
    await offerSaveNames(context, others);
    if (mounted) await offerSyncSplits(context, others);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Future addPerson() async {
    final n = await askText(context, "ps-split-add-person".tr());
    if (n == null || n.isEmpty) return;
    setState(() {
      if (!known.contains(n)) known.add(n);
      if (!people.contains(n)) people.add(n);
    });
  }

  Future saveGroup() async {
    final n = await askText(context, "ps-split-new-group".tr());
    if (n == null || n.isEmpty) return;
    groups[n] = people.where((p) => p != me).toList();
    await saveSplitGroups(groups);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final allPeople = [me, ...known.where((n) => n != me)];
    final s = shares();
    return PageFramework(
      title: "ps-split-new-entry".tr(),
      dragDownToDismiss: true,
      actions: [IconButton(tooltip: "ps-split-add-person".tr(), icon: Icon(Icons.person_add_rounded), onPressed: addPerson)],
      listWidgets: [
        Padding(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 18, vertical: 6),
          child: TextField(controller: title, decoration: InputDecoration(labelText: "title".tr()), textCapitalization: TextCapitalization.sentences),
        ),
        SettingsContainer(
          title: "amount".tr(),
          description: caughtMoney(context, (amount * 100).round(), mask: false),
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
          getLabel: _who,
          getSelected: (id) => id == paidBy,
          onSelected: (id) => setState(() {
            paidBy = id;
            if (!people.contains(id)) people.add(id);
          }),
        ),
        if (groups.isNotEmpty)
          SelectChips<String>(
            compactTitle: "ps-split-groups".tr(),
            allowMultipleSelected: false,
            items: groups.keys.toList(),
            getLabel: (g) => g,
            getSelected: (g) => groups[g]!.every(people.contains) && people.length == groups[g]!.length + 1,
            onSelected: (g) => setState(() {
              people = [me, ...groups[g]!];
              for (final n in groups[g]!) if (!known.contains(n)) known.add(n);
            }),
            onLongPress: (g) async {
              groups.remove(g);
              await saveSplitGroups(groups);
              setState(() {});
            },
          ),
        SelectChips<String>(
          compactTitle: "ps-split-with".tr(),
          items: allPeople,
          getLabel: _who,
          getSelected: (id) => people.contains(id),
          onSelected: (id) => setState(() => people.contains(id) ? people.remove(id) : people.add(id)),
        ),
        if (people.length > 2)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(end: 12),
              child: TextButton.icon(onPressed: saveGroup, icon: Icon(Icons.group_add_rounded), label: Text("ps-split-save-group".tr())),
            ),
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
              Expanded(child: TextFont(text: _who(p), fontSize: 16)),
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
              TextFont(text: caughtMoney(context, s[p] ?? 0, mask: false), fontSize: 16, fontWeight: FontWeight.bold),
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
        if (psOn("repeatingSplits"))
          SettingsContainerSwitch(
            title: "ps-split-repeat".tr(),
            description: "ps-split-repeat-desc".tr(),
            icon: Icons.repeat_rounded,
            initialValue: repeat,
            onSwitched: (v) => setState(() => repeat = v),
          ),
        Padding(
          padding: const EdgeInsetsDirectional.all(18),
          child: FilledButton(onPressed: save, child: Text("save".tr())),
        ),
      ],
    );
  }
}
