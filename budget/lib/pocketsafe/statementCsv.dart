import 'package:budget/pocketsafe/statementMatch.dart';
import 'package:csv/csv.dart';

/// Lower case, no accents.
String statementPlain(String s) => s.toLowerCase()
    .replaceAll(RegExp("[áàâã]"), "a").replaceAll(RegExp("[éê]"), "e").replaceAll("í", "i")
    .replaceAll(RegExp("[óôõ]"), "o").replaceAll("ú", "u").replaceAll("ç", "c").trim();

/// "-10.0 EUR", "1.234,56", "12,40-" → cents with sign; a decimal mark is followed by exactly 1–2 digits.
int? csvCents(String text) {
  final t = text.replaceAll("\u2212", "-").replaceAll(RegExp(r"[^\d,.\-+]"), "");
  final m = RegExp(r"^([+-]?)([\d.,]*\d)").firstMatch(t.replaceAll(RegExp(r"-$"), ""));
  if (m == null) return null;
  final body = m.group(2)!;
  final dec = RegExp(r"[.,](\d{1,2})$").firstMatch(body);
  final whole = (dec != null ? body.substring(0, dec.start) : body).replaceAll(RegExp("[.,]"), "");
  final cents = (int.tryParse(whole.isEmpty ? "0" : whole) ?? 0) * 100 + (dec == null ? 0 : int.parse(dec.group(1)!.padRight(2, "0")));
  return (m.group(1) == "-" || text.trim().endsWith("-")) ? -cents : cents;
}

/// "2026-12-19T00:00:00+00:00", "19-12-2026", "19/12/26" → that calendar day (no time zone shifts).
DateTime? csvDate(String s) {
  final t = s.trim();
  var m = RegExp(r"^(\d{4})-(\d{1,2})-(\d{1,2})").firstMatch(t);
  if (m != null) return DateTime(int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!));
  m = RegExp(r"^(\d{1,2})[./-](\d{1,2})[./-](\d{2,4})").firstMatch(t);
  if (m == null) return null;
  var y = int.parse(m.group(3)!);
  if (y < 100) y += 2000;
  return DateTime(y, int.parse(m.group(2)!), int.parse(m.group(1)!));
}

/// A bank's CSV export, columns found by their names (Portuguese or English). Null when no date + amount columns.
List<StatementRow>? parseStatementCsv(String text) {
  text = text.replaceFirst("\uFEFF", "");
  final firstLine = text.split("\n").first;
  final sep = ";,\t".split("").reduce((a, b) => a.allMatches(firstLine).length >= b.allMatches(firstLine).length ? a : b);
  final table = CsvToListConverter(fieldDelimiter: sep, shouldParseNumbers: false, eol: "\n")
      .convert(text.replaceAll("\r\n", "\n"))
      .map((r) => r.map((c) => c.toString()).toList())
      .toList();
  // The header is the first row with a date-like and an amount-like column name (some banks put a title above it).
  for (var h = 0; h < table.length && h < 15; h++) {
    final names = table[h].map(statementPlain).toList();
    int find(List<String> words) => names.indexWhere((n) => words.any((w) => n.contains(w)));
    final date = find(["data", "date"]);
    final amount = find(["montante", "valor", "amount", "importancia", "quantia"]);
    final debit = find(["debito", "debit"]);
    final credit = find(["credito", "credit"]);
    if (date < 0 || (amount < 0 && debit < 0 && credit < 0)) continue;
    final desc = find(["descritivo", "descricao", "description", "movimento", "detalhe"]);
    final balance = find(["saldo", "balance"]);
    final shop = find(["logista", "lojista", "comerciante", "merchant", "beneficiario"]);
    final rows = <StatementRow>[];
    for (final r in table.skip(h + 1)) {
      String cell(int i) => i >= 0 && i < r.length ? r[i].trim() : "";
      final day = csvDate(cell(date));
      int? cents = amount >= 0 && cell(amount).isNotEmpty ? csvCents(cell(amount)) : null;
      if (cents == null && (debit >= 0 || credit >= 0)) {
        final d = csvCents(cell(debit)), c = csvCents(cell(credit));
        if (d != null && d != 0) cents = -d.abs();
        if (c != null && c != 0) cents = c.abs();
      }
      if (day == null || cents == null || cents == 0) continue;
      final description = cell(desc).replaceAll(RegExp(r"\s+"), " ");
      final title = (cell(shop).isNotEmpty ? cell(shop) : description).replaceAll(RegExp(r"\s+"), " ");
      rows.add(StatementRow(day, description.isEmpty ? title : description, title, cents, cell(balance).isEmpty ? null : csvCents(cell(balance))));
    }
    return rows;
  }
  return null;
}

/// A statement line's name without the bank's codes: "TPA-CAFE EXEMPLO   LOULE" → "CAFE EXEMPLO LOULE",
/// "TPA-LJ12345-CENTRO 1000-001 LISBOA" → "LJ12345-CENTRO LISBOA", "TRANSF.0099… 2W00…" → "Transferência".
/// The full text stays in the note.
String cleanStatementTitle(String s, {bool pt = true}) {
  var t = s.replaceAll(RegExp(r"\s+"), " ").trim();
  if (RegExp(r"^(TRANSF|TRF|TRANSFERENCIA|TRANSFERÊNCIA)[.\s]*[\d\s]*([A-Z0-9]{6,})?$", caseSensitive: false).hasMatch(t))
    return pt ? "Transferência" : "Transfer";
  t = t.replaceFirst(RegExp(r"^(?:(?:TPA|POS|COMPRA(?: CART[AÃ]O)?|DD|LEV)[\s.\-:]+|PAG\.)", caseSensitive: false), "");
  t = t.replaceAll(RegExp(r"\b\d{4}-\d{3}\b"), " ").replaceAll(RegExp(r"\s+"), " ").trim(); // postcodes
  return t.isEmpty ? s.trim() : t;
}

/// The bank a statement's text names, for picking its account: the first of these words found.
const statementBanks = ["abanca", "novobanco", "novo banco", "caixa geral", "cgd", "millennium", "santander", "bpi",
  "montepio", "activobank", "credito agricola", "bankinter", "revolut", "moey", "ctt", "unicre", "wizink"];
String? statementBank(String text) {
  final t = statementPlain(text);
  for (final b in statementBanks) if (t.contains(b)) return b;
  return null;
}
