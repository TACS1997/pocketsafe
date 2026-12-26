import 'package:budget/pocketsafe/insightsLogic.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 10);
  test("forecast adds unpaid lines until month end, repeating ones each time", () {
    final unpaid = [
      Line("Rent", -500, DateTime(2026, 12, 15)),
      Line("Gym", -10, DateTime(2026, 12, 11), repeatDays: 7), // 11, 18, 25
      Line("Next year", -99, DateTime(2027, 1, 2)),
      Line("Overdue", -5, DateTime(2026, 12, 1)),
    ];
    expect(forecast(1000, unpaid, now), 1000 - 500 - 30 - 5);
  });
  test("first payment the money doesn't cover, day by day", () {
    final end = monthEnd(now);
    final rent = Line("Rent", -500, DateTime(2026, 12, 15));
    final gym = Line("Gym", -10, DateTime(2026, 12, 11), repeatDays: 7); // 11, 18, 25
    final late = Line("Overdue", -5, DateTime(2026, 12, 1));
    final next = Line("Next year", -9999, DateTime(2027, 1, 2));
    Line salary(int day) => Line("Salary", 1000, DateTime(2026, 12, day, 18));
    Uncovered? check(double balance, List<Line> l) => firstUncovered(balance, l, now, end);

    expect(check(535, [rent, gym, late, next]), null); // exactly enough
    final u = check(530, [rent, gym, late])!; // the last gym
    expect((u.line.title, u.day.day, u.missing), ("Gym", 25, 5));
    expect(check(0, [rent, salary(15)]), null); // the same day is in time
    expect(check(0, [rent, salary(16)])!.missing, 500);
    final o = check(0, [late])!; // overdue: due today
    expect((o.day, o.missing), (DateTime(2026, 12, 10), 5));
    expect(check(-20, [salary(20)]), null); // no payment, nothing to warn about
    expect(check(0.1 + 0.2 - 0.3, [Line("x", 0, now)]), null);
  });
  test("category changes, biggest first", () {
    final a = [Line("x", -60, now, category: "Food"), Line("y", -20, now, category: "Fuel")];
    final b = [Line("x", -30, now, category: "Food"), Line("y", -25, now, category: "Fuel"), Line("z", -2, now, category: "Tiny")];
    final c = categoryChanges(a, b);
    expect(c.map((x) => x.category).toList(), ["Food", "Fuel"]);
    expect(c.first.pct, 100);
  });
  test("subscription: 3 months in a row, recent, not already known", () {
    final ls = [
      for (final m in [9, 10, 11]) Line("Netflix ", -7.99, DateTime(2026, m, 5)),
      for (final m in [9, 11, 12]) Line("Café", -1.2, DateTime(2026, m, 3)),
      for (final m in [9, 10, 11]) Line("Spotify", -6.99, DateTime(2026, m, 1)),
    ];
    expect(findSubscriptions(ls, now, {"spotify"}).map((l) => l.title).toList(), ["Netflix "]);
  });
  test("rollover adds what's left and takes off overspending", () {
    expect(rolloverCarry(100, [80, 130]), -10);
    expect(rolloverCarry(100, []), 0);
  });
}
