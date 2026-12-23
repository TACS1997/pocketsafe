import 'package:budget/pocketsafe/payees.dart' show rankPayees;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test("payees of the category first, most used first, no duplicates", () {
    final (inCat, other) = rankPayees([
      ("Pingo Doce", "food"), ("Lidl", "food"), ("lidl ", "food"), ("Lidl", "food"),
      ("Galp", "car"), ("Pingo Doce", "car"), ("", "food"), ("Galp", "car"),
    ], "food");
    expect(inCat, ["Lidl", "Pingo Doce"]); // Lidl 3x, Pingo Doce 1x
    expect(other, ["Galp"]); // Pingo Doce already listed above
  });
}
