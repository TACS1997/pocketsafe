import 'package:budget/pocketsafe/statementCsv.dart';
import 'package:budget/pocketsafe/statementMatch.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final d = (int day) => DateTime(2026, 11, day);
  test("statement rows are recorded, richer, doubtful or missing", () {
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
      AppEntry("c", d(13), -899, "Lidl"), // date 6 days off
      AppEntry("d", d(8), -700, "Cinema"), // not on the statement
      AppEntry("e", d(20), -100, "Later"), // after the statement
    ];
    final r = checkStatement(rows, app);
    expect(r.rows.map((x) => x.state).toList(),
        [RowState.ok, RowState.maybe, RowState.news, RowState.missing, RowState.missing]);
    expect(r.rows[1].entry!.item, "b");
    expect(r.rows[1].news, {RowNews.amount, RowNews.note});
    expect(r.rows[2].entry!.item, "c");
    expect(r.rows[2].news, {RowNews.date});
    expect(r.appOnly.map((e) => e.item).toList(), ["d"]);
  });

  test("a scheduled direct debit is found and paid, not added twice", () {
    final r = checkStatement([StatementRow(d(10), "DD EDP Comercial", "EDP Comercial", -4520)],
        [AppEntry("s", d(8), -4520, "EDP Comercial", paid: false)]);
    expect(r.rows.single.state, RowState.news);
    expect(r.rows.single.news, {RowNews.date, RowNews.paid});
    expect(r.appOnly, isEmpty);
  });

  test("a line caught with only the bank app's name gets the shop's", () {
    final r = checkStatement([StatementRow(d(10), "Compra Worten", "Worten", -999)], [AppEntry("n", d(10), -999, "novobanco")]);
    expect(r.rows.single.news, {RowNews.name, RowNews.note});
  });

  test("the same name wins over a nearer line of the same amount", () {
    final r = checkStatement([StatementRow(d(7), "Lidl", "Lidl", -899)],
        [AppEntry("cinema", d(7), -899, "Cinema"), AppEntry("lidl", d(9), -899, "Lidl")]);
    expect(r.rows.single.entry!.item, "lidl");
  });

  test("two equally likely lines with other names are asked", () {
    final r = checkStatement([StatementRow(d(7), "X", "Padaria", -300)],
        [AppEntry("a", d(7), -300, "Cinema"), AppEntry("b", d(7), -300, "Livro")]);
    expect(r.rows.single.state, RowState.maybe);
  });

  test("lines checked before stay checked, and are never silently used for another purchase", () {
    final coffee = StatementRow(d(3), "Cafe Central", "Cafe Central", -110);
    final checked = AppEntry("a", d(3), -110, "Pequeno-almoço", link: coffee.link);
    expect(checkStatement([coffee], [checked]).rows.single.state, RowState.ok);
    final next = checkStatement([StatementRow(d(4), "Cafe Central", "Cafe Central", -110)], [checked]);
    expect(next.rows.single.state, RowState.maybe);
  });

  test("closing balance, either order, null when lines don't follow", () {
    final up = [StatementRow(d(1), "", "a", -100, 900), StatementRow(d(2), "", "b", 50, 950)];
    expect(statementClosing(up), 950);
    expect(statementClosing(up.reversed.toList()), 950);
    expect(statementClosing([up[0], StatementRow(d(2), "", "b", 50, 5)]), null);
    expect(statementClosing([StatementRow(d(1), "", "a", -100)]), null);
    final csv = parseStatementCsv("Data;Descrição;Valor;Saldo\n01-11-2026;Lidl;-1,00;9,00\n02-11-2026;Ana;0,50;9,50\n")!;
    expect(statementClosing(csv), 950);
  });
}
