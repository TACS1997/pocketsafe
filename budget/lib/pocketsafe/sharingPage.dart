// PocketSafe: Settings → Sharing. Share an account with someone by their Gmail; accept what was shared with you.
import 'package:budget/database/tables.dart';
import 'package:budget/pocketsafe/people.dart';
import 'package:budget/pocketsafe/sharing.dart';
import 'package:budget/functions.dart' show pushRoute;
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

/// Runs a share job and shows the result (or the error text, so it can be reported).
Future runShareJob(Future<String?> Function() job, String done) async {
  String? err;
  try {
    shareLastError = null;
    err = await job();
    if (err == "sign-in") err = shareLastError ?? "ps-share-not-signed".tr();
  } catch (e) {
    err = "$e"; // e.g. Firestore PERMISSION_DENIED
  }
  if (err != "cancel") openSnackbar(SnackbarMessage(
    title: err == null ? done.tr() : "ps-share-failed".tr(),
    description: err,
    timeout: Duration(milliseconds: err == null ? 3500 : 12000),
    icon: err == null ? Icons.check_circle_rounded : Icons.warning_rounded,
  ));
}

/// Between us (true) or joint debt (false); null if dismissed.
Future<bool?> askLoanMode(BuildContext context) async {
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

/// "Sharing" row on an account/goal/loan/budget's own page: who it's shared with, and share/invite/stop from there.
class ShareThisSetting extends StatefulWidget {
  const ShareThisSetting(
      {super.key, required this.type, required this.pk, required this.name, this.colour, this.currency, this.decimals, this.meta});
  final String type, pk, name; // type: wallet | goal | loan | budget
  final String? colour, currency;
  final int? decimals;
  final Map<String, dynamic>? meta;
  @override
  State<ShareThisSetting> createState() => _ShareThisSettingState();
}

class _ShareThisSettingState extends State<ShareThisSetting> {
  late List<String>? others = shareId == null ? null : shareMembers()[shareId]; // cached, refreshed online

  String? get shareId => shareIdFor(widget.pk, widget.type);

  @override
  void initState() {
    super.initState();
    loadMembers();
  }

  Future loadMembers() async {
    final id = shareId;
    if (id == null) return;
    try {
      final d = await (await shareDb())?.collection("shares").doc(id).get();
      if (d?.data() == null) return;
      final m = List<String>.from(d!.data()!["members"] ?? [])..remove(myEmail);
      await saveShareMembers(id, m);
      if (mounted) setState(() => others = m);
    } catch (e) {}
  }

  Future shareWith() async {
    bool between = false;
    if (widget.type == "loan" && shareId == null) {
      final b = await askLoanMode(context);
      if (b == null) return;
      between = b;
    }
    final Person? person = await pickPerson(context);
    final String? email = person?.email;
    if (email == null) return;
    await runShareJob(
        () => shareThing(context,
            type: widget.type,
            pk: widget.pk,
            name: widget.name,
            colour: widget.colour,
            currency: widget.currency,
            decimals: widget.decimals,
            meta: widget.meta,
            between: between,
            email: email),
        "ps-share-done");
    if (mounted) setState(() {});
    loadMembers();
  }

  @override
  Widget build(BuildContext context) {
    final id = shareId;
    return SettingsContainer(
      title: "ps-share-title".tr(),
      description: id == null
          ? "ps-share-this-not".tr()
          : others == null || others!.isEmpty
              ? "ps-share-this-on".tr()
              : "ps-share-this-with".tr(namedArgs: {"emails": others!.map(personLabel).join(", ")}),
      icon: id == null ? Icons.share_rounded : Icons.people_rounded,
      onTap: id == null ? shareWith : null,
      afterWidget: id == null
          ? null
          : PopupMenuButton<String>(
              onSelected: (v) async {
                if (v == "invite") return shareWith();
                await runShareJob(() async {
                  await leaveShare(id);
                  return null;
                }, "ps-share-left");
                if (mounted) setState(() => others = null);
              },
              itemBuilder: (_) => [
                PopupMenuItem(value: "invite", child: Text("ps-share-invite".tr())),
                PopupMenuItem(value: "leave", child: Text("ps-share-leave".tr())),
              ],
            ),
    );
  }
}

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
      final links = shareLinks();
      for (final x in s)
        if (links.containsKey(x.id)) await saveShareMembers(x.id, List<String>.from(x.data()["members"] ?? [])..remove(myEmail));
    } catch (e) {
      openSnackbar(SnackbarMessage(title: "ps-share-failed".tr(), description: "$e", timeout: Duration(seconds: 12)));
    }
    if (mounted) setState(() => shares = s);
  }

  Future run(Future<String?> Function() job, String done) async {
    setState(() => busy = true);
    await runShareJob(job, done);
    if (!mounted) return;
    setState(() => busy = false);
    load();
  }

  Future<String?> askEmail() async => (await pickPerson(context))?.email;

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
              final bool? between = await askLoanMode(context);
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
                ? (List<String>.from(s.data()["members"] ?? [])..remove(myEmail)).map(personLabel).join(", ")
                : "ps-share-invited-by".tr(namedArgs: {"email": personLabel(s.data()["owner"] ?? "?")}),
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
        // People: so sharing is picking a nickname instead of typing an email
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 18, end: 8, top: 18),
          child: Row(children: [
            Expanded(child: TextFont(text: "ps-people".tr(), fontSize: 18, fontWeight: FontWeight.bold)),
            IconButton(
              tooltip: "ps-people-new".tr(),
              icon: Icon(Icons.person_add_rounded),
              onPressed: () async {
                await pushRoute(context, EditPersonPage());
                setState(() {});
              },
            ),
          ]),
        ),
        PeopleList(onChanged: () => setState(() {})),
        SizedBox(height: 40),
      ],
    );
  }
}
