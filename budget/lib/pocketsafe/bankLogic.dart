// PocketSafe bank connection: the parts that only turn text into values, so they can be tested on their own.
import 'package:budget/pocketsafe/statementCsv.dart' show csvDate;
import 'package:budget/pocketsafe/statementMatch.dart';

/// The application id inside a text: Enable Banking names the key file after it ("aaaaaaaa-….pem", or "… (1).pem").
String? bankAppId(String text) =>
    RegExp(r"[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}", caseSensitive: false).firstMatch(text)?.group(0)?.toLowerCase();

/// What the bank's login sent back, from the link or from the browser's address when pasted.
({String? code, String? state, String? error}) bankReturn(String address) {
  final q = Uri.tryParse(address.trim())?.queryParameters ?? const {};
  return (code: q["code"], state: q["state"], error: q["error_description"] ?? q["error"]);
}

/// From which day to ask: the last month, or since the last time it worked and a week more. Banks give up to 90 days.
DateTime bankFrom(DateTime? last, DateTime now) {
  final gap = last == null ? 0 : now.difference(last).inDays + 7;
  return DateTime(now.year, now.month, now.day - gap.clamp(30, 88));
}

/// How long to ask the bank's permission for: what it allows, never more than 180 days.
DateTime bankUntil(num? maxSeconds, DateTime now) {
  const most = 180 * 86400;
  final s = maxSeconds == null || maxSeconds <= 0 || maxSeconds > most ? most : maxSeconds.toInt();
  return now.toUtc().add(Duration(seconds: s - (s > 7200 ? 3600 : 0))); // an hour less: clocks differ
}

/// "1.23" → 123. Enable Banking always writes a point and no thousands mark.
int? _cents(dynamic amount) {
  final v = double.tryParse("${amount ?? ""}");
  return v == null ? null : (v * 100).round();
}

/// The bank's booked lines as statement lines. Pending ones wait: their day and amount can still change.
List<StatementRow> bankRows(List transactions) {
  final out = <StatementRow>[];
  for (final t in transactions) {
    if (t["status"] != "BOOK") continue;
    final date = csvDate("${t["transaction_date"] ?? t["booking_date"] ?? t["value_date"] ?? ""}");
    final amount = _cents(t["transaction_amount"]?["amount"])?.abs();
    if (date == null || amount == null || amount == 0) continue;
    final spent = t["credit_debit_indicator"] == "DBIT";
    final said = [for (final r in (t["remittance_information"] ?? []) as List) "$r".trim()].where((r) => r != "").join(" ");
    final who = "${t[spent ? "creditor" : "debtor"]?["name"] ?? ""}".trim();
    final text = said != "" ? said : who != "" ? who : "${t["bank_transaction_code"]?["description"] ?? ""}".trim();
    // without the words that are codes (card, phone and reference numbers), unless nothing else is left
    final words = text.split(RegExp(r"\s+")).where((w) => RegExp(r"\d").allMatches(w).length < 2).join(" ");
    out.add(StatementRow(date, text, who != "" ? who : words != "" ? words : text, spent ? -amount : amount,
        _cents(t["balance_after_transaction"]?["amount"])));
  }
  return out;
}

/// The lines that may be new: nothing like them in the app, or something that has to be asked.
List<StatementRow> bankNews(StatementCheck check) =>
    [for (final r in check.rows) if (r.state == RowState.missing || r.state == RowState.maybe) r.row];
