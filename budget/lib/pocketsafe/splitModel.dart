/// PocketSafe "Friends & splits" (Splitwise-like). Plain data, stored as JSON in the app settings (which Cashew's
/// backups include). "me" is the phone's owner; other ids are people.
const String me = "me";

class SplitEntry {
  SplitEntry({required this.id, required this.date, required this.title, required this.paidBy, required this.shares, this.groupId, this.categoryPk});
  final String id, title, paidBy;
  final DateTime date;
  final Map<String, int> shares; // who consumed how much, cents; adds up to the total
  final String? groupId, categoryPk;
  int get total => shares.values.fold(0, (a, b) => a + b);

  Map<String, dynamic> toJson() => {
        "id": id, "date": date.toIso8601String(), "title": title, "paidBy": paidBy, "shares": shares,
        if (groupId != null) "groupId": groupId, if (categoryPk != null) "categoryPk": categoryPk,
      };
  static SplitEntry fromJson(Map j) => SplitEntry(
        id: j["id"], date: DateTime.parse(j["date"]), title: j["title"], paidBy: j["paidBy"],
        shares: Map<String, int>.from((j["shares"] as Map).map((k, v) => MapEntry(k as String, (v as num).toInt()))),
        groupId: j["groupId"], categoryPk: j["categoryPk"],
      );
}

/// A payment between two people that clears (part of) a balance.
class Settlement {
  Settlement({required this.id, required this.date, required this.from, required this.to, required this.cents, this.groupId});
  final String id, from, to;
  final DateTime date;
  final int cents;
  final String? groupId;
  Map<String, dynamic> toJson() => {"id": id, "date": date.toIso8601String(), "from": from, "to": to, "cents": cents, if (groupId != null) "groupId": groupId};
  static Settlement fromJson(Map j) => Settlement(
      id: j["id"], date: DateTime.parse(j["date"]), from: j["from"], to: j["to"], cents: (j["cents"] as num).toInt(), groupId: j["groupId"]);
}

/// Net position of everyone: > 0 = is owed money, < 0 = owes money. Sums to 0.
Map<String, int> netBalances(List<SplitEntry> entries, List<Settlement> settlements) {
  final net = <String, int>{};
  void add(String who, int c) => net[who] = (net[who] ?? 0) + c;
  for (final e in entries) {
    add(e.paidBy, e.total);
    e.shares.forEach((who, c) => add(who, -c));
  }
  for (final s in settlements) {
    add(s.from, s.cents);
    add(s.to, -s.cents);
  }
  return net;
}

/// What [person] and I owe each other, from entries where one of us paid for the other, and payments between us.
/// > 0 = they owe me; < 0 = I owe them.
int balanceWith(String person, List<SplitEntry> entries, List<Settlement> settlements) {
  int b = 0;
  for (final e in entries) {
    if (e.paidBy == me) b += e.shares[person] ?? 0;
    if (e.paidBy == person) b -= e.shares[me] ?? 0;
  }
  for (final s in settlements) {
    if (s.from == person && s.to == me) b -= s.cents;
    if (s.from == me && s.to == person) b += s.cents;
  }
  return b;
}

/// Split [totalCents] among [people]. mode: "equal" (values ignored), "exact" (cents), "percent", "shares".
/// Rounding leftovers go to the first people, so the shares always add up to the total.
Map<String, int> splitAmounts(int totalCents, List<String> people, String mode, Map<String, double> values) {
  if (people.isEmpty) return {};
  if (mode == "exact") return {for (final p in people) p: (values[p] ?? 0).round()};
  final weights = {
    for (final p in people) p: mode == "equal" ? 1.0 : (values[p] ?? 0).clamp(0, double.infinity).toDouble()
  };
  final double sum = weights.values.fold(0.0, (a, b) => a + b);
  if (sum <= 0) return {for (final p in people) p: 0};
  final out = {for (final p in people) p: (totalCents * weights[p]! / sum).floor()};
  int left = totalCents - out.values.fold(0, (a, b) => a + b);
  for (final p in people) {
    if (left <= 0) break;
    if (weights[p]! > 0) {
      out[p] = out[p]! + 1;
      left--;
    }
  }
  return out;
}

/// "Simplify debts": the fewest payments (greedy, largest first) that bring everyone to zero.
List<Settlement> simplify(Map<String, int> net) {
  final owes = net.entries.where((e) => e.value < 0).map((e) => [e.key, -e.value]).toList();
  final owed = net.entries.where((e) => e.value > 0).map((e) => [e.key, e.value]).toList();
  final out = <Settlement>[];
  while (owes.isNotEmpty && owed.isNotEmpty) {
    owes.sort((a, b) => (b[1] as int) - (a[1] as int));
    owed.sort((a, b) => (b[1] as int) - (a[1] as int));
    final int c = (owes[0][1] as int) < (owed[0][1] as int) ? owes[0][1] as int : owed[0][1] as int;
    out.add(Settlement(id: "", date: DateTime.now(), from: owes[0][0] as String, to: owed[0][0] as String, cents: c));
    owes[0][1] = (owes[0][1] as int) - c;
    owed[0][1] = (owed[0][1] as int) - c;
    owes.removeWhere((e) => e[1] == 0);
    owed.removeWhere((e) => e[1] == 0);
  }
  return out;
}
