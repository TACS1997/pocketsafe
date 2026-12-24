// PocketSafe: settings pages for rules, round-ups and salary sorting.
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart' show pushRoute;
import 'package:budget/pocketsafe/autoFeatures.dart';
import 'package:budget/pocketsafe/features.dart';
import 'package:budget/pocketsafe/splitPage.dart' show askAmount, askText;
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/framework/popupFramework.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/pages/addTransactionPage.dart' show selectCategorySequence;
import 'package:budget/widgets/settingsContainers.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:budget/widgets/navigationFramework.dart' show navigatorKey;
import 'package:provider/provider.dart';
import 'package:flutter/material.dart';
import 'package:budget/pocketsafe/psForm.dart';
import 'package:budget/widgets/selectAmount.dart' show removeTrailingZeroes;
import 'package:budget/pocketsafe/analysisPages.dart' show psMoney, psMoneyNoContext;
import 'package:budget/struct/notificationsGlobal.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Pick an account; [anyLabel] adds an "any account" choice (returns "").
Future<String?> pickWallet(BuildContext context, {String? anyLabel, String? title, String? exclude}) async {
  final wallets = (await database.getAllWallets()).where((w) => w.walletPk != exclude).toList();
  String? picked;
  await openBottomSheet(
    context,
    PopupFramework(
      title: title ?? "account".tr(),
      child: Column(children: [
        if (anyLabel != null)
          SettingsContainer(title: anyLabel, icon: Icons.all_inclusive_rounded, onTap: () {
            picked = "";
            Navigator.pop(context);
          }),
        for (final w in wallets)
          SettingsContainer(title: w.name, icon: Icons.account_balance_wallet_rounded, onTap: () {
            picked = w.walletPk;
            Navigator.pop(context);
          }),
      ]),
    ),
  );
  return picked;
}

/// Tick any number of accounts; none ticked = all of them. Null when closed without Done.
Future<List<String>?> pickWallets(BuildContext context, List<TransactionWallet> wallets, List<String> initial) async {
  final chosen = {...initial};
  bool done = false;
  await openBottomSheet(
    context,
    PopupFramework(
      title: "ps-roundups-from".tr(),
      child: StatefulBuilder(
        builder: (context, setState) => Column(children: [
          for (final w in wallets)
            CheckboxListTile(
              value: chosen.contains(w.walletPk),
              title: Text(w.name),
              onChanged: (v) => setState(() => v == true ? chosen.add(w.walletPk) : chosen.remove(w.walletPk)),
            ),
          Padding(
            padding: const EdgeInsetsDirectional.only(top: 8),
            child: Text("ps-roundups-from-hint".tr()),
          ),
          SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: () {
                done = true;
                Navigator.pop(context);
              },
              child: Text("ps-form-set".tr()),
            ),
          ),
        ]),
      ),
    ),
  );
  return done ? chosen.toList() : null;
}

Future<Objective?> pickGoal(BuildContext context) async {
  final goals = await database.getAllObjectives(objectiveType: ObjectiveType.goal);
  Objective? picked;
  await openBottomSheet(
    context,
    PopupFramework(
      title: "goals".tr(),
      child: Column(children: [
        for (final o in goals)
          SettingsContainer(title: o.name, icon: Icons.savings_rounded, onTap: () {
            picked = o;
            Navigator.pop(context);
          }),
        if (goals.isEmpty) Padding(padding: const EdgeInsets.all(12), child: TextFont(text: "ps-no-goals".tr(), maxLines: 3)),
      ]),
    ),
  );
  return picked;
}

Future<String> _walletName(String? pk) async =>
    pk == null || pk.isEmpty ? "ps-any-account".tr() : (await database.getWalletInstanceOrNull(pk))?.name ?? "?";

// ---------- Rules ----------

class RulesPage extends StatefulWidget {
  const RulesPage({super.key});
  @override
  State<RulesPage> createState() => _RulesPageState();
}

class _RulesPageState extends State<RulesPage> {
  Map<String, String> names = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future _load() async {
    final n = <String, String>{};
    for (final r in psRules()) {
      if (r["categoryPk"] != null) n["c" + r["categoryPk"]] = (await database.getCategoryInstanceOrNull(r["categoryPk"]))?.name ?? "?";
      if (r["walletPk"] != null) n["w" + r["walletPk"]] = await _walletName(r["walletPk"]);
    }
    if (mounted) setState(() => names = n);
  }

  /// "If the title contains … then category … and account …", one page for a new rule or for editing rule [i].
  Future _edit([int? i]) async {
    final rules = psRules();
    final Map<String, dynamic>? r = i == null ? null : rules[i];
    final v = await psForm(
      context,
      title: (i == null ? "ps-rule-add" : "ps-rule-edit").tr(),
      onDelete: i == null
          ? null
          : () async {
              await savePsRules(psRules()..removeAt(i));
              _load();
            },
      fields: [
        PsField.header("ps-rule-if".tr()),
        PsField.text("contains", "ps-rule-word".tr(), initial: r?["contains"], icon: Icons.title_rounded, required: true),
        PsField.header("ps-rule-then".tr()),
        PsField.pick("categoryPk", "ps-rule-set-category".tr(),
            icon: Icons.category_rounded,
            initial: r?["categoryPk"],
            initialLabel: r?["categoryPk"] == null ? "ps-rule-keep".tr() : names["c" + r!["categoryPk"]],
            pick: (c) async {
              final picked = await selectCategorySequence(c,
                  selectedCategory: null,
                  setSelectedCategory: (_) {},
                  selectedSubCategory: null,
                  setSelectedSubCategory: (_) {},
                  selectedIncomeInitial: null,
                  allowReorder: false,
                  fullSnap: true);
              final m = picked.main;
              return m == null ? null : (m.categoryPk, m.name);
            }),
        PsField.pick("walletPk", "ps-rule-set-account".tr(),
            icon: Icons.account_balance_wallet_rounded,
            initial: r?["walletPk"],
            initialLabel: r?["walletPk"] == null ? "ps-any-account".tr() : names["w" + r!["walletPk"]],
            pick: (c) async {
              final w = await pickWallet(c, anyLabel: "ps-any-account".tr());
              if (w == null) return null;
              return (w.isEmpty ? null : w, await _walletName(w));
            }),
      ],
    );
    if (v == null) return;
    final rule = {"contains": (v["contains"] as String).trim(), "categoryPk": v["categoryPk"], "walletPk": v["walletPk"]};
    final now = psRules();
    i == null ? now.add(rule) : now[i] = rule;
    await savePsRules(now);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final rules = psRules();
    return PageFramework(
      title: "ps-f-rules".tr(),
      dragDownToDismiss: true,
      horizontalPaddingConstrained: true,
      actions: [IconButton(icon: Icon(Icons.add_rounded), tooltip: "ps-rule-add".tr(), onPressed: () => _edit())],
      listWidgets: [
        Padding(
          padding: const EdgeInsetsDirectional.all(18),
          child: TextFont(text: "ps-rules-intro".tr(), fontSize: 15, maxLines: 6),
        ),
        for (int i = 0; i < rules.length; i++)
          SettingsContainer(
            title: "ps-rule-summary".tr(namedArgs: {"word": rules[i]["contains"]}),
            onTap: () => _edit(i),
            description: "ps-rule-then".tr() +
                ": " +
                [
                  if (rules[i]["categoryPk"] != null) names["c" + rules[i]["categoryPk"]] ?? "",
                  if (rules[i]["walletPk"] != null) names["w" + rules[i]["walletPk"]] ?? "",
                ].join(" · "),
            icon: Icons.rule_rounded,
            afterWidget: IconButton(
              icon: Icon(Icons.delete_outline_rounded),
              onPressed: () async {
                await savePsRules([...rules]..removeAt(i));
                setState(() {});
              },
            ),
          ),
        Padding(
          padding: const EdgeInsetsDirectional.all(18),
          child: FilledButton.icon(onPressed: () => _edit(), icon: Icon(Icons.add_rounded), label: Text("ps-rule-add".tr())),
        ),
      ],
    );
  }
}

// ---------- Round-ups ----------

class RoundUpsSetting extends StatelessWidget {
  const RoundUpsSetting({super.key});
  @override
  Widget build(BuildContext context) {
    return StatefulBuilder(builder: (context, setState) {
      // read on every rebuild, so coming back from the page shows the new state
      final goals = psRoundUpGoals();
      return SettingsContainer(
        title: "ps-f-roundUps".tr(),
        description: goals.isEmpty
            ? "ps-roundups-off".tr()
            : "ps-roundups-on-n".tr(namedArgs: {"n": "${goals.length}", "amount": psMoney(context, psRoundUpsWaiting(Provider.of<AllWallets>(context, listen: false)))}),
        icon: Icons.toll_rounded,
        afterWidget: Icon(Icons.chevron_right_rounded),
        onTap: () async {
          await pushRoute(context, RoundUpsPage());
          setState(() {});
        },
      );
    });
  }
}

/// Automatic → Round-ups: the savings account, the goals and their percent, "Move now".
class RoundUpsPage extends StatefulWidget {
  const RoundUpsPage({super.key});
  @override
  State<RoundUpsPage> createState() => _RoundUpsPageState();
}

class _RoundUpsPageState extends State<RoundUpsPage> {
  List<Objective> allGoals = [];
  String walletName = "";
  List<TransactionWallet> wallets = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future _load() async {
    final g = await database.getAllObjectives(objectiveType: ObjectiveType.goal);
    final w = psRoundUps()["toWalletPk"];
    final n = w == null ? "" : await _walletName(w);
    final all = await database.getAllWallets();
    if (mounted) setState(() {
      allGoals = g;
      walletName = n;
      wallets = all;
    });
  }

  @override
  Widget build(BuildContext context) {
    final m = psRoundUps();
    final goals = psRoundUpGoals();
    final int pending = ((m["pending"] ?? 0) as num).toInt();
    return PageFramework(
      title: "ps-f-roundUps".tr(),
      dragDownToDismiss: true,
      horizontalPaddingConstrained: true,
      listWidgets: [
        Padding(padding: const EdgeInsetsDirectional.all(18), child: TextFont(text: "ps-roundups-intro".tr(), fontSize: 15, maxLines: 6)),
        SettingsContainer(
          title: "ps-pick-savings".tr(),
          description: m["toWalletPk"] == null ? "ps-form-choose".tr() : walletName,
          icon: Icons.account_balance_wallet_rounded,
          afterWidget: Icon(Icons.chevron_right_rounded),
          onTap: () async {
            final w = await pickWallet(context, title: "ps-pick-savings".tr());
            if (w == null || w.isEmpty) return;
            await savePsRoundUps({...psRoundUps(), "toWalletPk": w});
            _load();
          },
        ),
        SettingsContainer(
          title: "ps-roundups-from".tr(),
          description: psRoundUpWallets().isEmpty
              ? "ps-roundups-from-all".tr()
              : wallets.where((w) => psRoundUpWallets().contains(w.walletPk)).map((w) => w.name).join(", "),
          icon: Icons.credit_card_rounded,
          afterWidget: Icon(Icons.chevron_right_rounded),
          onTap: () async {
            final picked = await pickWallets(context, wallets.where((w) => w.walletPk != m["toWalletPk"]).toList(), psRoundUpWallets());
            if (picked == null) return;
            await savePsRoundUps({...psRoundUps(), "fromWallets": picked});
            setState(() {});
          },
        ),
        SettingsHeader(title: "goals".tr()),
        if (allGoals.isEmpty) Padding(padding: const EdgeInsets.all(18), child: TextFont(text: "ps-no-goals".tr(), maxLines: 3)),
        for (final o in allGoals)
          RoundUpGoalRow(
            objectivePk: o.objectivePk,
            name: o.name,
            use: goals.containsKey(o.objectivePk),
            pct: goals[o.objectivePk],
            others: goals,
            onChanged: (use, pct) async {
              await psSetRoundUpGoal(o.objectivePk, use, pct);
              setState(() {});
            },
          ),
        if (goals.isNotEmpty && roundUpRest(goals) > 0 && goals.values.every((v) => v != null))
          Padding(
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 18, vertical: 6),
            child: TextFont(
                text: "ps-roundups-unassigned".tr(namedArgs: {"pct": removeTrailingZeroes(roundUpRest(goals).toStringAsFixed(1))}),
                fontSize: 13,
                maxLines: 3),
          ),
        if (goals.isNotEmpty) ...[
          SettingsHeader(title: "ps-roundups-waiting".tr(namedArgs: {"amount": psMoney(context, psRoundUpsWaiting(Provider.of<AllWallets>(context, listen: false)))})),
          Padding(
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 18, vertical: 6),
            child: Row(children: [
              Expanded(
                child: FilledButton(
                  onPressed: pending > 0 && m["toWalletPk"] != null
                      ? () async {
                          await psSaveRoundUps(context);
                          setState(() {});
                        }
                      : null,
                  child: Text("ps-roundups-move".tr()),
                ),
              ),
              SizedBox(width: 10),
              Expanded(
                child: OutlinedButton(
                  onPressed: () async {
                    await savePsRoundUps({});
                    _load();
                  },
                  child: Text("ps-turn-off".tr()),
                ),
              ),
            ]),
          ),
        ],
        SizedBox(height: 40),
      ],
    );
  }
}

/// One goal's round-up choice: a switch, its percent, and "Rest" (the percent no other goal has) when not set.
class RoundUpGoalRow extends StatelessWidget {
  const RoundUpGoalRow(
      {required this.objectivePk, required this.name, required this.use, required this.pct, required this.others, required this.onChanged, super.key});
  final String objectivePk, name;
  final bool use;
  final double? pct;
  final Map<String, double?> others; // every goal's percent (this one is ignored)
  final void Function(bool use, double? pct) onChanged;

  @override
  Widget build(BuildContext context) {
    final rest = roundUpRest(others, except: objectivePk);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SettingsContainerSwitch(
        key: ValueKey("ru$objectivePk$use"),
        title: name,
        description: use ? (pct == null ? "ps-roundups-no-pct".tr() : removeTrailingZeroes(pct!.toStringAsFixed(1)) + "%") : null,
        initialValue: use,
        icon: Icons.savings_rounded,
        onSwitched: (v) => onChanged(v, v ? (others.isEmpty ? 100 : null) : null),
      ),
      if (use)
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 58, end: 18, bottom: 6),
          child: Wrap(spacing: 8, runSpacing: 6, children: [
            OutlinedButton.icon(
              icon: Icon(Icons.percent_rounded, size: 18),
              label: Text("ps-roundups-set-pct".tr()),
              onPressed: () async {
                final a = await askAmount(context, "ps-roundups-pct".tr(namedArgs: {"goal": name}), initial: pct ?? rest, money: false, suffix: "%");
                if (a != null) onChanged(true, a.clamp(0, 100).toDouble());
              },
            ),
            if (pct == null && rest > 0)
              FilledButton.tonal(
                onPressed: () => onChanged(true, rest),
                child: Text("ps-roundups-rest".tr(namedArgs: {"pct": removeTrailingZeroes(rest.toStringAsFixed(1))})),
              ),
          ]),
        ),
    ]);
  }
}

/// "Move €X" for the round-ups waiting: shared by the goals' percents; any part no goal has goes to savings too.
Future psSaveRoundUps(BuildContext context) async {
  if (_movingRoundUps) return; // a second tap would move it again
  _movingRoundUps = true;
  try {
    await _moveRoundUps(context);
  } finally {
    _movingRoundUps = false;
  }
}

bool _movingRoundUps = false;

Future _moveRoundUps(BuildContext context) async {
  final goals = psRoundUpGoals();
  final String? to = psRoundUps()["toWalletPk"];
  if (((psRoundUps()["pending"] ?? 0) as num) <= 0 || goals.isEmpty || to == null) return;
  final wallets = await database.getAllWallets();
  final all = AllWallets(list: wallets, indexedByPk: {for (final w in wallets) w.walletPk: w});
  final existing = all.indexedByPk.keys.toSet();
  // Each account gives its own part; what has no account any more (or never had one) is asked for.
  if (roundUpParts(psRoundUps(), existing).$2 > 0) {
    if (!context.mounted) return;
    final from = await pickWallet(context, title: "ps-pick-from".tr(), exclude: to);
    if (from == null || from.isEmpty) return;
    final (parts, noAccount) = roundUpParts(psRoundUps(), existing);
    await savePsRoundUps({...psRoundUps(), "pendingBy": {...parts, from: (parts[from] ?? 0) + noAccount}});
  }
  final total = psRoundUpsWaiting(all);
  for (final p in roundUpParts(psRoundUps(), existing).$1.entries) {
    for (final e in splitRoundUps(p.value, goals).entries) {
      await psMoveToGoal(
          goalPk: e.key.isEmpty ? null : e.key, fromWalletPk: p.key, toWalletPk: to, amount: e.value / 100, title: "ps-f-roundUps".tr());
    }
    // only this part stops waiting: a payment saved meanwhile keeps its round-up
    final left = addPendingRoundUp(psRoundUps(), p.key, -p.value);
    (left["pendingBy"] as Map).removeWhere((_, v) => v == 0);
    await savePsRoundUps(left);
  }
  if (context.mounted) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text("ps-roundups-moved-n".tr(namedArgs: {"amount": psMoney(context, total), "n": "${goals.length}"}))));
  }
}

// ---------- Salary sorting ----------

class SalarySortPage extends StatefulWidget {
  const SalarySortPage({super.key});
  @override
  State<SalarySortPage> createState() => _SalarySortPageState();
}

class _SalarySortPageState extends State<SalarySortPage> {
  Map<String, String> names = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future _load() async {
    final s = psSalary();
    final goals = {for (final o in await database.getAllObjectives(objectiveType: ObjectiveType.goal)) o.objectivePk: o.name};
    final n = <String, String>{"from": await _walletName(s["walletPk"]), "to": await _walletName(s["toWalletPk"]), ...goals};
    if (mounted) setState(() => names = n);
  }

  Future _save(Map<String, dynamic> s) async {
    await savePsSalary(s);
    _load();
  }

  /// A goal's share of the salary: one page for a new one or for editing share [i].
  Future _editSplit([int? i]) async {
    final s = psSalary();
    final List splits = [...(s["splits"] ?? [])];
    final Map? cur = i == null ? null : splits[i];
    final v = await psForm(context,
        title: (i == null ? "ps-salary-add" : "ps-salary-edit").tr(),
        onDelete: i == null ? null : () => _save(splits.length == 1 ? {} : {...s, "splits": splits..removeAt(i)}),
        fields: [
          PsField.pick("goalPk", "goals".tr(),
              icon: Icons.savings_rounded,
              required: true,
              initial: cur?["goalPk"],
              initialLabel: cur == null ? null : names[cur["goalPk"]],
              pick: (c) async {
                final o = await pickGoal(c);
                return o == null ? null : (o.objectivePk, o.name);
              }),
          PsField.number("pct", "ps-salary-pct".tr(),
              initial: ((cur?["pct"] ?? 10) as num).toDouble(), suffix: "%", icon: Icons.percent_rounded, required: true),
        ]);
    if (v == null || ((v["pct"] ?? 0) as num) <= 0) return;
    final split = {"goalPk": v["goalPk"], "pct": v["pct"]};
    i == null ? splits.add(split) : splits[i] = split;
    _save({...psSalary(), "splits": splits});
  }

  @override
  Widget build(BuildContext context) {
    final s = psSalary();
    final List splits = s["splits"] ?? [];
    return PageFramework(
      title: "ps-f-salarySort".tr(),
      dragDownToDismiss: true,
      horizontalPaddingConstrained: true,
      listWidgets: [
        Padding(padding: const EdgeInsetsDirectional.all(18), child: TextFont(text: "ps-salary-intro".tr(), fontSize: 15, maxLines: 6)),
        SettingsContainer(
          title: "ps-salary-from".tr(),
          description: s["walletPk"] == null ? "-" : names["from"],
          icon: Icons.account_balance_wallet_rounded,
          onTap: () async {
            final w = await pickWallet(context);
            if (w != null) _save({...s, "walletPk": w});
          },
        ),
        SettingsContainer(
          title: "ps-salary-min".tr(),
          description: psMoney(context, ((s["min"] ?? 500) as num).toDouble()),
          icon: Icons.euro_rounded,
          onTap: () async {
            final a = await askAmount(context, "ps-salary-min".tr(), initial: ((s["min"] ?? 500) as num).toDouble());
            if (a != null) _save({...s, "min": a});
          },
        ),
        SettingsContainer(
          title: "ps-salary-to".tr(),
          description: s["toWalletPk"] == null ? "-" : names["to"],
          icon: Icons.savings_rounded,
          onTap: () async {
            final w = await pickWallet(context);
            if (w != null) _save({...s, "toWalletPk": w});
          },
        ),
        SettingsHeader(title: "goals".tr()),
        for (int i = 0; i < splits.length; i++)
          SettingsContainer(
            title: names[splits[i]["goalPk"]] ?? "?",
            description: "${removeTrailingZeroes("${splits[i]["pct"]}")}%",
            icon: Icons.savings_rounded,
            onTap: () => _editSplit(i),
            afterWidget: IconButton(
              icon: Icon(Icons.delete_outline_rounded),
              // the last goal removed turns salary sorting off completely
              onPressed: () => _save(splits.length == 1 ? {} : {...s, "splits": [...splits]..removeAt(i)}),
            ),
          ),
        Padding(
          padding: const EdgeInsetsDirectional.all(18),
          child: FilledButton.icon(
            icon: Icon(Icons.add_rounded),
            label: Text("ps-salary-add".tr()),
            onPressed: () => _editSplit(),
          ),
        ),
      ],
    );
  }
}

List<Widget> psAutomaticRows(BuildContext context) => [
      if (psOn("roundUps")) RoundUpsSetting(),
      if (psOn("salarySort"))
        SettingsContainerOpenPage(openPage: SalarySortPage(), title: "ps-f-salarySort".tr(), description: "ps-f-salarySort-desc".tr(), icon: Icons.call_split_rounded),
    ];

List<Widget> psRulesRows(BuildContext context) => [
      if (psOn("rules"))
        SettingsContainerOpenPage(openPage: RulesPage(), title: "ps-f-rules".tr(), description: "ps-f-rules-desc".tr(), icon: Icons.rule_rounded),
    ];

void openRules(BuildContext context) => pushRoute(context, RulesPage());

/// From the 1st of each month, once: "€X of round-ups waiting: move them to <goal>".
Future psRoundUpReminder() async {
  if (!psOn("roundUps")) return;
  final m = psRoundUps();
  final now = DateTime.now();
  final key = "${now.year}-${now.month}";
  if (((m["pending"] ?? 0) as num) <= 0 || psRoundUpGoals().isEmpty || m["reminded"] == key) return;
  await savePsRoundUps({...m, "reminded": key});
  final c = navigatorKey.currentContext;
  final waiting = psRoundUpsWaiting(c == null ? null : Provider.of<AllWallets>(c, listen: false));
  await flutterLocalNotificationsPlugin.show(76002, "ps-f-roundUps".tr(),
      "ps-roundups-remind".tr(namedArgs: {"amount": psMoneyNoContext(waiting)}),
      NotificationDetails(android: AndroidNotificationDetails("psAlerts", "Alerts", importance: Importance.high)));
}
