// PocketSafe: one page with all the fields for creating or editing something (like the add-transaction page),
// instead of a row of popups one after the other. psForm(...) returns the values, or null when left without saving.
import 'package:budget/pocketsafe/analysisPages.dart' show psMoney;
import 'package:budget/pocketsafe/splitPage.dart' show askAmount;
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/functions.dart' show pushRoute;
import 'package:budget/widgets/selectAmount.dart' show removeTrailingZeroes;
import 'package:budget/widgets/settingsContainers.dart';
import 'package:budget/widgets/textInput.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

enum _Kind { header, text, money, number, date, pick, choice, color }

class PsField {
  PsField._(this.kind, this.key, this.label,
      {this.initial, this.icon, this.required = false, this.suffix, this.first, this.last, this.pick, this.options, this.showIf, this.initialLabel, this.colors});
  final _Kind kind;
  final String key, label; // label: already translated
  final dynamic initial;
  final String? initialLabel, suffix;
  final IconData? icon;
  final bool required;
  final DateTime? first, last;
  final Future<(Object?, String)?> Function(BuildContext context)? pick;
  final List<(Object, String)>? options;
  final bool Function(Map<String, dynamic> values)? showIf;
  final List<Color>? colors;

  /// A colour from [colors]; the value is the colour as an int (Color.value).
  PsField.color(String key, String label, {required List<Color> colors, int? initial})
      : this._(_Kind.color, key, label, colors: colors, initial: initial ?? colors.first.value);

  /// A section title, e.g. "If" / "Then".
  PsField.header(String label, {bool Function(Map<String, dynamic>)? showIf}) : this._(_Kind.header, "", label, showIf: showIf);
  PsField.text(String key, String label, {String? initial, IconData? icon, bool required = false, bool Function(Map<String, dynamic>)? showIf})
      : this._(_Kind.text, key, label, initial: initial, icon: icon, required: required, showIf: showIf);
  PsField.money(String key, String label, {double? initial, IconData? icon, bool required = false, bool Function(Map<String, dynamic>)? showIf})
      : this._(_Kind.money, key, label, initial: initial, icon: icon, required: required, showIf: showIf);

  /// A plain number (percent, months, rate); [suffix] is shown after it.
  PsField.number(String key, String label, {double? initial, String? suffix, IconData? icon, bool required = false, bool Function(Map<String, dynamic>)? showIf})
      : this._(_Kind.number, key, label, initial: initial, suffix: suffix, icon: icon, required: required, showIf: showIf);
  PsField.date(String key, String label, {DateTime? initial, required DateTime first, required DateTime last, IconData? icon, bool required = false, bool Function(Map<String, dynamic>)? showIf})
      : this._(_Kind.date, key, label, initial: initial, first: first, last: last, icon: icon, required: required, showIf: showIf);

  /// Opens [pick] (an existing picker); it returns (value, text shown) or null when cancelled.
  PsField.pick(String key, String label, {required Future<(Object?, String)?> Function(BuildContext) pick, Object? initial, String? initialLabel, IconData? icon, bool required = false, bool Function(Map<String, dynamic>)? showIf})
      : this._(_Kind.pick, key, label, pick: pick, initial: initial, initialLabel: initialLabel, icon: icon, required: required, showIf: showIf);

  /// One of a few choices, as chips.
  PsField.choice(String key, String label, {required List<(Object, String)> options, Object? initial, IconData? icon, bool Function(Map<String, dynamic>)? showIf})
      : this._(_Kind.choice, key, label, options: options, initial: initial ?? options.first.$1, icon: icon, showIf: showIf);
}

Future<Map<String, dynamic>?> psForm(BuildContext context,
    {required String title, required List<PsField> fields, String? saveLabel, VoidCallback? onDelete}) async {
  final r = await pushRoute(context, _PsFormPage(title, fields, saveLabel, onDelete));
  return r is Map<String, dynamic> ? r : null;
}

class _PsFormPage extends StatefulWidget {
  const _PsFormPage(this.title, this.fields, this.saveLabel, this.onDelete);
  final String title;
  final List<PsField> fields;
  final String? saveLabel;
  final VoidCallback? onDelete;
  @override
  State<_PsFormPage> createState() => _PsFormPageState();
}

class _PsFormPageState extends State<_PsFormPage> {
  late final Map<String, dynamic> values = {for (final f in widget.fields) if (f.kind != _Kind.header) f.key: f.initial};
  late final Map<String, String> labels = {for (final f in widget.fields) if (f.initialLabel != null) f.key: f.initialLabel!};

  bool shown(PsField f) => f.showIf == null || f.showIf!(values);
  bool get ready => widget.fields.every((f) {
        if (!f.required || !shown(f)) return true;
        final v = values[f.key];
        return v != null && !(v is String && v.trim().isEmpty);
      });

  String? valueText(PsField f) {
    final v = values[f.key];
    if (f.kind == _Kind.pick) return labels[f.key]; // a pick can have a text for "none" (e.g. "Any account")
    if (v == null) return null;
    switch (f.kind) {
      case _Kind.money:
        return psMoney(context, (v as num).toDouble(), mask: false);
      case _Kind.number:
        return removeTrailingZeroes((v as num).toString()) + (f.suffix ?? "");
      case _Kind.date:
        return DateFormat.yMMMMd(context.locale.toString()).format(v as DateTime);
      case _Kind.pick:
        return labels[f.key];
      default:
        return null;
    }
  }

  Future tap(PsField f) async {
    switch (f.kind) {
      case _Kind.money:
      case _Kind.number:
        final a = await askAmount(context, f.label,
            initial: ((values[f.key] ?? 0) as num).toDouble(), money: f.kind == _Kind.money, suffix: f.suffix ?? "");
        if (a != null) setState(() => values[f.key] = a);
      case _Kind.date:
        final d = await showDatePicker(
            context: context, initialDate: (values[f.key] as DateTime?) ?? DateTime.now(), firstDate: f.first!, lastDate: f.last!);
        if (d != null) setState(() => values[f.key] = d);
      case _Kind.pick:
        final p = await f.pick!(context);
        if (p != null) {
          setState(() {
            values[f.key] = p.$1;
            labels[f.key] = p.$2;
          });
        }
      default:
    }
  }

  Widget field(PsField f) {
    switch (f.kind) {
      case _Kind.header:
        return SettingsHeader(title: f.label);
      case _Kind.text:
        return Padding(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 16, vertical: 6),
          child: TextInput(
            labelText: f.label,
            icon: f.icon,
            padding: EdgeInsetsDirectional.zero,
            initialValue: f.initial,
            onChanged: (t) => setState(() => values[f.key] = t),
          ),
        );
      case _Kind.color:
        return Padding(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 18, vertical: 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextFont(text: f.label, fontSize: 16, fontWeight: FontWeight.bold, maxLines: 2),
            SizedBox(height: 8),
            Wrap(spacing: 10, runSpacing: 10, children: [
              for (final c in f.colors!)
                Semantics(
                  button: true,
                  selected: values[f.key] == c.value,
                  child: InkWell(
                    customBorder: CircleBorder(),
                    onTap: () => setState(() => values[f.key] = c.value),
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: c,
                        shape: BoxShape.circle,
                        border: values[f.key] == c.value ? Border.all(color: Theme.of(context).colorScheme.onSurface, width: 3) : null,
                      ),
                      child: values[f.key] == c.value ? Icon(Icons.check_rounded, size: 20, color: Colors.white) : null,
                    ),
                  ),
                ),
            ]),
          ]),
        );
      case _Kind.choice:
        return Padding(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 18, vertical: 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextFont(text: f.label, fontSize: 16, fontWeight: FontWeight.bold, maxLines: 2),
            SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final (v, l) in f.options!)
                ChoiceChip(label: Text(l), selected: values[f.key] == v, onSelected: (_) => setState(() => values[f.key] = v)),
            ]),
          ]),
        );
      default:
        final t = valueText(f);
        return SettingsContainer(
          title: f.label,
          description: t ?? "ps-form-choose".tr(),
          icon: f.icon ?? Icons.edit_rounded,
          onTap: () => tap(f),
          afterWidget: Icon(Icons.chevron_right_rounded),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return PageFramework(
      title: widget.title,
      dragDownToDismiss: true,
      horizontalPaddingConstrained: true,
      actions: [
        if (widget.onDelete != null)
          IconButton(
            icon: Icon(Icons.delete_outline_rounded),
            tooltip: "delete".tr(),
            onPressed: () {
              widget.onDelete!();
              Navigator.pop(context);
            },
          ),
      ],
      listWidgets: [
        SizedBox(height: 8),
        for (final f in widget.fields)
          if (shown(f)) field(f),
        Padding(
          padding: const EdgeInsetsDirectional.all(18),
          child: FilledButton(
            onPressed: ready ? () => Navigator.pop(context, Map<String, dynamic>.from(values)) : null,
            child: Padding(padding: const EdgeInsets.all(12), child: Text(widget.saveLabel ?? "ps-form-save".tr())),
          ),
        ),
      ],
    );
  }
}
