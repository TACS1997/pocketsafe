import 'package:budget/pocketsafe/splitModel.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final d = DateTime(2026, 12, 22);
  test("splits always add up to the total", () {
    expect(splitAmounts(1000, [me, "ana", "rui"], "equal", {}), {me: 334, "ana": 333, "rui": 333});
    expect(splitAmounts(1000, [me, "ana"], "percent", {me: 70, "ana": 30}), {me: 700, "ana": 300});
    expect(splitAmounts(1001, [me, "ana"], "shares", {me: 1, "ana": 1}), {me: 501, "ana": 500});
    expect(splitAmounts(1000, [me, "ana"], "exact", {me: 250, "ana": 750}), {me: 250, "ana": 750});
  });

  test("balances with a person and settling up", () {
    final entries = [
      SplitEntry(id: "1", date: d, title: "Jantar", paidBy: me, shares: {me: 1500, "ana": 1500}),
      SplitEntry(id: "2", date: d, title: "Cinema", paidBy: "ana", shares: {me: 700, "ana": 700}),
    ];
    expect(balanceWith("ana", entries, []), 800); // Ana owes me 15 − 7
    final paid = [Settlement(id: "s", date: d, from: "ana", to: me, cents: 800)];
    expect(balanceWith("ana", entries, paid), 0);
    expect(netBalances(entries, paid).values.every((v) => v == 0), isTrue);
  });

  test("simplify: fewest payments", () {
    // Ana paid 30 for 3 (me, Ana, Rui): Rui and I owe 10 each; Rui paid 9 for me and him: I owe Rui 4.50
    final entries = [
      SplitEntry(id: "1", date: d, title: "Casa", paidBy: "ana", shares: {me: 1000, "ana": 1000, "rui": 1000}),
      SplitEntry(id: "2", date: d, title: "Café", paidBy: "rui", shares: {me: 450, "rui": 450}),
    ];
    final net = netBalances(entries, []);
    expect(net, {"ana": 2000, me: -1450, "rui": -550});
    final pay = simplify(net);
    expect(pay.length, 2);
    expect(pay.fold<int>(0, (a, p) => a + p.cents), 2000);
    expect(pay.every((p) => p.to == "ana"), isTrue);
  });
}
