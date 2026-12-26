import 'dart:math' as math;
// PocketSafe: pure maths behind Insights (no database, so it can be tested).

/// One line, reduced to what Insights needs. [amount]: negative = money out.
class Line {
  Line(this.title, this.amount, this.date, {this.category, this.wallet = "", this.paid = true, this.repeatDays});
  final String title;
  final double amount;
  final DateTime date;
  final String? category, wallet;
  final bool paid;
  final int? repeatDays; // repeating unpaid lines: days between payments (30 = monthly), else null
}

DateTime monthEnd(DateTime d) => DateTime(d.year, d.month + 1, 1).subtract(Duration(milliseconds: 1));

DateTime _addRepeat(DateTime d, int days) =>
    days == 30 ? DateTime(d.year, d.month + 1, d.day) : days == 365 ? DateTime(d.year + 1, d.month, d.day) : d.add(Duration(days: days));

/// A scheduled payment the account can't cover: which, on what day, and how much is missing.
class Uncovered {
  Uncovered(this.line, this.day, this.missing);
  final Line line;
  final DateTime day;
  final double missing;
}

/// Goes through the [unpaid] lines day by day until [until] and stops at the first payment that leaves less than zero.
/// Overdue ones count today; income of the same day comes first.
Uncovered? firstUncovered(double balance, Iterable<Line> unpaid, DateTime now, DateTime until) {
  final today = DateTime(now.year, now.month, now.day);
  final due = <(DateTime, Line)>[];
  for (final l in unpaid) {
    DateTime d = l.date;
    for (int i = 0; i < 400 && !d.isAfter(until); i++) {
      final day = DateTime(d.year, d.month, d.day);
      due.add((day.isBefore(today) ? today : day, l));
      if (l.repeatDays == null || l.repeatDays! <= 0) break;
      d = _addRepeat(d, l.repeatDays!);
    }
  }
  due.sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : b.$2.amount.compareTo(a.$2.amount));
  double left = balance;
  for (final (day, l) in due) {
    left += l.amount;
    if (l.amount < 0 && left < -0.004) return Uncovered(l, day, -left); // less than half a cent is rounding
  }
  return null;
}

/// Balance at the end of [now]'s month: today's balance plus the unpaid scheduled lines until then
/// (overdue ones included; repeating ones counted every time they fall in the month).
double forecast(double balance, Iterable<Line> unpaid, DateTime now, {DateTime? until}) {
  final DateTime end = until ?? monthEnd(now);
  double out = balance;
  for (final l in unpaid) {
    DateTime d = l.date;
    for (int i = 0; i < 400 && !d.isAfter(end); i++) {
      out += l.amount;
      if (l.repeatDays == null || l.repeatDays! <= 0) break;
      d = _addRepeat(d, l.repeatDays!);
    }
  }
  return out;
}

class Change {
  Change(this.category, this.now, this.before);
  final String category;
  final double now, before; // money spent (positive)
  double get pct => before == 0 ? 100 : (now - before) / before * 100;
}

/// Spending per category in [a] vs [b] (expenses only), biggest changes first; tiny amounts are left out.
List<Change> categoryChanges(Iterable<Line> a, Iterable<Line> b, {double minAmount = 10}) {
  Map<String, double> spent(Iterable<Line> ls) {
    final m = <String, double>{};
    for (final l in ls) if (l.amount < 0 && l.category != null) m[l.category!] = (m[l.category!] ?? 0) - l.amount;
    return m;
  }
  final sa = spent(a), sb = spent(b);
  final out = [
    for (final c in {...sa.keys, ...sb.keys})
      if ((sa[c] ?? 0) >= minAmount || (sb[c] ?? 0) >= minAmount) Change(c, sa[c] ?? 0, sb[c] ?? 0)
  ];
  out.sort((x, y) => (y.now - y.before).abs().compareTo((x.now - x.before).abs()));
  return out;
}

/// Same title and value paid in at least 3 different recent months, the last one in the past 45 days:
/// probably a subscription. [known]: titles (lower case) already set as repeating.
List<Line> findSubscriptions(Iterable<Line> paid, DateTime now, Set<String> known) {
  final groups = <String, List<Line>>{};
  for (final l in paid) {
    if (l.amount >= 0 || l.title.trim().isEmpty) continue;
    groups.putIfAbsent("${l.title.trim().toLowerCase()}|${l.amount.toStringAsFixed(2)}", () => []).add(l);
  }
  final out = <Line>[];
  for (final g in groups.values) {
    if (known.contains(g.first.title.trim().toLowerCase())) continue;
    g.sort((x, y) => x.date.compareTo(y.date));
    final months = g.map((l) => l.date.year * 12 + l.date.month).toSet();
    final int last = g.last.date.year * 12 + g.last.date.month;
    final bool recent3 = months.contains(last) && months.contains(last - 1) && months.contains(last - 2);
    if (recent3 && now.difference(g.last.date).inDays <= 45) out.add(g.last);
  }
  return out;
}

/// Budget rollover: what's carried into this period, given each past period's spending (oldest first).
/// Unspent money adds up; overspending is taken off.
double rolloverCarry(double amount, List<double> spentPerPastPeriod) =>
    spentPerPastPeriod.fold(0.0, (carry, spent) => carry + amount - spent);

/// The last moment before the next payday ([payday] 0 = the month's last day).
DateTime beforePayday(int payday, DateTime now) {
  if (payday <= 0) return monthEnd(now);
  // payday 29-31 falls on the month's last day in shorter months
  DateTime dayIn(int year, int month) => DateTime(year, month, math.min(payday, DateTime(year, month + 1, 0).day));
  final thisMonth = dayIn(now.year, now.month);
  final next = now.day < thisMonth.day ? thisMonth : dayIn(now.year, now.month + 1);
  return next.subtract(Duration(milliseconds: 1));
}
