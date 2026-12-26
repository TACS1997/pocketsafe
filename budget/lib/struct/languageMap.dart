import 'dart:convert';

import 'package:budget/struct/settings.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

String globalAppName = "PocketSafe";

Map<String, dynamic> languageNamesJSON = {};
loadLanguageNamesJSON() async {
  languageNamesJSON = await json
      .decode(await rootBundle.loadString('assets/static/language-names.json'));
}

// PocketSafe: only English and Portuguese (always Portugal Portuguese: pt.json holds the pt-PT texts).
Map<String, Locale> supportedLocales = {
  "en": Locale("en"),
  "pt": Locale("pt"),
};

/// A phone that had one of Cashew's other languages chosen goes back to the phone's own language, not to English.
/// Runs before EasyLocalization reads its saved choice ("locale" is that package's key).
Future dropRemovedLanguage(SharedPreferences prefs) async {
  final String? saved = prefs.getString("locale");
  if (saved != null && !supportedLocales.containsKey(saved.split("_").first)) await prefs.remove("locale");
}

// In Material App to debug:
// localeListResolutionCallback: (systemLocales, supportedLocales) {
//   print("LOCALE:" + context.locale.toString());
//   print("LOCALE:" + Platform.localeName);
//   return null;
// },

// The custom LocaleLoader only references the LangCode
// Within easy_localization, supported locale checks the codes properly to see if its supported
// ...LocaleExtension on Locale {
//      bool supports(Locale locale) {...
// For e.g. if system was fr_CA it would check the language code, since we support fr it is marked as supported!
// So it is safe to set useOnlyLangCode to false even when we only support language codes
// Since only the logic for RootBundleAssetLoader relies on useOnlyLangCode, no other functionality of easy_localization does!
class RootBundleAssetLoaderCustomLocaleLoader extends RootBundleAssetLoader {
  const RootBundleAssetLoaderCustomLocaleLoader();

  @override
  String getLocalePath(String basePath, Locale locale) {
    print("Initial Locale: " + locale.toString());
    print("App Settings Locale: " + appStateSettings["locale"]);
    // We only support the language code right now
    // This implements EasyLocalization( useOnlyLangCode: true ... )
    locale = Locale(locale.languageCode);

    print("Set Locale: " + locale.toString());

    return '$basePath/${locale.toStringWithSeparator(separator: "-")}.json';
  }
}

class InitializeLocalizations extends StatelessWidget {
  const InitializeLocalizations({required this.child, super.key});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return EasyLocalization(
      useOnlyLangCode: false,
      assetLoader: RootBundleAssetLoaderCustomLocaleLoader(),
      supportedLocales: supportedLocales.values.toList(),
      path: 'assets/translations/generated',
      useFallbackTranslations: true,
      fallbackLocale: supportedLocales.values.toList().first,
      child: child,
    );
  }
}

// Language names can be found in
// /budget/assets/static/language-names.json
