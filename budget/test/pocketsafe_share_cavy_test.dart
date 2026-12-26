import 'dart:convert';

import 'package:budget/pocketsafe/shareCavy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final left = {"left": ("Left to spend", 120.456, "eur"), "a": ("Food", -3.2, "eur"), "b": ("Private", 900.0, "eur")};

  test("only the chosen budgets leave, with their name and what is left", () {
    final out = jsonDecode(shareJson(["left", "a", "deleted"], left, DateTime.fromMillisecondsSinceEpoch(5))) as List;
    expect(out, [
      {"id": "left", "name": "Left to spend", "left": 120.46, "currency": "EUR", "at": 5},
      {"id": "a", "name": "Food", "left": -3.2, "currency": "EUR", "at": 5},
    ]);
  });
  test("nothing chosen, nothing shared", () => expect(shareJson([], left, DateTime.now()), "[]"));
}
