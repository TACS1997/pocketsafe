// PocketSafe: Settings → Purchase catching (replaces Cashew's template-based notification scanning).
import 'package:budget/functions.dart' show psMask, psPrivate, pushRoute;
import 'package:budget/pocketsafe/bankGuide.dart';
import 'package:budget/pocketsafe/catching.dart';
import 'package:budget/pocketsafe/feedback.dart';
import 'package:budget/pocketsafe/native.dart';
import 'package:budget/pocketsafe/caughtInfo.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/globalSnackbar.dart';
import 'package:budget/widgets/openSnackbar.dart';
import 'package:budget/widgets/settingsContainers.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:budget/widgets/util/onAppResume.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' as intl;

String caughtMoney(BuildContext context, int cents, {bool mask = true}) => mask && psPrivate
    ? psMask
    : intl.NumberFormat.simpleCurrency(name: "EUR", locale: context.locale.toString()).format(cents / 100);

class PurchaseCatchingPage extends StatefulWidget {
  const PurchaseCatchingPage({super.key});
  @override
  State<PurchaseCatchingPage> createState() => _PurchaseCatchingPageState();
}

class _PurchaseCatchingPageState extends State<PurchaseCatchingPage> {
  bool enabled = false;
  List<Caught> caught = [];
  List<CatchApp> apps = [];
  bool showHidden = false;

  // Apps hidden from the list (setting psCatchHiddenApps); hiding doesn't change whether they are read.
  List<String> get hidden => [for (final p in (appStateSettings["psCatchHiddenApps"] ?? []) as List) p.toString()];
  Future setHidden(String pkg, bool hide) async {
    final h = hidden..remove(pkg);
    if (hide) h.add(pkg);
    await updateSettings("psCatchHiddenApps", h, updateGlobalState: false);
    setState(() {});
  }

  // catchHealth: connected/heard (ms, 0 = never), notifs (PocketSafe may post), xiaomi.
  Map<String, dynamic> health = {};

  @override
  void initState() {
    super.initState();
    load();
  }

  Future load() async {
    final e = await catchEnabled();
    final c = await nativeCaught();
    final a = await catchApps();
    final h = Map<String, dynamic>.from(await pocketSafeChannel.invokeMethod("catchHealth") ?? {});
    if (mounted) setState(() { enabled = e; caught = c; apps = a; health = h; });
  }

  Future act(Caught c, String state) async {
    await setCaughtState(c.id, state);
    if (state == "add") await syncCaught();
    await load();
  }

  @override
  Widget build(BuildContext context) {
    final waiting = caught.where((c) => c.state == "new").toList();
    final unknown = caught.where((c) => c.state == "unknown").toList();
    final outlined = appStateSettings["outlinedIcons"] == true;
    return OnAppResume(
      onAppResume: load,
      child: PageFramework(
        title: "ps-catch-title".tr(),
        dragDownToDismiss: true,
        listWidgets: [
          Padding(
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 18, vertical: 8),
            child: TextFont(text: "ps-catch-explain".tr(), fontSize: 15, maxLines: 10),
          ),
          if (enabled) ...[
            SettingsContainer(
              title: "ps-catch-on".tr(),
              // When Android last gave PocketSafe any notification: a stale time means the reader was stopped.
              description: (health["heard"] ?? 0) == 0
                  ? "ps-catch-heard-never".tr()
                  : "ps-catch-heard".tr(namedArgs: {
                      "when": intl.DateFormat.MMMd(context.locale.toString()).add_Hm().format(DateTime.fromMillisecondsSinceEpoch(health["heard"]))
                    }),
              icon: outlined ? Icons.notifications_active_outlined : Icons.notifications_active_rounded,
            ),
            if (health["notifs"] == false)
              SettingsContainer(
                title: "ps-catch-notifs-off".tr(),
                description: "ps-catch-notifs-off-desc".tr(),
                icon: Icons.notifications_off_rounded,
                onTap: () => pocketSafeChannel.invokeMethod("openNotifSettings"),
              ),
            // Each Xiaomi row goes once done: battery as Android reports it; Autostart as Xiaomi reports it,
            // or, where it can't be read, once its page was opened.
            if (health["xiaomi"] == true && !(health["autostart"] ?? health["autostartOpened"] == true))
              SettingsContainer(
                title: "ps-catch-autostart".tr(),
                description: "ps-catch-autostart-desc".tr(),
                icon: Icons.play_circle_rounded,
                onTap: () => pocketSafeChannel.invokeMethod("openAutostart"),
              ),
            if (health["xiaomi"] == true && health["battery"] != true)
              SettingsContainer(
                title: "ps-catch-battery".tr(),
                description: "ps-catch-battery-desc".tr(),
                icon: Icons.battery_charging_full_rounded,
                onTap: () => pocketSafeChannel.invokeMethod("openAppInfo"),
              ),
          ]
          else ...[
            SettingsContainer(
              title: "ps-catch-enable".tr(),
              description: "ps-catch-restricted".tr(),
              icon: outlined ? Icons.notification_add_outlined : Icons.notification_add_rounded,
              onTap: () => pocketSafeChannel.invokeMethod("openCatchSettings"),
            ),
            SettingsContainer(
              title: "ps-app-info".tr(),
              icon: outlined ? Icons.info_outlined : Icons.info_rounded,
              onTap: () => pocketSafeChannel.invokeMethod("openAppInfo"),
            ),
          ],
          if (waiting.isNotEmpty) SettingsHeader(title: "ps-caught-waiting".tr()),
          for (final c in waiting)
            Padding(
              padding: const EdgeInsetsDirectional.symmetric(horizontal: 18, vertical: 4),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    TextFont(text: tidyShop(c.merchant), fontSize: 16, fontWeight: FontWeight.bold),
                    TextFont(
                      text: c.isDebit
                          ? [
                              "ps-debit".tr(),
                              if (c.cents != 0) caughtMoney(context, c.cents),
                              if (c.due != null) intl.DateFormat.MMMd(context.locale.toString()).format(c.due!),
                            ].join(" · ")
                          : caughtMoney(context, c.cents) + " · " + intl.DateFormat.MMMd(context.locale.toString()).add_Hm().format(c.time),
                      fontSize: 13,
                    ),
                  ]),
                ),
                TextButton(onPressed: () => act(c, "ignored"), child: Text("ps-ignore".tr())),
                FilledButton.tonal(onPressed: () async { await syncEdit(c); await load(); }, child: Text("add".tr())),
              ]),
            ),
          SettingsHeader(title: "ps-catch-apps".tr()),
          if (apps.isEmpty)
            Padding(
              padding: const EdgeInsetsDirectional.symmetric(horizontal: 18, vertical: 8),
              child: TextFont(text: "ps-catch-apps-none".tr(), fontSize: 14, maxLines: 6),
            ),
          for (final a in apps)
            if (showHidden || !hidden.contains(a.pkg))
              Row(children: [
                Expanded(
                  child: SettingsContainerSwitch(
                    key: ValueKey(a.pkg),
                    title: a.label,
                    description: hidden.contains(a.pkg) ? "ps-catch-hidden".tr() : a.mail ? "ps-catch-mail".tr() : (a.known ? null : "ps-catch-seen".tr()),
                    initialValue: a.on,
                    icon: outlined ? Icons.apps_outlined : Icons.apps_rounded,
                    onSwitched: (v) async {
                      await setCatchApp(a.pkg, v);
                      if (v && !a.mail && mounted) pushRoute(this.context, BankGuidePage(app: a));
                    },
                  ),
                ),
                if (!a.mail)
                  IconButton(
                    icon: Icon(outlined ? Icons.help_outline : Icons.help_outline_rounded),
                    tooltip: "ps-guide-how".tr(),
                    onPressed: () => pushRoute(context, BankGuidePage(app: a)),
                  ),
                IconButton(
                  icon: Icon(hidden.contains(a.pkg) ? Icons.visibility_rounded : Icons.visibility_off_rounded),
                  tooltip: (hidden.contains(a.pkg) ? "ps-catch-unhide" : "ps-catch-hide").tr(),
                  onPressed: () => setHidden(a.pkg, !hidden.contains(a.pkg)),
                ),
                SizedBox(width: 8),
              ]),
          if (apps.any((a) => hidden.contains(a.pkg)))
            Padding(
              padding: const EdgeInsetsDirectional.symmetric(horizontal: 18, vertical: 4),
              child: TextButton.icon(
                icon: Icon(showHidden ? Icons.visibility_off_rounded : Icons.visibility_rounded),
                label: Text(showHidden
                    ? "ps-catch-hide-hidden".tr()
                    : "ps-catch-show-hidden".tr(namedArgs: {"n": "${apps.where((a) => hidden.contains(a.pkg)).length}"})),
                onPressed: () => setState(() => showHidden = !showHidden),
              ),
            ),
          if (unknown.isNotEmpty) ...[
            SettingsHeader(title: "ps-catch-unknown".tr(namedArgs: {"count": unknown.length.toString()})),
            Padding(
              padding: const EdgeInsetsDirectional.symmetric(horizontal: 18, vertical: 4),
              child: TextFont(text: "ps-catch-unknown-sub".tr(), fontSize: 14, maxLines: 6),
            ),
            for (final u in unknown.take(10))
              Padding(
                padding: const EdgeInsetsDirectional.symmetric(horizontal: 18, vertical: 4),
                child: TextFont(text: u.text.replaceAll("\n", " · "), fontSize: 13, maxLines: 4),
              ),
            SettingsContainer(
              title: "ps-report".tr(),
              description: "ps-report-sub".tr(),
              icon: outlined ? Icons.bug_report_outlined : Icons.bug_report_rounded,
              onTap: () => reportUnknown(context, unknown),
            ),
          ],
          SizedBox(height: 50),
        ],
      ),
    );
  }
}


/** Sends the texts it couldn't read (with an optional note) as a bug report, so the reader can learn them. */
Future reportUnknown(BuildContext context, List<Caught> unknown) async {
  final note = TextEditingController();
  final bool? send = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text("ps-report".tr()),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Text("ps-report-privacy".tr()),
        TextField(controller: note, maxLines: 3, decoration: InputDecoration(hintText: "ps-report-hint".tr())),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text("cancel".tr())),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text("ps-send".tr())),
      ],
    ),
  );
  if (send != true) return;
  final ok = await sendFeedback(note.text.trim().isEmpty ? "Notifications not understood" : note.text.trim(),
      bug: true, extra: unknown.map((u) => "${u.pkg}\n${u.text}").join("\n\n"));
  openSnackbar(SnackbarMessage(title: (ok ? "ps-sent" : (feedbackReady ? "ps-send-failed" : "ps-feedback-not-ready")).tr()));
}
