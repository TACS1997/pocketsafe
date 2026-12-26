// PocketSafe bank connection: Settings → Automatic → Bank connection, its step by step guide and the list of banks.
import 'dart:convert';
import 'dart:io';

import 'package:budget/database/tables.dart' show AllWallets;
import 'package:budget/functions.dart' show copyToClipboard, openUrl, pushRoute, readClipboard;
import 'package:budget/pocketsafe/bankGuide.dart' show guideStep;
import 'package:budget/pocketsafe/bankLink.dart';
import 'package:budget/pocketsafe/bankLogic.dart';
import 'package:budget/pocketsafe/native.dart';
import 'package:budget/pocketsafe/settingsSearch.dart' show psSearchNorm;
import 'package:budget/pocketsafe/statementPage.dart' show pickStatementWallet;
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/openPopup.dart';
import 'package:budget/widgets/settingsContainers.dart';
import 'package:budget/widgets/tappable.dart';
import 'package:budget/widgets/textInput.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

const _site = "https://enablebanking.com/cp/applications";

/// What the registration form asks for, in its order: (the form's own label, what to put there). Never translated: the
/// site is in English and the description is shown on the bank's consent page.
const bankFormFields = [
  ("Application name", "PocketSafe"),
  ("Allowed redirect URLs (one per line)", bankReturnPage),
  ("Application description", "Personal budgeting app. Reads my own bank accounts, for my own use only."),
  ("Privacy URL of the application", "https://github.com/TACS1997/pocketsafe-releases/blob/main/PRIVACY.md"),
  ("Terms URL of the application", "https://github.com/TACS1997/pocketsafe-releases/blob/main/README.md"),
];

IconData _icon(IconData rounded, IconData outlined) => appStateSettings["outlinedIcons"] == true ? outlined : rounded;

/// Runs [action]; a problem is told in words. True when it went well.
Future<bool> _try(Future Function() action) async {
  try {
    await action();
    return true;
  } on BankError catch (e) {
    bankSay(e.message, icon: Icons.error_outline_rounded, seconds: 10);
    return false;
  }
}

Widget _text(String text) => Padding(
      padding: const EdgeInsetsDirectional.symmetric(horizontal: 18, vertical: 8),
      child: TextFont(text: text, fontSize: 15, maxLines: 20),
    );

class BankPage extends StatefulWidget {
  const BankPage({super.key});
  @override
  State<BankPage> createState() => _BankPageState();
}

class _BankPageState extends State<BankPage> {
  bool? hasKey;
  Map<String, int> news = {}; // account's hash → lines to check

  @override
  void initState() {
    super.initState();
    bankChanged.addListener(load);
    load();
  }

  @override
  void dispose() {
    bankChanged.removeListener(load);
    super.dispose();
  }

  Future load() async {
    final key = await pocketSafeChannel.invokeMethod<bool>("bankKeyHas") == true;
    final n = {for (final l in bankLinks()) for (final a in l["accounts"]) a["hash"] as String: (await accountNews(a)).length};
    if (mounted) setState(() { hasKey = key; news = n; });
  }

  Future check() async {
    final problem = await checkBanks();
    if (problem != null)
      bankSay(problem.message, icon: Icons.error_outline_rounded, seconds: 10);
    else
      bankSay("ps-bank-checked".tr(), icon: Icons.check_circle_rounded);
  }

  Future changeWallet(Map link, Map a) async {
    final pk = await pickStatementWallet(context, "bank:${a["hash"]}", null,
        title: "ps-bank-which".tr(namedArgs: {"account": "${link["bank"]} ${a["name"]}"}));
    if (pk == null) return;
    await editBank((d) {
      for (final l in d["links"]) for (final x in l["accounts"]) if (x["hash"] == a["hash"]) x["walletPk"] = pk;
    });
  }

  Future ask(String title, String text, String yes, Future Function() action) => openPopup(
        context,
        title: title,
        description: text,
        icon: Icons.warning_amber_rounded,
        onCancel: () => Navigator.pop(context),
        onCancelLabel: "cancel".tr(),
        onSubmit: () {
          Navigator.pop(context);
          _try(action);
        },
        onSubmitLabel: yes,
      );

  @override
  Widget build(BuildContext context) {
    final links = bankLinks();
    final wallets = {for (final w in Provider.of<AllWallets>(context).list) w.walletPk: w.name};
    final day = DateFormat.yMMMd(context.locale.toString());
    final now = DateTime.now();
    String accountText(Map a) => [
          wallets[a["walletPk"]] ?? "ps-bank-no-account".tr(),
          if (a["checked"] == null)
            "ps-bank-never".tr()
          else ...[
            (news[a["hash"]] ?? 0) > 0 ? "ps-bank-to-check".tr(namedArgs: {"n": "${news[a["hash"]]}"}) : "ps-bank-nothing".tr(),
            "ps-bank-last".tr(namedArgs: {
              "when": DateFormat.MMMd(context.locale.toString()).add_Hm().format(DateTime.fromMillisecondsSinceEpoch(a["checked"]))
            }),
          ],
        ].join("\n");
    return PageFramework(
      title: "ps-bank-title".tr(),
      dragDownToDismiss: true,
      horizontalPaddingConstrained: true,
      listWidgets: [
        if (hasKey == false) ...[
          _text("ps-bank-intro".tr()),
          _text("ps-bank-own".tr()),
          SettingsContainer(
            title: "ps-bank-setup".tr(),
            description: "ps-bank-setup-desc".tr(),
            icon: _icon(Icons.checklist_rounded, Icons.checklist_outlined),
            onTap: () => pushRoute(context, BankSetupPage()),
          ),
        ],
        if (hasKey == true) ...[
          if (links.isEmpty) _text("ps-bank-none-yet".tr()),
          for (final l in links) ...[
            SettingsHeader(title: l["bank"]),
            for (final a in l["accounts"])
              SettingsContainer(
                title: a["name"] == "" ? l["bank"] : a["name"],
                description: accountText(a),
                icon: _icon(Icons.fact_check_rounded, Icons.fact_check_outlined),
                onTap: a["checked"] == null ? null : () => openBankCheck(context, a),
                afterWidget: IconButton(
                  tooltip: "ps-bank-change-account".tr(),
                  icon: Icon(_icon(Icons.edit_rounded, Icons.edit_outlined)),
                  onPressed: () => changeWallet(l, a),
                ),
              ),
            SettingsContainer(
              title: (bankExpired(l, now) ? "ps-bank-ended" : "ps-bank-again").tr(namedArgs: {"bank": l["bank"]}),
              description: bankExpired(l, now) || l["until"] == null
                  ? "ps-bank-again-tap".tr()
                  : "ps-bank-until".tr(namedArgs: {"day": day.format(DateTime.parse(l["until"]).toLocal())}),
              icon: _icon(Icons.login_rounded, Icons.login_outlined),
              onTap: () => _try(() => startBankLogin(l["bank"], l["country"], l["max"])),
            ),
            SettingsContainer(
              title: "ps-bank-disconnect".tr(namedArgs: {"bank": l["bank"]}),
              icon: _icon(Icons.link_off_rounded, Icons.link_off_outlined),
              onTap: () => ask("ps-bank-disconnect".tr(namedArgs: {"bank": l["bank"]}), "ps-bank-disconnect-desc".tr(),
                  "ps-bank-disconnect-yes".tr(), () => removeBankLink(l)),
            ),
          ],
          if (bankData()["pending"] != null) BankPaste(),
          SettingsHeader(title: "ps-bank-more".tr()),
          if (links.isNotEmpty)
            ValueListenableBuilder<bool>(
              valueListenable: bankBusy,
              builder: (_, busy, __) => SettingsContainer(
                title: (busy ? "ps-bank-checking" : "ps-bank-check-now").tr(),
                description: "ps-bank-check-desc".tr(),
                icon: _icon(Icons.sync_rounded, Icons.sync_outlined),
                onTap: busy ? null : check,
              ),
            ),
          SettingsContainer(
            title: (links.isEmpty ? "ps-bank-add-first" : "ps-bank-add").tr(),
            description: "ps-bank-add-desc".tr(),
            icon: _icon(Icons.add_circle_rounded, Icons.add_circle_outline),
            onTap: () => pushRoute(context, BankSetupPage(more: true)),
          ),
          SettingsContainer(
            title: "ps-bank-setup".tr(),
            description: "ps-bank-setup-again".tr(),
            icon: _icon(Icons.checklist_rounded, Icons.checklist_outlined),
            onTap: () => pushRoute(context, BankSetupPage()),
          ),
          SettingsContainer(
            title: "ps-bank-remove-key".tr(),
            description: "ps-bank-remove-key-desc".tr(),
            icon: _icon(Icons.key_off_rounded, Icons.key_off_outlined),
            onTap: () => ask("ps-bank-remove-key".tr(), "ps-bank-remove-key-ask".tr(), "ps-bank-remove-yes".tr(), () async {
              for (final l in bankLinks()) await removeBankLink(l);
              await removeBankKey();
            }),
          ),
        ],
        SizedBox(height: 50),
      ],
    );
  }
}

/// For when the browser doesn't come back to the app by itself.
class BankPaste extends StatelessWidget {
  const BankPaste({super.key});
  @override
  Widget build(BuildContext context) => SettingsContainer(
        title: "ps-bank-paste".tr(),
        description: "ps-bank-paste-desc".tr(),
        icon: _icon(Icons.content_paste_go_rounded, Icons.content_paste_go_outlined),
        onTap: () async {
          final text = await readClipboard(showSnackbar: false);
          if (context.mounted) await finishBankLogin(context, text ?? "", pasted: true);
        },
      );
}

/// The whole guide, or with [more] only what another bank needs: link it at Enable Banking, then log in from here.
class BankSetupPage extends StatefulWidget {
  const BankSetupPage({this.more = false, super.key});
  final bool more;
  @override
  State<BankSetupPage> createState() => _BankSetupPageState();
}

class _BankSetupPageState extends State<BankSetupPage> {
  bool hasKey = false;
  bool busy = false;
  Map<String, dynamic>? app; // as Enable Banking has it, once asked

  @override
  void initState() {
    super.initState();
    bankChanged.addListener(load);
    load();
  }

  @override
  void dispose() {
    bankChanged.removeListener(load);
    super.dispose();
  }

  Future load() async {
    final key = await pocketSafeChannel.invokeMethod<bool>("bankKeyHas") == true;
    if (mounted) setState(() => hasKey = key);
  }

  Future run(Future Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    await _try(action);
    if (mounted) setState(() => busy = false);
  }

  Future importKey() => run(() async {
        final file = (await FilePicker.platform.pickFiles(type: FileType.any))?.files.single;
        if (file?.path == null) return;
        String text = "";
        try {
          // a key is about 3 KB: anything bigger is another file
          if (file!.size < 50000) text = utf8.decode(await File(file.path!).readAsBytes(), allowMalformed: true);
        } finally {
          await FilePicker.platform.clearTemporaryFiles(); // the picker's own copy of the key
        }
        final id = bankAppId(file.name) ?? await askId();
        if (id == null) return;
        final a = await saveBankKey(text, id);
        if (mounted) setState(() => app = a);
        bankSay("ps-bank-key-ok".tr(), icon: Icons.check_circle_rounded);
      });

  /// The file was renamed: its name was the application's id.
  Future<String?> askId() async {
    final text = TextEditingController();
    final String? typed = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text("ps-bank-id".tr()),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text("ps-bank-id-desc".tr()),
          TextField(controller: text, autofocus: true, decoration: InputDecoration(hintText: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: Text("cancel".tr())),
          FilledButton(onPressed: () => Navigator.pop(c, text.text), child: Text("ps-bank-continue".tr())),
        ],
      ),
    );
    if (typed == null) return null;
    final id = bankAppId(typed);
    if (id == null) bankSay("ps-bank-id-bad".tr(), icon: Icons.error_outline_rounded);
    return id;
  }

  Widget copyRow(String label, String value) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsetsDirectional.only(top: 8),
      child: Tappable(
        color: scheme.secondaryContainer,
        borderRadius: 12,
        onTap: () => copyToClipboard(value),
        child: Padding(
          padding: const EdgeInsetsDirectional.only(start: 14, end: 12, top: 10, bottom: 10),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                TextFont(text: label, fontSize: 13, textColor: scheme.onSecondaryContainer),
                TextFont(text: value, fontSize: 15, fontWeight: FontWeight.bold, maxLines: 5, textColor: scheme.onSecondaryContainer),
              ]),
            ),
            SizedBox(width: 10),
            Icon(_icon(Icons.copy_rounded, Icons.copy_outlined), size: 20, color: scheme.onSecondaryContainer, semanticLabel: "ps-bank-copy".tr()),
          ]),
        ),
      ),
    );
  }

  Widget small(String text) => Padding(
        padding: const EdgeInsetsDirectional.only(top: 8),
        child: TextFont(text: text, fontSize: 13, maxLines: 12),
      );

  @override
  Widget build(BuildContext context) {
    final urls = [for (final u in (app?["redirect_urls"] ?? []) as List) "$u".replaceFirst(RegExp(r"/$"), "")];
    final steps = <Widget Function(int)>[
      if (!widget.more) ...[
        (n) => guideStep(n, "ps-bank-s-account".tr(), button: "ps-bank-open-site".tr(), onTap: () => openUrl("https://enablebanking.com/sign-in/")),
        (n) => guideStep(n, "ps-bank-s-new".tr(), button: "ps-bank-open-apps".tr(), onTap: () => openUrl(_site)),
        (n) => guideStep(n, "ps-bank-s-form".tr(), children: [
              for (final (label, value) in bankFormFields) copyRow(label, value),
              small("ps-bank-s-email".tr()),
            ]),
        (n) => guideStep(n, "ps-bank-s-register".tr()),
      ],
      (n) => guideStep(n, (widget.more ? "ps-bank-s-link-more" : "ps-bank-s-link").tr(),
          button: "ps-bank-open-apps".tr(), onTap: () => openUrl(_site), children: [small("ps-bank-own".tr())]),
      if (!widget.more)
        (n) => guideStep(n, "ps-bank-s-key".tr(),
            button: hasKey ? null : "ps-bank-pick-key".tr(), onTap: busy ? null : importKey, children: [
              small((hasKey ? "ps-bank-key-here" : "ps-bank-s-key-safe").tr()),
              if (hasKey)
                TextButton(
                  onPressed: busy ? null : () => run(() async {
                        final a = await bankApp();
                        if (mounted) setState(() => app = a);
                      }),
                  child: Text("ps-bank-test".tr()),
                ),
              if (app != null) ...[
                small((app!["active"] == true ? "ps-bank-active" : "ps-bank-inactive").tr()),
                if (!urls.contains(bankReturnPage)) ...[
                  small("ps-bank-address-missing".tr()),
                  copyRow("Allowed redirect URLs (one per line)", bankReturnPage),
                ],
              ],
            ]),
      (n) => guideStep(n, "ps-bank-s-login".tr(),
          button: "ps-bank-choose".tr(), onTap: !hasKey ? null : () => pushRoute(context, BankPickPage())),
    ];
    return PageFramework(
      title: (widget.more ? "ps-bank-add" : "ps-bank-setup").tr(),
      dragDownToDismiss: true,
      horizontalPaddingConstrained: true,
      listWidgets: [
        if (!widget.more) _text("ps-bank-setup-intro".tr()),
        for (final (i, s) in steps.indexed) s(i + 1),
        if (hasKey && bankData()["pending"] != null) BankPaste(),
        if (!widget.more) ...[
          SettingsHeader(title: "ps-bank-know".tr()),
          _text("ps-bank-know-text".tr()),
          SettingsContainer(
            title: "ps-bank-terms".tr(),
            icon: _icon(Icons.open_in_new_rounded, Icons.open_in_new_outlined),
            onTap: () => openUrl("https://enablebanking.com/terms/"),
          ),
        ],
        SizedBox(height: 50),
      ],
    );
  }
}

class BankPickPage extends StatefulWidget {
  const BankPickPage({super.key});
  @override
  State<BankPickPage> createState() => _BankPickPageState();
}

class _BankPickPageState extends State<BankPickPage> {
  String country = "PT";
  String search = "";
  List<Map<String, dynamic>>? banks;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future load() async {
    final asked = country;
    setState(() => banks = null);
    List<Map<String, dynamic>> found = [];
    await _try(() async => found = await bankList(asked));
    if (mounted && asked == country) setState(() => banks = found);
  }

  Future choose(Map b) async {
    if (busy) return;
    busy = true;
    await _try(() => startBankLogin(b["name"], b["country"], b["maximum_consent_validity"]));
    busy = false;
  }

  @override
  Widget build(BuildContext context) {
    final countries = {"PT", for (final c in (bankData()["countries"] ?? []) as List) "$c"}.toList()..sort();
    final shown = [for (final b in banks ?? []) if (psSearchNorm("${b["name"]}").contains(psSearchNorm(search.trim()))) b];
    return PageFramework(
      title: "ps-bank-choose".tr(),
      dragDownToDismiss: true,
      horizontalPaddingConstrained: true,
      listWidgets: [
        _text("ps-bank-pick-desc".tr()),
        Padding(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 18, vertical: 6),
          child: Row(children: [
            Expanded(
              child: TextInput(
                labelText: "ps-bank-search".tr(),
                icon: Icons.search_rounded,
                padding: EdgeInsetsDirectional.zero,
                onChanged: (t) => setState(() => search = t),
              ),
            ),
            if (countries.length > 1) ...[
              SizedBox(width: 12),
              DropdownButton<String>(
                value: country,
                items: [for (final c in countries) DropdownMenuItem(value: c, child: Text(c))],
                onChanged: (c) {
                  country = c!;
                  load();
                },
              ),
            ],
          ]),
        ),
        if (banks == null) Padding(padding: const EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())),
        if (banks != null && shown.isEmpty) _text("ps-bank-not-listed".tr()),
        for (final b in shown)
          SettingsContainer(
            key: ValueKey(b["name"]),
            title: b["name"],
            icon: _icon(Icons.account_balance_rounded, Icons.account_balance_outlined),
            onTap: () => choose(b),
          ),
        SizedBox(height: 50),
      ],
    );
  }
}
