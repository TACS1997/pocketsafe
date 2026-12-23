// PocketSafe: saldo cativo (money held on an account, e.g. a hotel or fuel pre-authorisation).
// Stored in the settings (psHolds: {walletPk: [{id, name, amount, created}]}), so backups carry it.
// The account card shows saldo autorizado (balance − holds not yet taken off; a hold can be marked as already taken off). A new expense in that account that matches a cativo asks to release it
// (same value) or to take that much from it (smaller value), so one cativo can be used by several transactions.
import 'package:budget/database/tables.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:budget/functions.dart' show convertToMoney;
import 'package:provider/provider.dart';
import 'package:budget/pocketsafe/splitPage.dart' show askAmount, askText;
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/framework/popupFramework.dart';
import 'package:budget/widgets/navigationFramework.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/settingsContainers.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

List<Map<String, dynamic>> holdsOf(String walletPk) =>
    List<Map<String, dynamic>>.from(((appStateSettings["psHolds"] ?? {}) as Map)[walletPk] ?? [])
        .map((h) => Map<String, dynamic>.from(h))
        .toList();

double holdTotal(String walletPk) => holdsOf(walletPk).fold(0.0, (s, h) => s + (h["amount"] as num).toDouble());

/// Holds whose amount is NOT yet taken off the app's balance ("counted" = already taken off).
double holdUncounted(String walletPk) =>
    holdsOf(walletPk).where((h) => h["counted"] != true).fold(0.0, (s, h) => s + (h["amount"] as num).toDouble());
double holdCounted(String walletPk) => holdTotal(walletPk) - holdUncounted(walletPk);

/// Saldo autorizado (what can be spent now) and saldo contabilístico (with the holds) from the app's balance.
double authorisedBalance(String walletPk, double balance) => balance - holdUncounted(walletPk);
double bookBalance(String walletPk, double balance) => balance + holdCounted(walletPk);

Future _saveHolds(String walletPk, List<Map<String, dynamic>> list) {
  final m = Map<String, dynamic>.from(appStateSettings["psHolds"] ?? {});
  list.isEmpty ? m.remove(walletPk) : m[walletPk] = list;
  return updateSettings("psHolds", m, updateGlobalState: true);
}

Future addHold(String walletPk, String name, double amount, {bool counted = false}) => _saveHolds(walletPk, [
      ...holdsOf(walletPk),
      {
        "id": DateTime.now().microsecondsSinceEpoch.toString(),
        "name": name,
        "amount": amount,
        "created": DateTime.now().millisecondsSinceEpoch,
        "counted": counted,
      }
    ]);

/// Takes [amount] off a cativo; it's removed once nothing is left.
Future takeFromHold(String walletPk, String id, double amount) => _saveHolds(
    walletPk,
    holdsOf(walletPk)
        .map((h) => h["id"] == id ? {...h, "amount": (h["amount"] as num).toDouble() - amount} : h)
        .where((h) => (h["amount"] as num) > 0.005)
        .toList());

/// The cativo a spend of [spent] (titled [title]) fits: same value first, then one whose name is in the title,
/// then the oldest one the spend is at least half of. Only cativos made before [when], so imports don't match.
Map<String, dynamic>? holdMatch(List<Map<String, dynamic>> holds, double spent, DateTime when, {String title = ""}) {
  final ok = holds.where((h) => (h["created"] as int) <= when.millisecondsSinceEpoch + 60000).toList();
  for (final h in ok) if (((h["amount"] as num) - spent).abs() < 0.005) return h;
  final t = title.toLowerCase();
  bool named(Map h) => (h["name"] ?? "").toString().toLowerCase().split(RegExp(r"\W+")).any((w) => w.length >= 3 && t.contains(w));
  for (final h in ok) if ((h["amount"] as num) > spent && named(h)) return h;
  for (final h in ok) if ((h["amount"] as num) > spent && spent >= (h["amount"] as num) / 2) return h;
  return null;
}

/// Called after a new transaction is saved.
Future psCheckHolds(Transaction t) async {
  if (t.income || t.amount >= 0 || !t.paid) return;
  final h = holdMatch(holdsOf(t.walletFk), -t.amount, t.dateCreated, title: t.name);
  final BuildContext? context = navigatorKey.currentContext;
  if (h == null || context == null) return;
  final double left = (h["amount"] as num).toDouble();
  final bool same = (left + t.amount).abs() < 0.005;
  final bool? yes = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text("ps-hold".tr()),
      content: Text((same ? "ps-hold-release-q" : "ps-hold-take-q").tr(namedArgs: {
        "name": h["name"],
        "amount": (-t.amount).toStringAsFixed(2),
        "left": left.toStringAsFixed(2),
      })),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text("ps-hold-keep".tr())),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text((same ? "ps-hold-release" : "ps-hold-take").tr())),
      ],
    ),
  );
  if (yes == true) await takeFromHold(t.walletFk, h["id"], -t.amount);
}

/// "Saldo cativo" row for the account's edit page.
class HoldsSetting extends StatefulWidget {
  const HoldsSetting({required this.walletPk, super.key});
  final String walletPk;
  @override
  State<HoldsSetting> createState() => _HoldsSettingState();
}

class _HoldsSettingState extends State<HoldsSetting> {
  @override
  Widget build(BuildContext context) {
    final double total = holdTotal(widget.walletPk);
    return SettingsContainer(
      title: "ps-hold".tr(),
      description: total == 0 ? "ps-hold-none".tr() : "ps-hold-total".tr(namedArgs: {"amount": total.toStringAsFixed(2)}),
      icon: Icons.lock_clock_rounded,
      onTap: () async {
        await openBottomSheet(context, PopupFramework(title: "ps-hold".tr(), child: _HoldsList(walletPk: widget.walletPk)));
        if (mounted) setState(() {});
      },
    );
  }
}

class _HoldsList extends StatefulWidget {
  const _HoldsList({required this.walletPk});
  final String walletPk;
  @override
  State<_HoldsList> createState() => _HoldsListState();
}

class _HoldsListState extends State<_HoldsList> {
  @override
  Widget build(BuildContext context) {
    final holds = holdsOf(widget.walletPk);
    return Column(children: [
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text("ps-hold-desc".tr(), textAlign: TextAlign.center),
      ),
      for (final h in holds)
        ListTile(
          leading: Icon(Icons.lock_clock_rounded),
          title: Text(h["name"]),
          trailing: Text((h["amount"] as num).toStringAsFixed(2)),
          subtitle: Text("ps-hold-tap".tr()),
          onTap: () async {
            final double? a = await askAmount(context, "ps-hold-take".tr(), initial: (h["amount"] as num).toDouble());
            if (a != null && a > 0) await takeFromHold(widget.walletPk, h["id"], a);
            setState(() {});
          },
          onLongPress: () async {
            await takeFromHold(widget.walletPk, h["id"], (h["amount"] as num).toDouble());
            setState(() {});
          },
        ),
      TextButton.icon(
        icon: Icon(Icons.add_rounded),
        label: Text("ps-hold-add".tr()),
        onPressed: () async {
          final String? name = await askText(context, "ps-hold-name".tr());
          if (name == null || name.trim().isEmpty || !mounted) return;
          final double? a = await askAmount(context, "ps-hold-amount".tr());
          if (a == null || a <= 0 || !mounted) return;
          // Is it already taken off the balance here (e.g. the expense was already added)?
          final bool? counted = await showDialog<bool>(
            context: context,
            builder: (c) => AlertDialog(
              title: Text("ps-hold".tr()),
              content: Text("ps-hold-counted-q".tr()),
              actions: [
                TextButton(onPressed: () => Navigator.pop(c, false), child: Text("ps-hold-counted-no".tr())),
                FilledButton(onPressed: () => Navigator.pop(c, true), child: Text("ps-hold-counted-yes".tr())),
              ],
            ),
          );
          if (counted == null) return;
          await addHold(widget.walletPk, name.trim(), a, counted: counted);
          setState(() {});
        },
      ),
    ]);
  }
}


/// On the account's page: saldo cativo, autorizado and contabilístico (only when it has a hold).
class HoldsSummary extends StatelessWidget {
  const HoldsSummary({required this.wallet, super.key});
  final TransactionWallet wallet;
  @override
  Widget build(BuildContext context) {
    if (holdsOf(wallet.walletPk).isEmpty) return SizedBox.shrink();
    String money(double v) =>
        convertToMoney(Provider.of<AllWallets>(context), v, currencyKey: wallet.currency, decimals: wallet.decimals);
    Widget row(String key, double v, {bool bold = false}) => Padding(
          padding: const EdgeInsetsDirectional.symmetric(vertical: 2),
          child: Row(children: [
            Expanded(child: TextFont(text: key.tr(), fontSize: 15, fontWeight: bold ? FontWeight.bold : FontWeight.normal)),
            TextFont(text: money(v), fontSize: 15, fontWeight: bold ? FontWeight.bold : FontWeight.normal),
          ]),
        );
    return StreamBuilder<double?>(
      stream: database.watchTotalOfWalletNoConversion(wallet.walletPk),
      builder: (context, snap) {
        final double b = snap.data ?? 0;
        return Padding(
          padding: const EdgeInsetsDirectional.only(bottom: 13, start: 6, end: 6),
          child: Column(children: [
            row("ps-hold", holdTotal(wallet.walletPk)),
            row("ps-hold-authorised", authorisedBalance(wallet.walletPk, b), bold: true),
            row("ps-hold-book", bookBalance(wallet.walletPk, b)),
          ]),
        );
      },
    );
  }
}
