// PocketSafe: Settings → Sharing. Share an account with someone by their Gmail; accept what was shared with you.
import 'package:budget/database/tables.dart';
import 'package:budget/pocketsafe/sharing.dart';
import 'package:budget/pocketsafe/splitPage.dart' show askText;
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/framework/popupFramework.dart';
import 'package:budget/widgets/globalSnackbar.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/openSnackbar.dart';
import 'package:budget/widgets/settingsContainers.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:cloud_firestore/cloud_firestore.dart' hide Transaction;
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

class SharingPage extends StatefulWidget {
  const SharingPage({super.key});
  @override
  State<SharingPage> createState() => _SharingPageState();
}

class _SharingPageState extends State<SharingPage> {
  List<QueryDocumentSnapshot<Map<String, dynamic>>>? shares;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future load() async {
    List<QueryDocumentSnapshot<Map<String, dynamic>>> s = [];
    try {
      s = await myShares(context);
    } catch (e) {
      openSnackbar(SnackbarMessage(title: "ps-share-failed".tr(), description: "$e", timeout: Duration(seconds: 12)));
    }
    if (mounted) setState(() => shares = s);
  }

  Future run(Future<String?> Function() job, String done) async {
    setState(() => busy = true);
    String? err;
    try {
      shareLastError = null;
      err = await job();
      if (err == "sign-in") err = shareLastError ?? "ps-share-not-signed".tr();
    } catch (e) {
      err = "$e"; // e.g. Firestore PERMISSION_DENIED: shown so it can be reported
    }
    if (!mounted) return;
    setState(() => busy = false);
    if (err != "cancel") openSnackbar(SnackbarMessage(
      title: err == null ? done.tr() : "ps-share-failed".tr(),
      description: err,
      timeout: Duration(milliseconds: err == null ? 3500 : 12000),
      icon: err == null ? Icons.check_circle_rounded : Icons.warning_rounded,
    ));
    load();
  }

  Future<String?> askEmail() => askText(context, "ps-share-email".tr());

  Future shareAnAccount() async {
    final wallets = await database.getAllWallets();
    final goals = await database.getAllObjectives(objectiveType: ObjectiveType.goal);
    final loans = await database.getAllObjectives(objectiveType: ObjectiveType.loan);
    final budgets = await database.getAllBudgets();
    Future<String?> Function(String email)? job;
    Widget row(String title, IconData icon, Future<String?> Function(String email) j) => SettingsContainer(
          title: title,
          icon: icon,
          onTap: () {
            job = j;
            Navigator.pop(context);
          },
        );
    Widget header(String key) => Padding(
          padding: const EdgeInsetsDirectional.only(start: 8, top: 12, bottom: 4),
          child: TextFont(text: key.tr(), fontSize: 15, fontWeight: FontWeight.bold),
        );
    await openBottomSheet(
      context,
      PopupFramework(
        title: "ps-share-which".tr(),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          header("accounts"),
          for (final w in wallets)
            row(w.name, Icons.account_balance_wallet_rounded, (e) => shareWallet(context, w, e)),
          if (goals.isNotEmpty) header("goals"),
          for (final o in goals) row(o.name, Icons.savings_rounded, (e) => shareObjective(o, "goal", false, e)),
          if (loans.isNotEmpty) header("loans"),
          for (final o in loans)
            row(o.name, Icons.handshake_rounded, (e) async {
              final bool? between = await askLoanMode();
              if (between == null) return "cancel";
              return shareObjective(o, "loan", between, e);
            }),
          if (budgets.isNotEmpty) header("budgets"),
          for (final b in budgets)
            row(b.name, Icons.donut_small_rounded, (e) => shareThing(context,
                type: "budget", pk: b.budgetPk, name: b.name, colour: b.colour, meta: b.toJson(), email: e)),
        ]),
      ),
    );
    if (job == null) return;
    final String? email = await askEmail();
    if (email == null || !email.contains("@")) return;
    await run(() => job!(email), "ps-share-done");
  }

  Future<String?> shareObjective(Objective o, String type, bool between, String email) => shareThing(context,
      type: type, pk: o.objectivePk, name: o.name, colour: o.colour, meta: o.toJson(), between: between, email: email);

  /// Between us (true) or joint debt (false); null if dismissed.
  Future<bool?> askLoanMode() async {
    bool? picked;
    await openBottomSheet(
      context,
      PopupFramework(
        title: "ps-share-loan-how".tr(),
        child: Column(children: [
          for (final between in [true, false])
            SettingsContainer(
              title: (between ? "ps-share-between" : "ps-share-joint").tr(),
              description: (between ? "ps-share-between-desc" : "ps-share-joint-desc").tr(),
              icon: between ? Icons.swap_horiz_rounded : Icons.group_rounded,
              onTap: () {
                picked = between;
                Navigator.pop(context);
              },
            ),
        ]),
      ),
    );
    return picked;
  }

  @override
  Widget build(BuildContext context) {
    final links = shareLinks();
    return PageFramework(
      title: "ps-share-title".tr(),
      dragDownToDismiss: true,
      listWidgets: [
        Padding(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 18, vertical: 6),
          child: TextFont(text: "ps-share-intro".tr(), fontSize: 15, maxLines: 10),
        ),
        if (myEmail != null)
          Padding(
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 18, vertical: 4),
            child: TextFont(text: "ps-share-signed-in".tr(namedArgs: {"email": myEmail!}), fontSize: 13),
          ),
        Padding(
          padding: const EdgeInsetsDirectional.all(18),
          child: FilledButton.icon(
            onPressed: busy ? null : shareAnAccount,
            icon: Icon(Icons.share_rounded),
            label: Text("ps-share-account".tr()),
          ),
        ),
        if (myEmail == null && shares != null && !busy)
          Padding(
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 18),
            child: TextFont(text: "ps-share-not-signed".tr(), fontSize: 14, maxLines: 5),
          ),
        if (busy) Center(child: Padding(padding: const EdgeInsets.all(12), child: CircularProgressIndicator())),
        if (shares == null && !busy) Center(child: CircularProgressIndicator()),
        for (final s in shares ?? <QueryDocumentSnapshot<Map<String, dynamic>>>[])
          SettingsContainer(
            title: s.data()["name"] ?? "?",
            description: links.containsKey(s.id)
                ? (List<String>.from(s.data()["members"] ?? [])..remove(myEmail)).join(", ")
                : "ps-share-invited-by".tr(namedArgs: {"email": s.data()["owner"] ?? "?"}),
            icon: switch (s.data()["type"]) {
              "goal" => Icons.savings_rounded,
              "loan" => Icons.handshake_rounded,
              "budget" => Icons.donut_small_rounded,
              _ => Icons.account_balance_wallet_rounded,
            },
            afterWidget: links.containsKey(s.id)
                ? PopupMenuButton<String>(
                    onSelected: (v) async {
                      if (v == "invite") {
                        final String? email = await askEmail();
                        if (email == null || !email.contains("@")) return;
                        final d = s.data();
                        await run(
                            () => shareThing(context,
                                type: d["type"] ?? "wallet", pk: links[s.id]!, name: d["name"] ?? "", email: email),
                            "ps-share-done");
                      } else {
                        await run(() async {
                          await leaveShare(s.id);
                          return null;
                        }, "ps-share-left");
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(value: "invite", child: Text("ps-share-invite".tr())),
                      PopupMenuItem(value: "leave", child: Text("ps-share-leave".tr())),
                    ],
                  )
                : FilledButton.tonal(
                    onPressed: () => run(() async {
                      await acceptShare(s);
                      return null;
                    }, "ps-share-accepted"),
                    child: Text("ps-share-accept".tr()),
                  ),
          ),
        SizedBox(height: 40),
      ],
    );
  }
}
