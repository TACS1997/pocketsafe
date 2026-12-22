import 'package:budget/pocketsafe/receiptParse.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Portuguese fiscal QR', () {
    final q = parsePtFiscalQr("A:123456789*B:999999990*C:PT*D:FS*E:N*F:20261221*G:FS 01/123*H:ABCD-123*I1:PT*"
        "I7:10.00*I8:2.30*N:2.30*O:12.30*Q:abcd*R:1234");
    expect(q!.total, 12.30);
    expect(q.date, DateTime(2026, 12, 21));
    expect(q.sellerNif, "123456789");
    expect(parsePtFiscalQr("https://example.com"), isNull);
  });

  test('rows join name and price on the same height', () {
    final rows = rowsOf([
      OcrLine("1,99", 102, 118, 300),
      OcrLine("Pao", 100, 120, 10),
      OcrLine("Leite", 130, 150, 10),
      OcrLine("0,89", 131, 149, 300),
    ]);
    expect(rows, ["Pao  1,99", "Leite  0,89"]);
  });

  test('receipt items, total and date', () {
    final r = parseReceipt([
      "Mercearia Exemplo",
      "NIF 123456789",
      "21-12-2026 10:31",
      "Pao de forma  1,99 A",
      "Leite meio gordo  1,78 €",
      "2 x 0,89",
      "Iva 6%  0,17",
      "TOTAL  3,77",
      "Multibanco  3,77",
    ]);
    expect(r.shop, "Mercearia Exemplo");
    expect(r.date, DateTime(2026, 12, 21, 10, 31));
    expect(r.total, 3.77);
    expect(r.items.map((i) => i.name), ["Pao de forma", "Leite meio gordo"]);
    expect(r.items.last.price, 1.78); // the "2 x" line is not an item
  });

  test('pharmacy layout: name row, then a numbers row with the price', () {
    final r = parseReceipt([
      "Farmacia Exemplo Lda",
      "Capital Social: 100.000,00",
      "2026-12-15 12:17 (16)",
      "Designacao",
      "Codigo IVA Qtd  Total",
      "Xarope exemplo 100 ml -",
      "9,97  36 3,54 5,66",
      "1234567  5,66",
      "COMPRIMIDOS EXEMPLO X20",
      "17,85  15,71",
      "7654321  1  15,71",
      "Total Desconto EUR.: 2,91",
      "Total EUR  ..... 21,37",
      "Estado:€ 3,54",
    ]);
    expect(r.total, 21.37);
    expect(r.date, DateTime(2026, 12, 15, 12, 17));
    expect(r.items.map((i) => "${i.name} ${i.price}"), ["Xarope exemplo 100 ml 5.66", "COMPRIMIDOS EXEMPLO X20 15.71"]);
  });
}
