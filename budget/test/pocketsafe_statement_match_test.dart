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
    expect(r.appOnly.map((e) => e.item).toList(), ["d", "e"]); // the whole month is compared once it's over
    expect(checkStatement(rows, app, period: (d(1), d(15))).appOnly.map((e) => e.item).toList(), ["d"]);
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

  test("a month's statement: its month, even with lines valued a day or two outside it", () {
    StatementRow r(int m, int day) => StatementRow(DateTime(2026, m, day), "", "a", -100);
    final today = DateTime(2026, 12, 4);
    final november = (DateTime(2026, 11, 1), DateTime(2026, 11, 30));
    expect(statementPeriod([r(11, 3), r(11, 27)], today: today), november);
    expect(statementPeriod([r(10, 31), r(11, 3), r(12, 1)], today: today), november);
    expect(statementPeriod([r(12, 1), r(12, 3)], today: today), (DateTime(2026, 12, 1), DateTime(2026, 12, 3))); // not over yet
    expect(statementPeriod([r(9, 10), r(11, 12)], today: today), (DateTime(2026, 9, 10), DateTime(2026, 11, 12)));
  });

  test("lines dated in the next month: the same shop is matched, another name is asked, the rest is left alone", () {
    final next = DateTime(2026, 12, 1);
    final rows = [StatementRow(d(15), "Lidl", "Lidl", -500), StatementRow(d(29), "Galp", "Galp", -4000), StatementRow(d(30), "Padaria", "Padaria", -300)];
    final r = checkStatement(rows, [
      AppEntry("galp", next, -4000, "Galp"),
      AppEntry("other", next, -300, "Pequeno-almoço"),
      AppEntry("december", DateTime(2026, 12, 3), -999, "Cinema"),
      AppEntry("october", DateTime(2026, 11, 1), -120, "Café", link: "2026-10-31|-120"), // checked on the statement before
    ]);
    expect(r.rows.map((x) => x.state).toList(), [RowState.missing, RowState.news, RowState.maybe]);
    expect(r.appOnly, isEmpty);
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

  group("your own names and divided payments", () {
    RowState state(StatementRow r, List<AppEntry> app) => checkStatement([r], app, period: (d(1), d(30))).rows.single.state;
    test("the same shop written another way", () {
      // another amount: only the name can say it's the same, and it's asked
      for (final (bank, app) in [("PINGODOCE LISBOA", "Pingo Doce"), ("MC DONALDS VISEU", "McDonald's"), ("CONTINEN BOM DIA", "Continente")])
        expect(state(StatementRow(d(7), bank, bank, -500), [AppEntry("a", d(7), -450, app)]), RowState.maybe, reason: bank);
      // how it was paid isn't a name
      expect(state(StatementRow(d(7), "COMPRA LIDL", "COMPRA LIDL", -500), [AppEntry("a", d(7), -450, "Compra Cinema")]), RowState.missing);
    });
    test("two equal payments the same day, both in the app with other names, aren't asked", () {
      final r = checkStatement([StatementRow(d(7), "X", "Padaria", -300), StatementRow(d(7), "Y", "Quiosque", -300)],
          [AppEntry("a", d(7), -300, "Lanche"), AppEntry("b", d(7), -300, "Jornal")]);
      expect(r.rows.map((x) => x.state), everyElement(RowState.ok));
      expect({for (final x in r.rows) x.entry!.item}, {"a", "b"});
    });
    test("one payment kept as several lines: known by the shop, asked by the day, remembered after", () {
      final row = StatementRow(d(7), "Compra Continente", "Continente", -3000);
      final shop = [AppEntry("a", d(7), -1000, "Continente"), AppEntry("b", d(7), -2000, "Continente prenda"), AppEntry("c", d(7), -700, "Cinema")];
      final r = checkStatement([row], shop, period: (d(1), d(30)));
      expect((r.rows.single.state, r.rows.single.parts.map((e) => e.item).join()), (RowState.ok, "ab"));
      expect(r.appOnly.map((e) => e.item), ["c"]);

      List<AppEntry> own({String? link}) => [AppEntry("a", d(6), -1000, "Comida", link: link), AppEntry("b", d(6), -2000, "Casa", link: link)];
      expect(state(row, own()), RowState.maybe);
      expect(state(row, own(link: row.link)), RowState.ok);
      expect(state(row, [AppEntry("a", d(6), -1000, "Comida"), AppEntry("b", d(8), -2000, "Casa")]), RowState.missing); // not the same day
      expect(state(row, own(link: "2026-11-5|-3000")), RowState.missing); // they are another payment's
    });
    test("a name you confirmed is known the next time", () {
      final row = StatementRow(d(7), "SOC EXEMPLO SA", "SOC EXEMPLO SA", -500);
      expect(nameToLearn(row, "Ginásio"), "Ginásio");
      expect(nameToLearn(row, "Exemplo"), null); // already the same
      expect(nameToLearn(StatementRow(d(7), "", "Transferência", -500), "Renda"), null); // would name every transfer
      expect(state(StatementRow(d(7), row.title, row.title, -550)..knownAs = "Ginásio", [AppEntry("a", d(7), -500, "Ginásio")]), RowState.maybe);
    });
  });
}
