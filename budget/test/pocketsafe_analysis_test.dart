import 'package:budget/pocketsafe/analysis.dart';
import 'package:budget/pocketsafe/autoFeatures.dart' show isUnusual, isPriceRise, roundUpCents;
import 'package:budget/pocketsafe/insightsLogic.dart' show Line, beforePayday;
import 'package:budget/pocketsafe/settle.dart' show settleParts;
import 'package:budget/pocketsafe/irs.dart' show irsDeduction, irsEstimate;
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 23);
  test("net worth adds up by month end", () {
    final nw = netWorthByMonth([
      Line("salary", 1000, DateTime(2026, 11, 1)),
      Line("rent", -400, DateTime(2026, 11, 5)),
      Line("food", -100, DateTime(2026, 12, 2)),
    ], now, months: 2);
    expect(nw.map((e) => e.$2).toList(), [600, 500]);
  });
  test("no-spend days and streak", () {
    final d = dailySpend([Line("a", -5, DateTime(2026, 12, 2)), Line("b", -5, DateTime(2026, 12, 20))], now);
    expect(noSpendDays(d, now), (21, 3));
  });
  test("age of money spends the oldest income first", () {
    final a = ageOfMoney([
      Line("in", 100, DateTime(2026, 12, 1)),
      Line("x", -50, DateTime(2026, 12, 11)),
      Line("y", -25, DateTime(2026, 12, 21)),
      Line("z", -25, DateTime(2026, 12, 31)),
    ]);
    expect(a, closeTo(20, 0.01)); // 10, 20, 30 days
  });
  test("per month needed for a goal", () {
    expect(perMonthNeeded(1200, 200, DateTime(2027, 10, 23), now), 100);
    expect(perMonthNeeded(100, 200, DateTime(2027, 1, 1), now), null);
  });
  test("avalanche pays less interest than snowball", () {
    final debts = [Debt("card", 1000, 20, 50), Debt("car", 3000, 5, 100)];
    final s = payoff(debts, 100), a = payoff(debts, 100, avalanche: true);
    expect(s.months, isNotNull);
    expect(a.interest, lessThanOrEqualTo(s.interest));
    expect(s.order.first, "card"); // smallest first
  });
  test("payments below interest never finish", () => expect(payoff([Debt("x", 10000, 30, 10)], 0).months, null));
  test("unusual: 150% and €20 over the average", () {
    expect(isUnusual(200, [100, 100, 100]), true);
    expect(isUnusual(140, [100, 100, 100]), false);
    expect(isUnusual(25, [10, 10, 10]), false); // over 150% but only €15 more
  });
  test("price rise needs steady earlier charges", () {
    expect(isPriceRise(13.99, [11.99, 11.99]), true);
    expect(isPriceRise(11.99, [11.99, 11.99]), false);
    expect(isPriceRise(20, [5, 12]), false);
  });
  test("round-up cents", () {
    expect(roundUpCents(-3.40), 60);
    expect(roundUpCents(-5), 0);
  });
  test("settle up cancels the overlap, the rest moves", () {
    expect(settleParts(50, 20), (20, 30));
    expect(settleParts(10, 40), (10, -30));
  });
  test("IRS deduction is capped", () {
    expect(irsDeduction("saude", 2000), 300);
    expect(irsDeduction("saude", 10000), 1000);
    expect(irsDeduction("educacao", 1000), 300);
    expect(irsDeduction("habitacao", 1000), 150);
    expect(irsDeduction("habitacao", 10000), 900);
    expect(irsDeduction("lares", 10000), 403.75);
    // restaurants: €113 with 13% VAT → €13 VAT → 15% back
    expect(irsDeduction("ivaRestauracao", 113), closeTo(1.95, 0.001));
    // passes: all of the 6% VAT back
    expect(irsDeduction("ivaPasses", 106), closeTo(6, 0.001));
    // the VAT sectors share one €250 cap; the main ones keep their own
    expect(irsEstimate({"ivaAuto": 100000, "ivaGinasio": 100000, "saude": 2000}), 250 + 300);
  });
  test("payday: the day before the next one", () {
    expect(beforePayday(25, DateTime(2026, 12, 23)).day, 24);
    expect(beforePayday(10, DateTime(2026, 12, 23)), DateTime(2027, 1, 10).subtract(Duration(milliseconds: 1)));
    // payday 31: in February it is the 28th, so "before payday" ends on the 27th
    expect(beforePayday(31, DateTime(2027, 2, 5)), DateTime(2027, 2, 28).subtract(Duration(milliseconds: 1)));
    expect(beforePayday(31, DateTime(2027, 1, 31)), DateTime(2027, 2, 28).subtract(Duration(milliseconds: 1)));
    expect(beforePayday(0, DateTime(2026, 12, 23)).day, 31);
  });
  test("pay off by a date", () {
    expect(paymentToClear(1200, 0, 12), 100);
    // €10,000 at 6% over 60 months: the usual €193.33 a month (rounded up)
    expect(paymentToClear(10000, 6, 60), 193.33);
    expect(monthsUntil(DateTime(2027, 12, 23), DateTime(2026, 12, 23)), 12);
    expect(monthsUntil(DateTime(2027, 12, 22), DateTime(2026, 12, 23)), 11);
    expect(monthsUntil(DateTime(2026, 12, 24), DateTime(2026, 12, 23)), 1);
  });
}
