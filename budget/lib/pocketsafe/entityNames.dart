// PocketSafe: Cashew's "titles" (Entidades) — codes are never saved, a new name is only saved if you say so, and
// a name like one you already have ("Loja Exemplo Lisboa" / "Loja Exemplo") asks first whether it is the same one.
import 'package:budget/database/tables.dart';
import 'package:budget/pages/addTransactionPage.dart' show addAssociatedTitles;
import 'package:budget/pocketsafe/caughtInfo.dart' show caughtKey;
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

String _plain(String s) => s.toLowerCase()
    .replaceAll(RegExp("[áàâã]"), "a").replaceAll(RegExp("[éê]"), "e").replaceAll("í", "i")
    .replaceAll(RegExp("[óôõ]"), "o").replaceAll("ú", "u").replaceAll("ç", "c")
    .replaceAll(RegExp(r"[^a-z0-9 ]"), " ").replaceAll(RegExp(r"\s+"), " ").trim();

/// A bank code rather than a name: "TRANSF.009900001234567890123 2W000000001", "2W00000000012345678", "123456789".
bool psLooksLikeCode(String name) {
  final t = name.trim();
  if (RegExp(r"^(TRANSF|TRF)\b[.\s]*\d{5}", caseSensitive: false).hasMatch(t)) return true;
  if (RegExp(r"\d{8,}").hasMatch(t)) return true;
  final alnum = t.replaceAll(RegExp(r"[^\p{L}\d]", unicode: true), "");
  final digits = alnum.replaceAll(RegExp(r"\D"), "").length;
  return alnum.isNotEmpty && digits * 2 > alnum.length;
}

/// An existing name that is probably the same as [name]: the shorter one is how the longer one starts, word for
/// word ("Loja Exemplo" / "Loja Exemplo Lisboa"), with at least one real word; null when none, or the same name.
String? psSimilarName(String name, Iterable<String> existing) {
  final a = _plain(name).split(" ").where((w) => w.isNotEmpty).toList();
  if (a.isEmpty) return null;
  for (final e in existing) {
    final b = _plain(e).split(" ").where((w) => w.isNotEmpty).toList();
    if (b.isEmpty || _plain(e) == _plain(name)) continue;
    final (small, big) = a.length <= b.length ? (a, b) : (b, a);
    final starts = List.generate(small.length, (i) => small[i] == big[i]).every((x) => x);
    if (starts && small.any((w) => w.length >= 3 && !RegExp(r"^\d+$").hasMatch(w))) return e;
  }
  return null;
}

Future<bool> _ask(BuildContext context, String title, String body) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text("ps-no".tr())),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text("ps-yes".tr())),
        ],
      ),
    ) ==
    true;

/// Called when a transaction is saved, before it is written: returns the name it should get (an existing entity's
/// when you say it is the same one), saving the entity only if it exists already or you say yes.
Future<String> psEntityOnSave(BuildContext context, String name, TransactionCategory category) async {
  name = name.trim();
  if (appStateSettings["autoAddAssociatedTitles"] != true || psLooksLikeCode(name)) return name;
  final aliases = Map<String, dynamic>.from(appStateSettings["psEntityAliases"] ?? {});
  final String? alias = aliases[caughtKey(name)];
  if (alias != null) {
    await addAssociatedTitles(alias, category);
    return alias;
  }
  final names = (await database.getAllAssociatedTitles()).map((t) => t.title.trim()).toList();
  if (names.any((n) => _plain(n) == _plain(name))) {
    await addAssociatedTitles(name, category); // already one: Cashew moves it to the top
    return name;
  }
  final similar = psSimilarName(name, names);
  if (similar != null && context.mounted &&
      await _ask(context, "ps-entity-same".tr(), "ps-entity-same-desc".tr(namedArgs: {"name": name, "other": similar}))) {
    aliases[caughtKey(name)] = similar;
    await updateSettings("psEntityAliases", aliases, updateGlobalState: false);
    await addAssociatedTitles(similar, category);
    return similar;
  }
  if (context.mounted && await _ask(context, "ps-entity-save".tr(), "ps-entity-save-desc".tr(namedArgs: {"name": name})))
    await addAssociatedTitles(name, category);
  return name;
}

/// Entities page: lists the saved ones that are codes and deletes them once you confirm.
Future psDeleteCodeEntities(BuildContext context) async {
  final codes = (await database.getAllAssociatedTitles()).where((t) => psLooksLikeCode(t.title)).toList();
  if (!context.mounted) return;
  final bool go = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text("ps-entity-codes".tr()),
          content: codes.isEmpty
              ? Text("ps-entity-codes-none".tr())
              : SizedBox(
                  width: double.maxFinite,
                  child: ListView(shrinkWrap: true, children: [
                    Text("ps-entity-codes-desc".tr(namedArgs: {"n": codes.length.toString()})),
                    SizedBox(height: 8),
                    for (final t in codes) Text("• " + t.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ]),
                ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(codes.isEmpty ? "ok".tr() : "cancel".tr())),
            if (codes.isNotEmpty) FilledButton(onPressed: () => Navigator.pop(c, true), child: Text("delete".tr())),
          ],
        ),
      ) ==
      true;
  if (!go) return;
  // One at a time, re-read each time: deleting shifts the others' order.
  for (final pk in codes.map((t) => t.associatedTitlePk)) {
    final t = (await database.getAllAssociatedTitles()).where((x) => x.associatedTitlePk == pk).firstOrNull;
    if (t != null) await database.deleteAssociatedTitle(t.associatedTitlePk, t.order);
  }
}
