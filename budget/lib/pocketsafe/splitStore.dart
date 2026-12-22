import 'package:budget/pocketsafe/splitModel.dart';
import 'package:budget/struct/settings.dart';

class SplitPerson {
  SplitPerson(this.id, this.name);
  final String id;
  String name;
  Map<String, dynamic> toJson() => {"id": id, "name": name};
}

class SplitGroup {
  SplitGroup(this.id, this.name, this.members);
  final String id;
  String name;
  List<String> members; // person ids; "me" is always in
  Map<String, dynamic> toJson() => {"id": id, "name": name, "members": members};
}

/// Everything for "Friends & splits", kept in the app settings (key psSplit) so Cashew's backups carry it.
class SplitData {
  List<SplitPerson> people = [];
  List<SplitGroup> groups = [];
  List<SplitEntry> entries = [];
  List<Settlement> settlements = [];

  static SplitData load() {
    final d = SplitData();
    final Map j = appStateSettings["psSplit"] ?? {};
    d.people = [for (final p in (j["people"] ?? [])) SplitPerson(p["id"], p["name"])];
    d.groups = [for (final g in (j["groups"] ?? [])) SplitGroup(g["id"], g["name"], List<String>.from(g["members"] ?? []))];
    d.entries = [for (final e in (j["entries"] ?? [])) SplitEntry.fromJson(e)];
    d.settlements = [for (final s in (j["settlements"] ?? [])) Settlement.fromJson(s)];
    return d;
  }

  Future save() => updateSettings(
        "psSplit",
        {
          "people": people.map((p) => p.toJson()).toList(),
          "groups": groups.map((g) => g.toJson()).toList(),
          "entries": entries.map((e) => e.toJson()).toList(),
          "settlements": settlements.map((s) => s.toJson()).toList(),
        },
        updateGlobalState: false,
      );

  String name(String id) => id == me ? "" : (people.where((p) => p.id == id).firstOrNull?.name ?? "?");
  static String newId() => DateTime.now().microsecondsSinceEpoch.toString();
}
