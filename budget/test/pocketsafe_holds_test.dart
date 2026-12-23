import 'package:budget/pocketsafe/holds.dart';
import 'package:budget/struct/settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final t0 = DateTime(2026, 12, 1);
  final holds = [
    {"id": "a", "name": "Hotel", "amount": 100.0, "created": t0.millisecondsSinceEpoch},
    {"id": "b", "name": "Fuel", "amount": 60.0, "created": t0.millisecondsSinceEpoch},
  ];
  test("same value wins over bigger one", () => expect(holdMatch(holds, 60, DateTime(2026, 12, 2))?["id"], "b"));
  test("smaller value takes from a cativo it's at least half of", () => expect(holdMatch(holds, 40, DateTime(2026, 12, 2))?["id"], "b"));
  test("a small unrelated spend matches nothing", () => expect(holdMatch(holds, 2, DateTime(2026, 12, 2)), null));
  test("the cativo's name in the title matches", () =>
      expect(holdMatch(holds, 20, DateTime(2026, 12, 2), title: "HOTEL LISBOA")?["id"], "a"));
  test("too big matches nothing", () => expect(holdMatch(holds, 150, DateTime(2026, 12, 2)), null));
  test("expense before the cativo was made doesn't match", () => expect(holdMatch(holds, 60, DateTime(2026, 11, 1)), null));
  test("authorised and book balance with counted and uncounted holds", () {
    appStateSettings["psHolds"] = {
      "w": [
        {"id": "a", "name": "Hotel", "amount": 100.0, "created": 0}, // not yet taken off
        {"id": "b", "name": "Fuel", "amount": 60.0, "created": 0, "counted": true}, // already taken off
      ]
    };
    expect(holdTotal("w"), 160);
    expect(authorisedBalance("w", 500), 400); // 500 − 100
    expect(bookBalance("w", 500), 560); // 500 + 60
  });
}
