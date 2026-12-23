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
import 'package:flutter/material.dart';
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

  Future _add() async {
    final w = await askText(context, "ps-rule-word".tr());
    if (w == null || w.trim().isEmpty || !mounted) return;
    final picked = await selectCategorySequence(context,
        selectedCategory: null,
        setSelectedCategory: (_) {},
        selectedSubCategory: null,
        setSelectedSubCategory: (_) {},
        selectedIncomeInitial: null,
        allowReorder: false,
        fullSnap: true);
    if (!mounted) return;
    final wallet = await pickWallet(context, anyLabel: "ps-any-account".tr());
    await savePsRules([
      ...psRules(),
      {"contains": w.trim(), "categoryPk": picked.main?.categoryPk, "walletPk": (wallet ?? "").isEmpty ? null : wallet}
    ]);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final rules = psRules();
    return PageFramework(
      title: "ps-f-rules".tr(),
      dragDownToDismiss: true,
      horizontalPaddingConstrained: true,
      actions: [IconButton(icon: Icon(Icons.add_rounded), tooltip: "ps-rule-add".tr(), onPressed: _add)],
      listWidgets: [
        Padding(
          padding: const EdgeInsetsDirectional.all(18),
          child: TextFont(text: "ps-rules-intro".tr(), fontSize: 15, maxLines: 6),
        ),
        for (int i = 0; i < rules.length; i++)
          SettingsContainer(
            title: "“${rules[i]["contains"]}”",
            description: [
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
          child: FilledButton.icon(onPressed: _add, icon: Icon(Icons.add_rounded), label: Text("ps-rule-add".tr())),
        ),
      ],
    );
  }
}

// ---------- Round-ups ----------

class RoundUpsSetting extends StatefulWidget {
  const RoundUpsSetting({super.key});
  @override
  State<RoundUpsSetting> createState() => _RoundUpsSettingState();
}

class _RoundUpsSettingState extends State<RoundUpsSetting> {
  String goalName = "";

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future _load() async {
    final pk = psRoundUps()["goalPk"];
    final o = pk == null ? null : (await database.getAllObjectives(objectiveType: ObjectiveType.goal)).where((o) => o.objectivePk == pk).firstOrNull;
    if (mounted) setState(() => goalName = o?.name ?? "");
  }

  @override
  Widget build(BuildContext context) {
    final m = psRoundUps();
    return SettingsContainer(
      title: "ps-f-roundUps".tr(),
      description: m["goalPk"] == null
          ? "ps-roundups-off".tr()
          : "ps-roundups-on".tr(namedArgs: {"goal": goalName, "amount": psMoney(context, ((m["pending"] ?? 0) as num) / 100)}),
      icon: Icons.toll_rounded,
      onTap: () async {
        final o = await pickGoal(context);
        if (o == null || !mounted) return;
        final to = await pickWallet(context, title: "ps-pick-savings".tr());
        if (to == null) return;
        await savePsRoundUps({...m, "goalPk": o.objectivePk, "toWalletPk": to});
        _load();
      },
      afterWidget: m["goalPk"] == null
          ? null
          : Row(mainAxisSize: MainAxisSize.min, children: [
              if (((m["pending"] ?? 0) as num) > 0)
                TextButton(
                  onPressed: () async {
                    await psSaveRoundUps(context);
                    setState(() {});
                  },
                  child: Text("ps-roundups-move".tr()),
                ),
              IconButton(
              icon: Icon(Icons.close_rounded),
              tooltip: "ps-turn-off".tr(),
              onPressed: () async {
                await savePsRoundUps({});
                setState(() {});
              },
            ),
            ]),
    );
  }
}

/// "Move €X to <goal>" for the round-ups waiting.
Future psSaveRoundUps(BuildContext context) async {
  final m = psRoundUps();
  final int cents = ((m["pending"] ?? 0) as num).toInt();
  if (cents <= 0 || m["goalPk"] == null || m["toWalletPk"] == null) return;
  final from = await pickWallet(context, title: "ps-pick-from".tr(), exclude: m["toWalletPk"]);
  if (from == null || from.isEmpty) return;
  await psMoveToGoal(goalPk: m["goalPk"], fromWalletPk: from, toWalletPk: m["toWalletPk"], amount: cents / 100, title: "ps-f-roundUps".tr());
  await savePsRoundUps({...m, "pending": 0});
  final goal = (await database.getAllObjectives(objectiveType: ObjectiveType.goal)).where((o) => o.objectivePk == m["goalPk"]).firstOrNull;
  if (context.mounted) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
        content: Text("ps-roundups-moved".tr(namedArgs: {"amount": psMoney(context, cents / 100), "goal": goal?.name ?? ""}))));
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
            onPressed: () async {
              final o = await pickGoal(context);
              if (o == null || !mounted) return;
              final pct = await askAmount(context, "ps-salary-pct".tr(), initial: 10, money: false);
              if (pct == null || pct <= 0) return;
              _save({...s, "splits": [...splits, {"goalPk": o.objectivePk, "pct": pct}]});
            },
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
  if (((m["pending"] ?? 0) as num) <= 0 || m["goalPk"] == null || m["reminded"] == key) return;
  await savePsRoundUps({...m, "reminded": key});
  await flutterLocalNotificationsPlugin.show(76002, "ps-f-roundUps".tr(),
      "ps-roundups-remind".tr(namedArgs: {"amount": psMoneyNoContext(((m["pending"] as num)) / 100)}),
      NotificationDetails(android: AndroidNotificationDetails("psAlerts", "Alerts", importance: Importance.high)));
}
