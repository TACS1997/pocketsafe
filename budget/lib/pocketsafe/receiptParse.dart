// PocketSafe: reading a receipt. Pure Dart so it can be tested; the camera/ML Kit part is in receiptScan.dart.

/// Portuguese fiscal QR (Portaria 195/2020): fields "A:<seller NIF>*...*F:<yyyymmdd>*...*O:<total>*...".
class PtFiscalQr {
  PtFiscalQr(this.sellerNif, this.date, this.total);
  final String? sellerNif;
  final DateTime? date;
  final double total;
}

PtFiscalQr? parsePtFiscalQr(String raw) {
  final f = <String, String>{};
  for (final part in raw.split("*")) {
    final i = part.indexOf(":");
    if (i > 0) f[part.substring(0, i).trim()] = part.substring(i + 1).trim();
  }
  final double? total = double.tryParse(f["O"] ?? "");
  if (f["A"] == null || total == null) return null;
  final String d = f["F"] ?? "";
  final DateTime? date = d.length == 8 ? DateTime.tryParse(d) : null;
  return PtFiscalQr(f["A"], date, total);
}

/// One recognised text line with its position on the photo.
class OcrLine {
  OcrLine(this.text, this.top, this.bottom, this.left);
  final String text;
  final double top, bottom, left;
}

class ReceiptItem {
  ReceiptItem(this.name, this.price, {this.ticked = true});
  String name;
  double price;
  bool ticked;
}

class ReceiptRead {
  ReceiptRead({this.shop, this.date, this.total, required this.items});
  final String? shop;
  final DateTime? date;
  final double? total;
  final List<ReceiptItem> items;
}

final _price = RegExp(r"(-?\d{1,3}(?:[. ]\d{3})+,\d{2}|-?\d{1,6}[.,]\d{2})\s*(€|EUR)?\s*([A-Z]|\d{1,2}\s?%)?\s*$");
final _notItem = RegExp(
    r"total|iva|troco|multibanco|numer[aá]rio|pagamento|pago|visa|mastercard|cart[aã]o|nif|contribuinte|saldo|"
    r"entregue|desconto total|base|incid[eê]ncia|taxa|change|cash|subtotal",
    caseSensitive: false);
final _date = RegExp(r"(\d{4})[-/.](\d{2})[-/.](\d{2})|(\d{2})[-/.](\d{2})[-/.](\d{4})");

double _num(String s) =>
    double.parse(s.replaceAll(RegExp(r"[. ](?=\d{3}[.,])"), "").replaceAll(",", "."));

/// Joins lines that sit at the same height (ML Kit often splits a receipt row into name and price).
List<String> rowsOf(List<OcrLine> lines) {
  final sorted = [...lines]..sort((a, b) => a.top.compareTo(b.top));
  final rows = <List<OcrLine>>[];
  for (final l in sorted) {
    final mid = (l.top + l.bottom) / 2;
    final row = rows.where((r) => mid > r.first.top && mid < r.first.bottom).firstOrNull;
    row == null ? rows.add([l]) : row.add(l);
  }
  return [
    for (final r in rows) (r..sort((a, b) => a.left.compareTo(b.left))).map((l) => l.text.trim()).join("  ")
  ];
}

ReceiptRead parseReceipt(List<String> rows) {
  final items = <ReceiptItem>[];
  final letters = RegExp(r"[A-Za-zÀ-ÿ]{2}");
  double? total;
  DateTime? date;
  String? shop;
  String? pending; // a name row without a price: its price is on the next numbers-only row
  for (final row in rows) {
    shop ??= RegExp(r"[A-Za-zÀ-ÿ]{3}").hasMatch(row) && !_date.hasMatch(row) ? row.trim() : null;
    final dm = _date.firstMatch(row);
    if (date == null && dm != null) {
      date = dm.group(1) != null
          ? DateTime.tryParse("${dm.group(1)}-${dm.group(2)}-${dm.group(3)}")
          : DateTime.tryParse("${dm.group(6)}-${dm.group(5)}-${dm.group(4)}");
      final tm = RegExp(r"\b([01]\d|2[0-3]):([0-5]\d)\b").firstMatch(row.substring(dm.end));
      if (date != null && tm != null) date = date.add(Duration(hours: int.parse(tm[1]!), minutes: int.parse(tm[2]!)));
    }
    final pm = _price.firstMatch(row);
    if (pm == null) {
      if (RegExp(r"[A-Za-zÀ-ÿ]{3}").hasMatch(row)) pending = row.replaceAll(RegExp(r"[\s\-–]+$"), "").trim();
      continue;
    }
    final double value = _num(pm.group(1)!);
    final String name =
        row.substring(0, pm.start).replaceAll(RegExp(r"[\s.:€]*(EUR)?[\s.:€]*$"), "").replaceAll(RegExp(r"\s+"), " ").trim();
    if (RegExp(r"^total\b", caseSensitive: false).hasMatch(name) &&
        !RegExp(r"desconto|iva|base|taxa", caseSensitive: false).hasMatch(name)) {
      total = value; // items end at the total
      break;
    }
    if (_notItem.hasMatch(name) || value == 0) continue;
    if (!letters.hasMatch(name)) {
      // numbers-only row: the price of the name above ("2 x 0,89" after a priced item is skipped)
      if (pending != null) items.add(ReceiptItem(pending, value));
      pending = null;
      continue;
    }
    items.add(ReceiptItem(name, value));
    pending = null;
  }
  // header lines like "Capital Social 106.000,00" are worth more than the whole receipt
  if (total != null) items.removeWhere((i) => i.price > total! + 0.005);
  return ReceiptRead(shop: shop, date: date, total: total, items: items);
}
