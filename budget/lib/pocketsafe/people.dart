// PocketSafe: People you share with, split bills with or lend to.
// Settings: psPeople = [{id, name, email, emoji, colour, notes}], psLoanPerson = {objectivePk: personId},
// psShareMembers = {shareId: [emails other than me]} (cache so cards can show who a thing is shared with).
import 'package:budget/database/tables.dart' show Objective;
import 'package:budget/pocketsafe/features.dart' show psOn;
import 'package:budget/pocketsafe/settle.dart' show PersonPage, PersonBalanceText;
import 'package:budget/colors.dart';
import 'package:budget/pocketsafe/sharing.dart' show shareIdFor;
import 'package:budget/pocketsafe/splitPage.dart' show askText;
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/framework/popupFramework.dart';
import 'package:budget/functions.dart' show pushRoute;
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/slidingSelectorIncomeExpense.dart';
import 'package:budget/widgets/openPopup.dart';
import 'package:budget/widgets/selectColor.dart';
import 'package:budget/widgets/settingsContainers.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

class Person {
  Person({required this.id, required this.name, this.email, this.emoji, this.colour, this.notes, this.entity = false});
  final String id;
  String name;
  String? email, emoji, colour, notes;
  /// PocketSafe: an entity (bank, lender, shop) for loans, kept with my people but never in sharing or splits.
  bool entity;

  factory Person.fromJson(Map j) => Person(
      id: j["id"], name: j["name"] ?? "", email: j["email"], emoji: j["emoji"], colour: j["colour"], notes: j["notes"], entity: j["entity"] == true);
  Map<String, dynamic> toJson() =>
      {"id": id, "name": name, "email": email, "emoji": emoji, "colour": colour, "notes": notes, if (entity) "entity": true};
}

List<Person> people() => [for (final j in (appStateSettings["psPeople"] ?? []) as List) Person.fromJson(j)]
  ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
/// Only people (no entities): for sharing, splits and "Shared with".
List<Person> persons() => people().where((p) => !p.entity).toList();
List<Person> entities() => people().where((p) => p.entity).toList();
List<Person> psEntities() => entities(); // for widgets with an `entities` field
Future savePeople(List<Person> l) =>
    updateSettings("psPeople", [for (final p in l) p.toJson()], updateGlobalState: true);
Future savePerson(Person p) => savePeople([...people().where((x) => x.id != p.id), p]);

Person? personById(String? id) => people().where((p) => p.id == id).firstOrNull;
Person? personByEmail(String? email) =>
    email == null ? null : people().where((p) => p.email?.toLowerCase() == email.toLowerCase()).firstOrNull;
Person? personByName(String? name) =>
    name == null ? null : persons().where((p) => p.name.trim().toLowerCase() == name.trim().toLowerCase()).firstOrNull;
/// Nickname if the email is one of my people, else the email.
String personLabel(String email) => personByEmail(email)?.name ?? email;

Person? loanPerson(String objectivePk) =>
    personById(Map<String, dynamic>.from(appStateSettings["psLoanPerson"] ?? {})[objectivePk]);
Future setLoanPerson(String objectivePk, String? personId) {
  final m = Map<String, dynamic>.from(appStateSettings["psLoanPerson"] ?? {});
  personId == null ? m.remove(objectivePk) : m[objectivePk] = personId;
  return updateSettings("psLoanPerson", m, updateGlobalState: true);
}

Map<String, List<String>> shareMembers() => {
      for (final e in Map<String, dynamic>.from(appStateSettings["psShareMembers"] ?? {}).entries)
        e.key: List<String>.from(e.value)
    };
Future saveShareMembers(String shareId, List<String>? others) {
  final m = shareMembers();
  others == null ? m.remove(shareId) : m[shareId] = others;
  return updateSettings("psShareMembers", m, updateGlobalState: true);
}

/// Round avatar: the person's emoji (or initial) on their colour.
class PersonAvatar extends StatelessWidget {
  const PersonAvatar({super.key, this.person, this.label, this.size = 40});
  final Person? person;
  final String? label; // used when there's no person (e.g. an email that isn't one of my people)
  final double size;
  @override
  Widget build(BuildContext context) {
    final String text = person?.emoji?.isNotEmpty == true
        ? person!.emoji!
        : ((person?.name ?? label ?? "?").trim().characters.firstOrNull ?? "?").toUpperCase();
    final Color bg = person?.colour != null
        ? HexColor(person!.colour)
        : Theme.of(context).colorScheme.secondaryContainer;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
      child: Text(text,
          style: TextStyle(
              fontSize: size * 0.5,
              fontWeight: FontWeight.bold,
              color: Theme.of(context).colorScheme.onSecondaryContainer)),
    );
  }
}

/// Badge for a card: the person it's shared with (their emoji/initial), a people icon if shared with
/// more than one, or for a loan the person it's linked to. Nothing otherwise.
class SharedBadge extends StatelessWidget {
  const SharedBadge({super.key, required this.type, required this.pk, this.size = 26});
  final String type, pk; // type: wallet | goal | loan | budget
  final double size;
  @override
  Widget build(BuildContext context) {
    final String? shareId = shareIdFor(pk, type);
    if (shareId != null) {
      final List<String> others = shareMembers()[shareId] ?? [];
      if (others.length == 1) return PersonAvatar(person: personByEmail(others.first), label: others.first, size: size);
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: Theme.of(context).colorScheme.secondaryContainer, shape: BoxShape.circle),
        child: Icon(Icons.people_rounded, size: size * 0.62, color: Theme.of(context).colorScheme.onSecondaryContainer),
      );
    }
    final Person? p = type == "loan" ? loanPerson(pk) : null;
    return p == null ? SizedBox.shrink() : PersonAvatar(person: p, size: size);
  }
}

/// Pick one of my people (or make a new one). [needEmail]: for sharing, asks for a Gmail if the person has none.
/// [entity]: pick (or make) an entity instead, for a loan from a bank or lender.
Future<Person?> pickPerson(BuildContext context, {bool needEmail = true, bool entity = false}) async {
  if (entity) needEmail = false;
  Person? picked;
  bool makeNew = false;
  await openBottomSheet(
    context,
    PopupFramework(
      title: (entity ? "ps-entity-pick" : "ps-people-pick").tr(),
      child: Column(children: [
        for (final p in entity ? entities() : persons())
          Material(
            type: MaterialType.transparency, // else the popup's background hides the tap ripple
            child: ListTile(
              leading: PersonAvatar(person: p, size: 36),
              title: Text(p.name),
              subtitle: p.email == null ? null : Text(p.email!),
              onTap: () {
                picked = p;
                Navigator.pop(context);
              },
            ),
          ),
        SettingsContainer(
          title: (entity ? "ps-entity-new" : "ps-people-new").tr(),
          icon: entity ? Icons.add_business_rounded : Icons.person_add_rounded,
          onTap: () {
            makeNew = true;
            Navigator.pop(context);
          },
        ),
      ]),
    ),
  );
  if (makeNew) picked = await pushRoute(context, EditPersonPage(needEmail: needEmail, entity: entity));
  if (picked != null && needEmail && (picked!.email ?? "").isEmpty) {
    final String? e = await askText(context, "ps-share-email".tr());
    if (e == null || !e.contains("@")) return null;
    picked!.email = e.trim().toLowerCase();
    await savePerson(picked!);
  }
  return picked;
}

class PeoplePage extends StatefulWidget {
  const PeoplePage({super.key});
  @override
  State<PeoplePage> createState() => _PeoplePageState();
}

class _PeoplePageState extends State<PeoplePage> {
  bool showEntities = false; // the two tabs, like All / Lent / Debt on the Debts page

  @override
  Widget build(BuildContext context) {
    return PageFramework(
      title: "ps-people".tr(),
      dragDownToDismiss: true,
      horizontalPaddingConstrained: true,
      actions: [
        IconButton(
          tooltip: (showEntities ? "ps-entity-new" : "ps-people-new").tr(),
          icon: Icon(showEntities ? Icons.add_business_rounded : Icons.person_add_rounded),
          onPressed: () async {
            await pushRoute(context, EditPersonPage(entity: showEntities));
            setState(() {});
          },
        ),
      ],
      listWidgets: [
        Padding(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 13, vertical: 8),
          child: SlidingSelectorIncomeExpense(
            useHorizontalPaddingConstrained: false,
            initialIndex: showEntities ? 1 : 0,
            options: ["ps-people", "ps-entities"],
            customPadding: EdgeInsetsDirectional.zero,
            onSelected: (i) => setState(() => showEntities = i == 2),
          ),
        ),
        PeopleList(entities: showEntities, onChanged: () => setState(() {})),
        if ((showEntities ? entities() : persons()).isEmpty)
          Padding(
            padding: const EdgeInsetsDirectional.all(18),
            child: TextFont(text: (showEntities ? "ps-entities-empty" : "ps-people-empty").tr(), fontSize: 15, maxLines: 5),
          ),
      ],
    );
  }
}

/// My people as rows; tap to edit. Used on the People page and the Sharing page.
class PeopleList extends StatelessWidget {
  const PeopleList({super.key, this.onChanged, this.entities = false});
  final VoidCallback? onChanged;
  final bool entities; // PocketSafe: the Entities section instead of people
  @override
  Widget build(BuildContext context) => Column(children: [
        for (final p in entities ? psEntities() : persons())
          ListTile(
            leading: PersonAvatar(person: p, size: 36),
            title: Text(p.name),
            subtitle: Text([p.email, p.notes].where((s) => (s ?? "").isNotEmpty).join(" · ")),
            trailing: psOn("settleUp") ? PersonBalanceText(person: p) : null,
            onTap: () async {
              await pushRoute(context, psOn("settleUp") ? PersonPage(person: p) : EditPersonPage(person: p));
              onChanged?.call();
            },
          ),
      ]);
}

/// Add or edit a person. Pops with the saved Person.
class EditPersonPage extends StatefulWidget {
  const EditPersonPage({super.key, this.person, this.needEmail = false, this.entity = false});
  final Person? person;
  final bool needEmail;
  final bool entity; // a new entity (an existing one keeps its own kind)
  @override
  State<EditPersonPage> createState() => _EditPersonPageState();
}

class _EditPersonPageState extends State<EditPersonPage> {
  late final name = TextEditingController(text: widget.person?.name);
  late final email = TextEditingController(text: widget.person?.email);
  late final emoji = TextEditingController(text: widget.person?.emoji);
  late final notes = TextEditingController(text: widget.person?.notes);
  late Color? colour = widget.person?.colour == null ? (widget.person == null ? psRandomColour(context) : null) : HexColor(widget.person!.colour);
  late final bool isEntity = widget.person?.entity ?? widget.entity;

  String? get error {
    if (name.text.trim().isEmpty) return "ps-people-need-name".tr();
    final e = email.text.trim();
    if ((widget.needEmail || e.isNotEmpty) && !e.contains("@")) return "ps-people-need-email".tr();
    return null;
  }

  Future save() async {
    final p = Person(
      id: widget.person?.id ?? Uuid().v4(),
      name: name.text.trim(),
      email: email.text.trim().isEmpty ? null : email.text.trim().toLowerCase(),
      emoji: emoji.text.trim().isEmpty ? null : emoji.text.trim().characters.first,
      colour: toHexString(colour),
      notes: notes.text.trim().isEmpty ? null : notes.text.trim(),
      entity: isEntity,
    );
    await savePerson(p);
    if (mounted) Navigator.pop(context, p);
  }

  Widget field(TextEditingController c, String label,
          {TextInputType? type, int maxLines = 1, TextCapitalization cap = TextCapitalization.none}) =>
      Padding(
        padding: const EdgeInsetsDirectional.symmetric(horizontal: 18, vertical: 6),
        child: TextField(
          controller: c,
          keyboardType: type,
          maxLines: maxLines,
          textCapitalization: cap,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(labelText: label),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final preview = Person(
        id: "", name: name.text, emoji: emoji.text.trim().isEmpty ? null : emoji.text.trim(), colour: toHexString(colour));
    return PageFramework(
      title: (isEntity
              ? (widget.person == null ? "ps-entity-new" : "ps-entity-edit")
              : (widget.person == null ? "ps-people-new" : "ps-people-edit"))
          .tr(),
      dragDownToDismiss: true,
      horizontalPaddingConstrained: true,
      actions: [
        if (widget.person != null)
          IconButton(
            tooltip: "delete".tr(),
            icon: Icon(Icons.delete_rounded),
            onPressed: () async {
              final r = await openPopup(context,
                  title: "ps-people-delete-q".tr(namedArgs: {"name": widget.person!.name}),
                  description: "ps-people-delete-desc".tr(),
                  icon: Icons.delete_rounded,
                  onSubmitLabel: "delete".tr(),
                  onSubmit: () => Navigator.pop(context, true),
                  onCancelLabel: "cancel".tr(),
                  onCancel: () => Navigator.pop(context, false));
              if (r != true) return;
              await savePeople(people().where((x) => x.id != widget.person!.id).toList());
              if (mounted) Navigator.pop(context);
            },
          ),
      ],
      listWidgets: [
        Center(child: Padding(padding: const EdgeInsets.all(12), child: PersonAvatar(person: preview, size: 72))),
        field(name, (isEntity ? "ps-entity-name" : "ps-people-nickname").tr(), cap: TextCapitalization.words),
        if (!isEntity) field(email, "ps-people-email".tr(), type: TextInputType.emailAddress),
        field(emoji, "ps-people-emoji".tr()),
        Padding(
          padding: const EdgeInsetsDirectional.symmetric(vertical: 8),
          child: SizedBox(
            height: 65,
            child: SelectColor(horizontalList: true, selectedColor: colour, setSelectedColor: (c) => setState(() => colour = c)),
          ),
        ),
        field(notes, "ps-people-notes".tr(), maxLines: 4, cap: TextCapitalization.sentences),
        Padding(
          padding: const EdgeInsetsDirectional.all(18),
          child: FilledButton(
            onPressed: error == null ? save : null,
            child: Text(error ?? "save".tr()),
          ),
        ),
      ],
    );
  }
}

/// A debt is a "loan" (a bank, the car) or a "debt" (to a person): chosen on its page (psLoanKind {pk: "loan"|"debt"});
/// not chosen, it's a debt when linked to one of my people.
bool psIsPersonDebt(String objectivePk) {
  final k = (appStateSettings["psLoanKind"] ?? {})[objectivePk];
  return k == null ? (loanPerson(objectivePk) != null && !loanPerson(objectivePk)!.entity) : k == "debt";
}

/// A loan can count down instead of up (psLoanCountdown {pk: true}, chosen on its page): the amount is what's left, and
/// the percentage and the bar start full and reach zero when it's paid.
bool psCountsDown(String objectivePk) => (appStateSettings["psLoanCountdown"] ?? {})[objectivePk] == true;

Future setPsCountsDown(String objectivePk, bool on) async {
  final m = Map<String, dynamic>.from(appStateSettings["psLoanCountdown"] ?? {});
  on ? m[objectivePk] = true : m.remove(objectivePk);
  await updateSettings("psLoanCountdown", m, updateGlobalState: true);
}

bool psShowTotal(Objective o) => !psCountsDown(o.objectivePk) && appStateSettings["showTotalSpentForObjective"] == true;

/// The part (0 to 1) shown for a goal or loan whose real progress is [done].
double psShownProgress(Objective o, double done) => psCountsDown(o.objectivePk) ? (1 - done).clamp(0.0, 1.0).toDouble() : done;

/// What a loan card says it is.
String psLoanLabel(Objective o) =>
    (o.income ? "lent" : psIsPersonDebt(o.objectivePk) ? "borrowed" : "loan").tr();

/// [kind] null: no type (lent money). A loan is with an entity, anything else with a person: a link of the other sort is dropped.
Future setPsLoanKind(String objectivePk, String? kind) async {
  final linked = loanPerson(objectivePk);
  if (linked != null && linked.entity != (kind == "loan")) await setLoanPerson(objectivePk, null);
  final m = Map<String, dynamic>.from(appStateSettings["psLoanKind"] ?? {});
  kind == null ? m.remove(objectivePk) : m[objectivePk] = kind;
  await updateSettings("psLoanKind", m, updateGlobalState: true);
}

/// Debt page row: Loan or Debt (which section of Debts it shows in).
/// [objectivePk] null: a debt being created; [onPick] gets the choice, saved once it has a pk.
/// A plain row (the choice under the title, tap to change), so it fits a phone's width.
class LoanKindSetting extends StatefulWidget {
  const LoanKindSetting({super.key, this.objectivePk, this.picked, this.onPick});
  final String? objectivePk;
  final String? picked; // while creating: the choice so far (this row goes away on the Lent tab)
  final ValueChanged<String>? onPick;
  @override
  State<LoanKindSetting> createState() => _LoanKindSettingState();
}

class _LoanKindSettingState extends State<LoanKindSetting> {
  late String kind = widget.picked != null
      ? widget.picked!
      : widget.objectivePk != null && psIsPersonDebt(widget.objectivePk!) ? "debt" : "loan";
  String label(String k) => (k == "debt" ? "ps-loan-kind-debt" : "ps-loan-kind-loan").tr();

  @override
  Widget build(BuildContext context) => SettingsContainer(
        title: "ps-loan-kind".tr(),
        description: label(kind),
        icon: Icons.account_balance_rounded,
        afterWidget: Icon(Icons.chevron_right_rounded),
        onTap: () async {
          String? picked;
          await openBottomSheet(
            context,
            PopupFramework(
              title: "ps-loan-kind-desc".tr(),
              child: Column(children: [
                for (final (k, icon) in [("loan", Icons.account_balance_rounded), ("debt", Icons.person_rounded)])
                  SettingsContainer(
                    title: label(k),
                    icon: icon,
                    afterWidget: k == kind ? Icon(Icons.check_rounded) : null,
                    onTap: () {
                      picked = k;
                      Navigator.pop(context);
                    },
                  ),
              ]),
            ),
          );
          if (picked == null || picked == kind) return;
          setState(() => kind = picked!);
          if (widget.objectivePk != null) await setPsLoanKind(widget.objectivePk!, picked!);
          widget.onPick?.call(picked!);
        },
      );
}

/// Loan page row: which of my people this loan is with (their emoji/colour then shows on the loan card).
class LoanPersonSetting extends StatefulWidget {
  const LoanPersonSetting({super.key, required this.objectivePk, this.entity = false});
  final String objectivePk;
  /// PocketSafe: a loan (from a bank, a lender) links to an entity instead of a person
  final bool entity;
  @override
  State<LoanPersonSetting> createState() => _LoanPersonSettingState();
}

class _LoanPersonSettingState extends State<LoanPersonSetting> {
  @override
  Widget build(BuildContext context) {
    final p = loanPerson(widget.objectivePk);
    return SettingsContainer(
      title: (widget.entity ? "ps-entity-loan" : "ps-people-loan").tr(),
      description: p?.name ?? (widget.entity ? "ps-entity-loan-none" : "ps-people-loan-none").tr(),
      icon: widget.entity ? Icons.business_rounded : Icons.person_rounded,
      afterWidget: p == null
          ? null
          : IconButton(
              tooltip: "ps-people-loan-clear".tr(),
              icon: Icon(Icons.close_rounded),
              onPressed: () async {
                await setLoanPerson(widget.objectivePk, null);
                setState(() {});
              },
            ),
      onTap: () async {
        final picked = await pickPerson(context, needEmail: false, entity: widget.entity);
        if (picked == null) return;
        await setLoanPerson(widget.objectivePk, picked.id);
        if (mounted) setState(() {});
      },
    );
  }
}

/// Quick picks from my people for the bill splitters.
class PeopleChips extends StatelessWidget {
  const PeopleChips({super.key, required this.onPicked});
  final void Function(Person) onPicked;
  @override
  Widget build(BuildContext context) {
    final list = persons(); // PocketSafe: no entities in the splitters
    if (list.isEmpty) return SizedBox.shrink();
    return Padding(
      padding: const EdgeInsetsDirectional.only(bottom: 10),
      child: Wrap(spacing: 8, runSpacing: 6, children: [
        for (final p in list)
          ActionChip(avatar: PersonAvatar(person: p, size: 24), label: Text(p.name), onPressed: () => onPicked(p)),
      ]),
    );
  }
}
