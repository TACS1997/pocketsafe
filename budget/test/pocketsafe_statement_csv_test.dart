import 'package:budget/pocketsafe/statementCsv.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test("bank CSV with a signed amount column", () {
    const csv = "\uFEFFData de operação;Tipo;Descritivo;Logista;Cidade;Montante\r\n"
        "2026-12-19T00:00:00+00:00;Transf. P2P;TRANSFERENCIA MB WAY  ;TRANSFERENCIA MB WAY; ;-10.0 EUR\r\n"
        "2026-12-15T00:00:00+00:00;Compra MB;CAFE CENTRAL        LISBO  ;CAFE CENTRAL        LISBO; ;-2.55 EUR\r\n"
        "2026-12-12T13:20:38+00:00;Autorização;WL  STEAM PURCHASE  ;WL  STEAM PURCHASE ;;-1.0 EUR\r\n"
        "2026-12-01T00:00:00+00:00;Ordenado;SALARIO;; ;1.234,56 EUR\r\n";
    final rows = parseStatementCsv(csv)!;
    expect(rows.length, 4);
    expect(rows[0].cents, -1000);
    expect(rows[0].date, DateTime(2026, 12, 19));
    expect(rows[1].title, "CAFE CENTRAL LISBO");
    expect(rows[2].date, DateTime(2026, 12, 12));
    expect(rows[3].cents, 123456);
    expect(rows[3].title, "SALARIO"); // no merchant: the description
  });

  test("debit and credit columns", () {
    const csv = "Data,Descrição,Débito,Crédito\n19/12/2026,Compra Lidl,\"12,40\",\n20/12/2026,Reembolso,,\"5,00\"\n";
    final rows = parseStatementCsv(csv)!;
    expect(rows.map((r) => r.cents).toList(), [-1240, 500]);
  });

  test("not a statement", () => expect(parseStatementCsv("a;b\n1;2\n"), isNull));
}
