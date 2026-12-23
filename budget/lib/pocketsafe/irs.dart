// PocketSafe: IRS deductions (Portugal). Each category can have an IRS type; any expense can be changed by hand.
// Settings: psIrsCat = {categoryPk: type}, psIrsTx = {transactionPk: type | "none"}, psIrsReminded = year.
// Estimates only for the rules confirmed in 2026: health 15% up to €1000, education 30% up to €800,
// general family expenses 35% up to €250; the other types show their totals.
import 'package:budget/colors.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/pocketsafe/analysisPages.dart' show MonthPicker, psHeader, psMoney;
import 'package:budget/pocketsafe/features.dart';
import 'package:budget/pocketsafe/psData.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/notificationsGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/framework/popupFramework.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/settingsContainers.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

const irsTypes = ["saude", "educacao", "habitacao", "lares", "gerais", "cultura"];

/// (rate, cap) for the estimate, or null when only the total is shown.
const Map<String, (double, double)> irsRules = {"saude": (0.15, 1000), "educacao": (0.30, 800), "gerais": (0.35, 250)};

/// Pure: the deduction a year's [spent] gives for [type] (null = no estimate).
double? irsDeduction(String type, double spent) {
  final r = irsRules[type];
  if (r == null) return null;
  final d = spent * r.$1;
  return d > r.$2 ? r.$2 : d;
}

Map<String, String> _catTypes() => Map<String, String>.from(appStateSettings["psIrsCat"] ?? {});
Map<String, String> _txTypes() => Map<String, String>.from(appStateSettings["psIrsTx"] ?? {});

String? irsTypeOf(Transaction t) {
  final o = _txTypes()[t.transactionPk];
  if (o != null) return o == "none" ? null : o;
  return _catTypes()[t.categoryFk];
}

Future<String?> _pickType(BuildContext context, {bool allowNone = true}) async {
  String? picked;
  await openBottomSheet(
    context,
    PopupFramework(
      title: "ps-irs-type".tr(),
      child: Column(children: [
        for (final t in irsTypes)
          SettingsContainer(title: "ps-irs-$t".tr(), icon: Icons.receipt_long_rounded, onTap: () {
            picked = t;
            Navigator.pop(context);
          }),
        if (allowNone)
          SettingsContainer(title: "ps-irs-none".tr(), icon: Icons.block_rounded, onTap: () {
            picked = "none";
            Navigator.pop(context);
          }),
      ]),
    ),
  );
  return picked;
}

class IrsPage extends StatefulWidget {
  const IrsPage({super.key});
  @override
  State<IrsPage> createState() => _IrsPageState();
}

class _IrsPageState extends State<IrsPage> {
  DateTime year = DateTime(DateTime.now().year);
  PsData? data;
  String? open;

  @override
  void initState() {
    super.initState();
    psData(fresh: true).then((d) => mounted ? setState(() => data = d) : null);
  }

  @override
  Widget build(BuildContext context) {
    final d = data;
    final byType = <String, List<Transaction>>{};
    if (d != null) {
      for (final t in d.all) {
        if (!t.paid || t.income || t.amount >= 0 || t.dateCreated.year != year.year) continue;
        final type = irsTypeOf(t);
        if (type != null) (byType[type] ??= []).add(t);
      }
    }
    double total(String type) => (byType[type] ?? []).fold(0.0, (a, t) => a - t.amount);
    final estimate = irsTypes.fold(0.0, (a, t) => a + (irsDeduction(t, total(t)) ?? 0));
    final cats = d?.categories.values.where((c) => !c.income && c.mainCategoryPk == null).toList() ?? [];
    final catTypes = _catTypes();
    return PageFramework(
      title: "ps-f-irs".tr(),
      dragDownToDismiss: true,
      horizontalPaddingConstrained: true,
      listWidgets: [
        MonthPicker(month: year, year: true, onChanged: (y) => setState(() => year = y)),
        if (d == null) Center(child: CircularProgressIndicator()),
        if (d != null) ...[
          Padding(
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 20),
            child: Column(children: [
              TextFont(text: "ps-irs-estimate".tr(), fontSize: 15),
              TextFont(text: psMoney(context, estimate), fontSize: 30, fontWeight: FontWeight.bold, textColor: Colors.green),
              TextFont(text: "ps-irs-note".tr(), fontSize: 12, maxLines: 4, textAlign: TextAlign.center, textColor: getColor(context, "textLight")),
            ]),
          ),
          for (final type in irsTypes) ...[
            ListTile(
              leading: Icon(open == type ? Icons.expand_less_rounded : Icons.expand_more_rounded),
              title: Text("ps-irs-$type".tr()),
              subtitle: irsRules[type] == null
                  ? Text("ps-irs-total-only".tr())
                  : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text("ps-irs-deduction".tr(namedArgs: {
                        "amount": psMoney(context, irsDeduction(type, total(type))!),
                        "cap": psMoney(context, irsRules[type]!.$2),
                      })),
                      SizedBox(height: 4),
                      LinearProgressIndicator(value: irsDeduction(type, total(type))! / irsRules[type]!.$2, minHeight: 6),
                    ]),
              trailing: Text(psMoney(context, total(type)), style: TextStyle(fontWeight: FontWeight.bold)),
              onTap: () => setState(() => open = open == type ? null : type),
            ),
            if (open == type)
              for (final t in byType[type] ?? <Transaction>[])
                ListTile(
                  dense: true,
                  contentPadding: const EdgeInsetsDirectional.only(start: 56, end: 16),
                  title: Text(t.name),
                  subtitle: Text(DateFormat.yMMMd(context.locale.toString()).format(t.dateCreated)),
                  trailing: Text(psMoney(context, t.amount)),
                  onTap: () async {
                    final p = await _pickType(context);
                    if (p == null) return;
                    await updateSettings("psIrsTx", {..._txTypes(), t.transactionPk: p}, updateGlobalState: false);
                    setState(() {});
                  },
                ),
          ],
          psHeader("ps-irs-cats"),
          Padding(
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 20),
            child: TextFont(text: "ps-irs-cats-desc".tr(), fontSize: 13, maxLines: 4, textColor: getColor(context, "textLight")),
          ),
          for (final c in cats)
            ListTile(
              dense: true,
              title: Text(c.name),
              trailing: Text(catTypes[c.categoryPk] == null ? "—" : "ps-irs-${catTypes[c.categoryPk]}".tr()),
              onTap: () async {
                final p = await _pickType(context);
                if (p == null) return;
                final m = _catTypes();
                p == "none" ? m.remove(c.categoryPk) : m[c.categoryPk] = p;
                await updateSettings("psIrsCat", m, updateGlobalState: false);
                setState(() {});
              },
            ),
        ],
        SizedBox(height: 40),
      ],
    );
  }
}

/// Once a year, from 10 February: remind to check the invoices in e-Fatura (deadline at the start of March).
Future psIrsReminder() async {
  if (!psOn("irs")) return;
  final now = DateTime.now();
  if (now.month != 2 || now.day < 10 || appStateSettings["psIrsReminded"] == now.year) return;
  await updateSettings("psIrsReminded", now.year, updateGlobalState: false);
  await flutterLocalNotificationsPlugin.show(76001, "ps-irs-remind-title".tr(), "ps-irs-remind-body".tr(),
      NotificationDetails(android: AndroidNotificationDetails("psAlerts", "Alerts", importance: Importance.high)));
}
