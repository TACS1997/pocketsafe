// PocketSafe: "category first" when adding: after the category, a payee list where the names already used in
// that category come first (most used first), then the rest. Switch: psOn("categoryFirst").
import 'package:budget/database/tables.dart';
import 'package:budget/pocketsafe/psData.dart';
import 'package:budget/widgets/framework/popupFramework.dart';
import 'package:budget/widgets/textInput.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// Pure: (names used in [categoryPk], other names), each most used first; same name in any case = one entry.
(List<String>, List<String>) rankPayees(Iterable<(String, String)> namesAndCategories, String categoryPk) {
  final inCat = <String, int>{}, other = <String, int>{}, spelling = <String, String>{};
  for (final (raw, cat) in namesAndCategories) {
    final name = raw.trim();
    if (name.isEmpty) continue;
    final k = name.toLowerCase();
    spelling.putIfAbsent(k, () => name);
    final m = cat == categoryPk ? inCat : other;
    m[k] = (m[k] ?? 0) + 1;
  }
  List<String> sorted(Map<String, int> m) =>
      (m.keys.toList()..sort((a, b) => m[b]!.compareTo(m[a]!))).map((k) => spelling[k]!).toList();
  return (sorted(inCat), sorted(Map.of(other)..removeWhere((k, _) => inCat.containsKey(k))));
}

/// Bottom sheet: pick a payee or type a new one. Returns the name ("" = none), or null when closed.
class PayeePicker extends StatefulWidget {
  const PayeePicker({required this.categoryPk, this.initial = "", super.key});
  final String categoryPk;
  final String initial;
  @override
  State<PayeePicker> createState() => _PayeePickerState();
}

class _PayeePickerState extends State<PayeePicker> {
  late String text = widget.initial;
  List<String> inCat = [], other = [];

  @override
  void initState() {
    super.initState();
    psData().then((d) {
      final r = rankPayees([
        for (final t in d.all)
          if (t.categoryFk != "0" && t.objectiveLoanFk == null) (t.name, t.categoryFk)
      ], widget.categoryPk);
      if (mounted) setState(() {
        inCat = r.$1;
        other = r.$2;
      });
    });
  }

  void done(String name) => Navigator.pop(context, name.trim());

  @override
  Widget build(BuildContext context) {
    final q = text.trim().toLowerCase();
    bool match(String n) => q.isEmpty || n.toLowerCase().contains(q);
    final a = inCat.where(match).take(25).toList();
    final b = other.where(match).take(q.isEmpty ? 10 : 25).toList();
    Widget row(String n) => ListTile(dense: true, title: Text(n), onTap: () => done(n));
    Widget header(String key) => Padding(
          padding: const EdgeInsetsDirectional.only(start: 4, top: 10, bottom: 2),
          child: TextFont(text: key.tr(), fontSize: 13, fontWeight: FontWeight.bold),
        );
    return PopupFramework(
      title: "ps-payee".tr(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextInput(
          labelText: "ps-payee-type".tr(),
          icon: Icons.storefront_rounded,
          padding: EdgeInsetsDirectional.zero,
          initialValue: widget.initial,
          autoFocus: false, // the list first; the keyboard opens when the box is tapped
          onChanged: (v) => setState(() => text = v),
          onEditingComplete: () => done(text),
        ),
        SizedBox(height: 8),
        FilledButton(
          onPressed: () => done(text),
          child: Text(text.trim().isEmpty ? "ps-payee-none".tr() : "ps-payee-use".tr(namedArgs: {"name": text.trim()})),
        ),
        if (a.isNotEmpty) ...[header("ps-payee-in-cat"), for (final n in a) row(n)],
        if (b.isNotEmpty) ...[if (a.isNotEmpty) header("ps-payee-other") else SizedBox(height: 8), for (final n in b) row(n)],
      ]),
    );
  }
}
