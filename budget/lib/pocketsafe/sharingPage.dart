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
    final s = await myShares(context);
    if (mounted) setState(() => shares = s);
  }

  Future run(Future<String?> Function() job, String done) async {
    setState(() => busy = true);
    final String? err = await job();
    if (!mounted) return;
    setState(() => busy = false);
    openSnackbar(SnackbarMessage(
      title: err == null ? done.tr() : "ps-share-failed".tr(),
      icon: err == null ? Icons.check_circle_rounded : Icons.warning_rounded,
    ));
    load();
  }

  Future<String?> askEmail() => askText(context, "ps-share-email".tr());

  Future shareAnAccount() async {
    final wallets = await database.getAllWallets();
    TransactionWallet? picked;
    await openBottomSheet(
      context,
      PopupFramework(
        title: "ps-share-which".tr(),
        child: Column(children: [
          for (final w in wallets)
            SettingsContainer(
              title: w.name,
              icon: Icons.account_balance_wallet_rounded,
              onTap: () {
                picked = w;
                Navigator.pop(context);
              },
            ),
        ]),
      ),
    );
    if (picked == null) return;
    final String? email = await askEmail();
    if (email == null || !email.contains("@")) return;
    await run(() => shareWallet(context, picked!, email), "ps-share-done");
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
            icon: Icons.people_alt_rounded,
            afterWidget: links.containsKey(s.id)
                ? PopupMenuButton<String>(
                    onSelected: (v) async {
                      if (v == "invite") {
                        final String? email = await askEmail();
                        if (email == null || !email.contains("@")) return;
                        final w = await database.getWalletInstance(links[s.id]!);
                        await run(() => shareWallet(context, w, email), "ps-share-done");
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
