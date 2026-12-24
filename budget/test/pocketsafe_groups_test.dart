import 'package:budget/pocketsafe/txGroups.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('biggest member leads, others hidden, total of listed only', () {
    final (leads, hide) = psGroupLayout({
      "g": ["buy", "fee1", "fee2"],
    }, {"buy": -6.29, "fee1": -0.15, "fee2": -0.02, "other": -3});
    expect(leads.keys, ["buy"]);
    expect(leads["buy"]!.$2.toSet(), {"buy", "fee1", "fee2"});
    expect(hide, {"fee1", "fee2"});
  });

  test('a group with only one member listed is not collapsed', () {
    final (leads, hide) = psGroupLayout({"g": ["buy", "fee1"]}, {"buy": -6.29});
    expect(leads, isEmpty);
    expect(hide, isEmpty);
  });

  test('two fees: lead is the bigger fee', () {
    final (leads, _) = psGroupLayout({"g": ["a", "b"]}, {"a": -0.10, "b": -0.50});
    expect(leads.keys, ["b"]);
  });
}
