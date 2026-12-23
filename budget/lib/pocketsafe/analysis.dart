import 'dart:math' as math;
// PocketSafe: pure maths for the charts and reports (no database, so it can be tested).
import 'package:budget/pocketsafe/insightsLogic.dart' show Line;

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

/// Net worth at the end of each of the last [months] months (oldest first), from every paid line.
List<(DateTime, double)> netWorthByMonth(Iterable<Line> paid, DateTime now, {int months = 12}) {
  final sorted = paid.toList()..sort((a, b) => a.date.compareTo(b.date));
  final out = <(DateTime, double)>[];
  for (int i = months - 1; i >= 0; i--) {
    final end = DateTime(now.year, now.month - i + 1, 1);
    double total = 0;
    for (final l in sorted) {
      if (!l.date.isBefore(end)) break;
      total += l.amount;
    }
    out.add((DateTime(now.year, now.month - i, 1), total));
  }
  return out;
}

/// Money spent each day of [month] (expenses as positive numbers).
Map<int, double> dailySpend(Iterable<Line> spending, DateTime month) {
  final m = <int, double>{};
  for (final l in spending) {
    if (l.amount >= 0 || l.date.year != month.year || l.date.month != month.month) continue;
    m[l.date.day] = (m[l.date.day] ?? 0) - l.amount;
  }
  return m;
}

/// No-spend days this month so far and the current streak (days in a row up to today without spending).
(int, int) noSpendDays(Map<int, double> daily, DateTime today) {
  int count = 0, streak = 0;
  for (int d = 1; d <= today.day; d++) {
    if ((daily[d] ?? 0) == 0) {
      count++;
      streak++;
    } else {
      streak = 0;
    }
  }
  return (count, streak);
}

/// YNAB's "age of money": average days between earning and spending over the last [last] outflows,
/// spending the oldest income first. Null when there's not enough history.
double? ageOfMoney(Iterable<Line> paid, {int last = 10}) {
  final sorted = paid.where((l) => l.amount != 0).toList()..sort((a, b) => a.date.compareTo(b.date));
  final incomes = <List<dynamic>>[]; // [date, amount left]
  final ages = <double>[];
  for (final l in sorted) {
    if (l.amount > 0) {
      incomes.add([l.date, l.amount]);
      continue;
    }
    double need = -l.amount, weighted = 0, used = 0;
    while (need > 0.004 && incomes.isNotEmpty) {
      final take = need < incomes.first[1] ? need : incomes.first[1] as double;
      weighted += take * _day(l.date).difference(_day(incomes.first[0] as DateTime)).inDays;
      used += take;
      need -= take;
      incomes.first[1] = (incomes.first[1] as double) - take;
      if ((incomes.first[1] as double) <= 0.004) incomes.removeAt(0);
    }
    if (used > 0) ages.add(weighted / used);
  }
  if (ages.length < 3) return null;
  final recent = ages.sublist(ages.length > last ? ages.length - last : 0);
  return recent.fold(0.0, (a, b) => a + b) / recent.length;
}

class Total {
  Total(this.name, this.amount, this.count);
  final String name;
  double amount; // positive
  int count;
}

/// Spending per title (shop), biggest first.
List<Total> perShop(Iterable<Line> spending) {
  final m = <String, Total>{};
  for (final l in spending) {
    if (l.amount >= 0) continue;
    final k = l.title.trim().toLowerCase();
    (m[k] ??= Total(l.title.trim(), 0, 0))
      ..amount -= l.amount
      ..count += 1;
  }
  return m.values.toList()..sort((a, b) => b.amount.compareTo(a.amount));
}

/// Spending (or income) per category, biggest first.
List<Total> perCategory(Iterable<Line> lines, {bool income = false}) {
  final m = <String, Total>{};
  for (final l in lines) {
    if (income ? l.amount <= 0 : l.amount >= 0) continue;
    final k = l.category ?? "?";
    (m[k] ??= Total(k, 0, 0))
      ..amount += l.amount.abs()
      ..count += 1;
  }
  return m.values.toList()..sort((a, b) => b.amount.compareTo(a.amount));
}

class Report {
  Report(this.income, this.spent, this.categories, this.shops, this.prevSpent);
  final double income, spent, prevSpent;
  final List<Total> categories, shops;
  double get saved => income - spent;
}

/// A period's report, compared with the period before it.
Report report(Iterable<Line> spending, DateTime from, DateTime to, DateTime prevFrom) {
  bool inP(Line l, DateTime a, DateTime b) => !l.date.isBefore(a) && l.date.isBefore(b);
  final now = spending.where((l) => inP(l, from, to)).toList();
  final prev = spending.where((l) => inP(l, prevFrom, from));
  double sum(Iterable<Line> ls, bool inc) => ls.where((l) => inc ? l.amount > 0 : l.amount < 0).fold(0.0, (a, l) => a + l.amount.abs());
  return Report(sum(now, true), sum(now, false), perCategory(now), perShop(now), sum(prev, false));
}

/// How much to put aside each month to reach [target] (already [saved]) by [end].
/// Whole months left until [end] (at least 1), the same count the goal card shows.
int monthsUntil(DateTime end, DateTime now) {
  final m = (end.year - now.year) * 12 + end.month - now.month + (end.day >= now.day ? 0 : -1);
  return m < 1 ? 1 : m;
}

double? perMonthNeeded(double target, double saved, DateTime end, DateTime now) {
  final left = target - saved;
  if (left <= 0 || !end.isAfter(now)) return null;
  return left / monthsUntil(end, now);
}

// ---------- Debt payoff ----------

/// Monthly payment that clears [balance] in [months] at [ratePct] a year (standard loan formula), rounded up to cents.
double paymentToClear(double balance, double ratePct, int months) {
  final n = months < 1 ? 1 : months;
  final r = ratePct / 100 / 12;
  final p = r <= 0 ? balance / n : balance * r / (1 - math.pow(1 + r, -n));
  return (p * 100).ceil() / 100;
}

class Debt {
  Debt(this.name, this.balance, this.ratePct, this.minPay);
  final String name;
  final double balance, ratePct, minPay;
}

class PayoffPlan {
  PayoffPlan(this.months, this.interest, this.remaining, this.order, [this.perDebt = const []]);
  final int? months; // null: payments don't cover the interest
  final double interest;
  final List<double> remaining; // total left at the end of each month
  final List<String> order; // the order debts are paid off
  final List<List<double>> perDebt; // per debt (same order as given): left at the end of each month
}

/// Month by month: every debt gets its payment; the [extra] plus the payments of debts already paid go to the
/// target: smallest balance first (snowball) or highest interest first (avalanche).
PayoffPlan payoff(List<Debt> debts, double extra, {bool avalanche = false}) {
  final bal = [for (final d in debts) d.balance];
  final order = <String>[];
  double interest = 0;
  final remaining = <double>[];
  final perDebt = [for (final _ in debts) <double>[]];
  for (int m = 1; m <= 600; m++) {
    if (bal.every((b) => b <= 0.005)) return PayoffPlan(m - 1, interest, remaining, order, perDebt);
    double pool = extra;
    for (int i = 0; i < debts.length; i++) {
      if (bal[i] <= 0.005) {
        pool += debts[i].minPay; // paid off: its payment keeps going to the others
        continue;
      }
      final it = bal[i] * debts[i].ratePct / 100 / 12;
      interest += it;
      bal[i] += it;
      final pay = debts[i].minPay < bal[i] ? debts[i].minPay : bal[i];
      bal[i] -= pay;
      pool += debts[i].minPay - pay;
    }
    while (pool > 0.005) {
      final open = [for (int i = 0; i < debts.length; i++) if (bal[i] > 0.005) i];
      if (open.isEmpty) break;
      open.sort((a, b) => avalanche ? debts[b].ratePct.compareTo(debts[a].ratePct) : bal[a].compareTo(bal[b]));
      final t = open.first;
      final pay = pool < bal[t] ? pool : bal[t];
      bal[t] -= pay;
      pool -= pay;
    }
    for (int i = 0; i < debts.length; i++) if (bal[i] <= 0.005 && !order.contains(debts[i].name)) order.add(debts[i].name);
    remaining.add(bal.fold(0.0, (a, b) => a + (b > 0 ? b : 0)));
    for (int i = 0; i < debts.length; i++) perDebt[i].add(bal[i] > 0.005 ? bal[i] : 0);
    if (m > 3 && remaining[m - 1] >= remaining[0] && remaining[m - 1] > 0.005) break; // never shrinking
  }
  return PayoffPlan(bal.every((b) => b <= 0.005) ? remaining.length : null, interest, remaining, order, perDebt);
}
