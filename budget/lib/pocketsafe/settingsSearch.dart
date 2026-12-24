// PocketSafe: search Settings. Every row of every area is built once off screen and its visible text read,
// so rows inside grouped widgets (Transactions, Budgets...) are found too; matching rows then show here,
// working as they do on their own page.
import 'package:budget/pocketsafe/areaExtras.dart' show psFeatureSwitch;
import 'package:budget/pocketsafe/features.dart';
import 'package:budget/widgets/noResults.dart';
import 'package:budget/widgets/settingsContainers.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

typedef PsSettingsArea = (String key, List<Widget> Function(BuildContext) rows);

/// Lower case without accents, so "notificacoes" finds "Notificações".
String psSearchNorm(String s) {
  const from = "áàâãäéèêëíìîïóòôõöúùûüçñ", to = "aaaaaeeeeiiiiooooouuuucn";
  final b = StringBuffer();
  for (final c in s.toLowerCase().split("")) {
    final i = from.indexOf(c);
    b.write(i < 0 ? c : to[i]);
  }
  return b.toString();
}

/// Visible text of an element and everything under it.
String _textUnder(Element e) {
  final b = StringBuffer();
  void visit(Element el) {
    final w = el.widget;
    if (w is RichText) b.write(" ${w.text.toPlainText()}");
    el.visitChildren(visit);
  }

  visit(e);
  return b.toString();
}

class SettingsSearchResults extends StatefulWidget {
  const SettingsSearchResults({required this.query, required this.areas, super.key});
  final String query;
  final List<PsSettingsArea> areas;
  @override
  State<SettingsSearchResults> createState() => _SettingsSearchResultsState();
}

class _SettingsSearchResultsState extends State<SettingsSearchResults> {
  // area index → row index → its text; null until the off-screen pass is read.
  List<List<String>>? index;
  late final List<List<GlobalKey>> keys;

  @override
  void initState() {
    super.initState();
    keys = [for (final _ in widget.areas) <GlobalKey>[]];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => index = [
            for (final area in keys) [for (final k in area) k.currentContext == null ? "" : psSearchNorm(_textUnder(k.currentContext as Element))]
          ]);
    });
  }

  Widget _keyed(int a, Widget row) {
    final k = GlobalKey();
    keys[a].add(k);
    return KeyedSubtree(key: k, child: row);
  }

  @override
  Widget build(BuildContext context) {
    if (index == null) {
      for (final k in keys) k.clear(); // a rebuild before the pass is read makes new keys
      // The off-screen pass: every row once, only to read its text.
      return Offstage(
        child: Column(children: [
          for (int a = 0; a < widget.areas.length; a++)
            for (final row in widget.areas[a].$2(context)) _keyed(a, row),
        ]),
      );
    }
    final q = psSearchNorm(widget.query.trim());
    final out = <Widget>[];
    for (int a = 0; a < widget.areas.length; a++) {
      final rows = widget.areas[a].$2(context);
      final hits = <Widget>[
        for (int i = 0; i < rows.length && i < index![a].length; i++)
          if (rows[i] is! SettingsHeader && index![a][i].contains(q)) rows[i],
      ];
      if (hits.isNotEmpty) out..add(SettingsHeader(title: "ps-area-${widget.areas[a].$1}".tr()))..addAll(hits);
    }
    final features = [
      for (final (key, icon) in psFeatureList)
        if (key != "partnerInTotals" && psSearchNorm("${"ps-f-$key".tr()} ${"ps-f-$key-desc".tr()}").contains(q)) psFeatureSwitch(key, icon),
    ];
    if (features.isNotEmpty) out..add(SettingsHeader(title: "ps-area-features".tr()))..addAll(features);
    if (out.isEmpty) out.add(Padding(padding: const EdgeInsetsDirectional.only(top: 20), child: NoResults(message: "ps-settings-search-none".tr())));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: out);
  }
}
