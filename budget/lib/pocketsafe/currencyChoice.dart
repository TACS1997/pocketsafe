// PocketSafe: Settings → Accounts → Currencies shown: which currencies the currency pickers offer first.
import 'package:budget/functions.dart';
import 'package:budget/struct/currencyFunctions.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/settingsContainers.dart';
import 'package:budget/widgets/textInput.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// The chosen currencies, else the usual popular ones.
List<String> psQuickCurrencies() {
  final List<String> mine = List<String>.from(appStateSettings["psCurrencies"] ?? []);
  return mine.isEmpty ? popularCurrencies : mine;
}

class CurrencyChoiceSetting extends StatelessWidget {
  const CurrencyChoiceSetting({super.key});
  @override
  Widget build(BuildContext context) => SettingsContainerOpenPage(
        openPage: CurrencyChoicePage(),
        title: "ps-currencies".tr(),
        description: "ps-currencies-desc".tr(),
        icon: Icons.currency_exchange_rounded,
      );
}

class CurrencyChoicePage extends StatefulWidget {
  const CurrencyChoicePage({super.key});
  @override
  State<CurrencyChoicePage> createState() => _CurrencyChoicePageState();
}

class _CurrencyChoicePageState extends State<CurrencyChoicePage> {
  late final List<String> chosen = List<String>.from(appStateSettings["psCurrencies"] ?? []);
  String search = "";

  void toggle(String k) {
    setState(() => chosen.contains(k) ? chosen.remove(k) : chosen.add(k));
    updateSettings("psCurrencies", chosen, updateGlobalState: false);
  }

  @override
  Widget build(BuildContext context) {
    final String q = search.toLowerCase();
    final List<String> keys = currenciesJSON.keys
        .where((k) => q == "" || "$k ${currenciesJSON[k]["Currency"] ?? ""} ${currenciesJSON[k]["CountryName"] ?? ""}".toLowerCase().contains(q))
        .toList()
      // chosen first, so they're easy to untick
      ..sort((a, b) => (chosen.contains(a) ? 0 : 1).compareTo(chosen.contains(b) ? 0 : 1));
    return PageFramework(
      title: "ps-currencies".tr(),
      dragDownToDismiss: true,
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
            child: TextInput(
              labelText: "search-currencies-placeholder".tr(),
              icon: Icons.search_rounded,
              onChanged: (t) => setState(() => search = t),
              padding: EdgeInsetsDirectional.zero,
            ),
          ),
        ),
        SliverList(
          delegate: SliverChildBuilderDelegate(
            (context, i) {
              final String k = keys[i];
              return CheckboxListTile(
                value: chosen.contains(k),
                onChanged: (_) => toggle(k),
                title: Text("${currenciesJSON[k]["Code"] ?? k.toUpperCase()}  ${currenciesJSON[k]["Symbol"] ?? ""}"),
                subtitle: Text(currenciesJSON[k]["Currency"] ?? "", maxLines: 1, overflow: TextOverflow.ellipsis),
              );
            },
            childCount: keys.length,
          ),
        ),
      ],
    );
  }
}
