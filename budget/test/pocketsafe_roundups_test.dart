import 'package:budget/pocketsafe/autoFeatures.dart' show splitRoundUps, roundUpRest, addPendingRoundUp;
import 'package:budget/pocketsafe/repeatSplits.dart' show scaleShares;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test("round-ups shared by percent; the part without a goal goes under ''", () {
    expect(splitRoundUps(1000, {"a": 30, "b": 70}), {"a": 300, "b": 700});
    expect(splitRoundUps(1000, {"a": 30, "b": null}), {"a": 300, "": 700});
    // rounding leftovers are never lost
    final s = splitRoundUps(101, {"a": 33.3, "b": 33.3, "c": 33.4});
    expect(s.values.fold<int>(0, (a, b) => a + b), 101);
    // more than 100% in total is capped
    expect(splitRoundUps(100, {"a": 80, "b": 80}), {"a": 80, "b": 20});
  });
  test("the rest is what no other goal has", () {
    expect(roundUpRest({"a": 30, "b": null}, except: "b"), 70);
    expect(roundUpRest({"a": 60, "b": 50}), 0);
  });
  test("repeating split shares follow a new total and still add up", () {
    final s = scaleShares({"me": 1000, "Ana": 1000}, 2501);
    expect(s.values.fold<int>(0, (a, b) => a + b), 2501);
    expect(s["Ana"], 1251);
  });

  test('round-ups waiting are kept per account and in total', () {
    var m = addPendingRoundUp({"pending": 30}, "nb", 40);
    m = addPendingRoundUp(m, "moey", 15);
    m = addPendingRoundUp(m, "nb", 5);
    expect(m["pending"], 90);
    expect(m["pendingBy"], {"nb": 45, "moey": 15});
  });
}
