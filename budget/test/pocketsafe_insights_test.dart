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
