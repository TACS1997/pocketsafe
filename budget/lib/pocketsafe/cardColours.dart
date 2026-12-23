// PocketSafe: your own colour for cards. Keys: "wallet:<pk>", "budget:<pk>", "objective:<pk>", "home:<section>".
// Stored in the settings (psCardColours), so backups carry it.
import 'package:budget/colors.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/framework/popupFramework.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/selectColor.dart';
import 'package:budget/widgets/settingsContainers.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

Color? psCardColour(String key) {
  final String? hex = Map<String, dynamic>.from(appStateSettings["psCardColours"] ?? {})[key];
  return hex == null ? null : HexColor(hex);
}

Future setPsCardColour(String key, Color? c) {
  final m = Map<String, dynamic>.from(appStateSettings["psCardColours"] ?? {});
  c == null ? m.remove(key) : m[key] = toHexString(c);
  return updateSettings("psCardColours", m, updateGlobalState: true);
}

/// The colour of the Home block a card sits in.
class PsCardColour extends InheritedWidget {
  const PsCardColour({required this.colour, required super.child, super.key});
  final Color? colour;
  static Color? of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<PsCardColour>()?.colour;
  @override
  bool updateShouldNotify(PsCardColour old) => old.colour != colour;
}

/// Card background: its own colour, else its Home block's, else the theme's. Blended so text stays readable.
Color psCardBg(BuildContext context, {String? key}) {
  final Color base = getColor(context, "lightDarkAccentHeavyLight");
  final Color? c = (key == null ? null : psCardColour(key)) ?? PsCardColour.of(context);
  return c == null ? base : Color.alphaBlend(c.withOpacity(0.35), base);
}

Future pickCardColour(BuildContext context, String key) => openBottomSheet(
      context,
      PopupFramework(
        title: "ps-card-colour".tr(),
        child: Builder(builder: (sheetContext) {
          final ModalRoute? sheet = ModalRoute.of(sheetContext);
          return Column(children: [
            SelectColor(
              selectedColor: psCardColour(key),
              includeThemeColor: false,
              setSelectedColor: (Color? picked) {
                setPsCardColour(key, picked);
                // close this sheet once a colour is picked (else a tap on Save only closed the sheet);
                // the delay lets the custom-colour popup close itself first
                Future.delayed(Duration(milliseconds: 250), () {
                  if (sheet?.isCurrent == true) Navigator.pop(sheetContext);
                });
              },
            ),
            TextButton.icon(
              onPressed: () {
                setPsCardColour(key, null);
                Navigator.pop(context);
              },
              icon: Icon(Icons.format_color_reset_rounded),
              label: Text("ps-card-colour-default".tr()),
            ),
          ]);
        }),
      ),
    );

/// Home blocks with more than one card: each card can have its own colour (label keys).
const Map<String, List<String>> psHomeSubCards = {
  "allSpendingSummary": ["expense", "income"],
  "overdueUpcoming": ["upcoming", "overdue"],
  "creditDebts": ["lent", "borrowed"],
};

/// Colour for a Home block: asks which card first when the block has several.
Future pickHomeCardColour(BuildContext context, String section) async {
  final List<String>? cards = psHomeSubCards[section];
  if (cards == null) return pickCardColour(context, "home:" + section);
  final String? key = await openBottomSheet(
    context,
    PopupFramework(
      title: "ps-card-colour".tr(),
      child: Column(children: [
        for (final String k in ["", ...cards])
          ListTile(
            leading: Icon(Icons.circle,
                color: psCardColour(k == "" ? "home:" + section : "home:$section:$k") ?? Colors.grey.withOpacity(0.4)),
            title: Text(k == "" ? "ps-card-colour-all".tr() : k.tr()),
            onTap: () => Navigator.pop(context, k == "" ? "home:" + section : "home:$section:$k"),
          ),
      ]),
    ),
  );
  if (key != null && context.mounted) await pickCardColour(context, key);
}

/// "Card colour" row for edit pages.
class CardColourSetting extends StatefulWidget {
  const CardColourSetting({required this.storeKey, this.onChanged, super.key});
  final String storeKey;
  final VoidCallback? onChanged; // lets the page enable its Save button
  @override
  State<CardColourSetting> createState() => _CardColourSettingState();
}

class _CardColourSettingState extends State<CardColourSetting> {
  @override
  Widget build(BuildContext context) {
    final Color? c = psCardColour(widget.storeKey);
    return SettingsContainer(
      title: "ps-card-colour".tr(),
      description: c == null ? "ps-card-colour-default".tr() : null,
      icon: Icons.format_color_fill_rounded,
      afterWidget: c == null
          ? null
          : Container(width: 26, height: 26, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
      onTap: () async {
        await pickCardColour(context, widget.storeKey);
        if (mounted) setState(() {});
        widget.onChanged?.call();
      },
    );
  }
}
