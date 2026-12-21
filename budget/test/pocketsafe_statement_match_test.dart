import 'package:budget/pocketsafe/statementMatch.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final d = (int day) => DateTime(2026, 11, day);
  test("statement rows are matched, corrected or missing", () {
    final rows = [
      StatementRow(d(3), "Compra Continente", "Continente", -1240),
      StatementRow(d(5), "Compra Galp", "Galp Viseu", -4000),
      StatementRow(d(7), "Compra Lidl", "Lidl", -899),
      StatementRow(d(9), "Trf de Ana", "Ana", 2000),
      StatementRow(d(12), "Compra Lidl", "Lidl", -500),
    ];
    final app = [
      AppEntry("a", d(3), -1240, "Continente"), // same
      AppEntry("b", d(5), -3800, "Galp"), // amount differs
      AppEntry("c", d(10), -899, "Lidl"), // date 3 days off
      AppEntry("d", d(8), -700, "Cinema"), // not on the statement
      AppEntry("e", d(20), -100, "Later"), // after the statement
    ];
    final r = checkStatement(rows, app);
    expect(r.rows.map((x) => x.state).toList(),
        [RowState.ok, RowState.differs, RowState.differs, RowState.missing, RowState.missing]);
    expect(r.rows[1].entry!.item, "b");
    expect(r.rows[2].entry!.item, "c");
    expect(r.appOnly.map((e) => e.item).toList(), ["d"]);
  });
}
