import 'package:budget/struct/settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Map<String, dynamic> saved(bool? clear) => {
        "psClearFiltersOnStart": clear,
        "transactionsListPageSetFiltersString": "a",
        "searchTransactionsSetFiltersString": "b",
        "allSpendingSetFiltersString": "c",
        "selectedWalletPk": "1",
      };

  test("filters are cleared at start, and nothing else", () {
    for (final on in [true, null]) {
      final s = saved(on);
      clearFiltersOnStart(s);
      expect(s.values.toList(), [on, null, null, null, "1"]);
    }
  });

  test("turned off, they stay", () {
    final s = saved(false);
    clearFiltersOnStart(s);
    expect(s, saved(false));
  });
}
