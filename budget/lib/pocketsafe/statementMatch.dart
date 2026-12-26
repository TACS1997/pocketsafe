import 'package:budget/pocketsafe/statementCsv.dart' show cleanStatementTitle, statementPlain;

/// The native side's days (counted from 1970).
DateTime statementDay(num day) => DateTime(1970, 1, 1 + day.toInt());

/// One movement read from the bank statement (native readStatement, or a CSV).
class StatementRow {
  StatementRow(this.date, this.description, this.title, this.cents, [this.balance]);
  final DateTime date; // day only
  final String description, title;
  final int cents; // < 0 = money out
  final int? balance; // the account's balance after this line, when the file has it
  String knownAs = ""; // the name the user gave this shop before

  static StatementRow fromNative(Map m) {
    return StatementRow(statementDay(m["day"]), m["description"], m["title"], (m["cents"] as num).toInt(),
        (m["balance"] as num?)?.toInt());
  }

  /// As [fromNative] reads it.
  Map<String, dynamic> toMap() => {
        "day": DateTime.utc(date.year, date.month, date.day).difference(DateTime.utc(1970)).inDays,
        "description": description,
        "title": title,
        "cents": cents,
        "balance": balance,
      };

  /// What an app line checked against this row remembers (setting psStatementLinks), so the next statement knows it.
  String get link => "${date.year}-${date.month}-${date.day}|$cents";
}

/// What the app has for a day/amount/title (a Cashew transaction, kept generic so this file is testable).
class AppEntry<T> {
  AppEntry(this.item, this.date, this.cents, this.title, {this.note = "", this.paid = true, this.link});
  final T item;
  final DateTime date;
  final int cents;
  final String title, note;
  final bool paid; // false = scheduled, not paid yet
  final String? link; // the statement row it was checked against before
}

/// The days a statement is about. A month's statement covers the whole month (its first and last days may have had no
/// movements), but can carry a line or two valued a few days into the next month, or left from the one before.
/// A file over several months, or of a month not over yet, covers just its own dates. (Only for files that don't print
/// their dates: some banks' months go from the 7th to the 7th.)
(DateTime, DateTime) statementPeriod(List<StatementRow> rows, {DateTime? today}) {
  final days = [for (final r in rows) DateTime(r.date.year, r.date.month, r.date.day)]..sort();
  final first = days.first, last = days.last;
  var from = DateTime(first.year, first.month), to = DateTime(last.year, last.month);
  if (from != to && last.day <= 5) to = DateTime(to.year, to.month - 1);
  if (from != to && first.day >= 26) from = DateTime(from.year, from.month + 1);
  final end = DateTime(to.year, to.month + 1, 0);
  return from == to && end.isBefore(today ?? DateTime.now()) ? (from, end) : (first, last);
}

/// The day of the statement row an app line was checked against before ([AppEntry.link]).
DateTime? linkDay(String? link) {
  final d = link?.split("|").first.split("-").map(int.tryParse).toList();
  return d == null || d.length != 3 || d.contains(null) ? null : DateTime(d[0]!, d[1]!, d[2]!);
}

/// ok = recorded, the bank adds nothing · news = recorded, the bank knows more · maybe = ask · missing = not in the app
enum RowState { ok, news, maybe, missing }

/// What the bank's line would change in the app's.
enum RowNews { amount, date, paid, name, note }

class RowCheck<T> {
  RowCheck(this.row, this.state, [this.entry, this.news = const {}]);
  final StatementRow row;
  final RowState state;
  final AppEntry<T>? entry; // the app's version (all but missing)
  final Set<RowNews> news;
}

class StatementCheck<T> {
  StatementCheck(this.rows, this.appOnly);
  final List<RowCheck<T>> rows;
  final List<AppEntry<T>> appOnly; // paid, in the statement's period but not on it
}

int _days(DateTime a, DateTime b) =>
    DateTime(a.year, a.month, a.day).difference(DateTime(b.year, b.month, b.day)).inDays.abs();


Set<String> _words(String s) => statementPlain(s).split(RegExp(r"[^a-z0-9]+")).where((w) => w.length >= 3).toSet();

bool _sameShop(StatementRow r, AppEntry e) => _words("${r.title} ${r.knownAs}").intersection(_words(e.title)).isNotEmpty;

/// The bank's name for the line without its codes; a bare "Transferência" says nothing new.
Set<String> _bankWords(StatementRow r) => _words(cleanStatementTitle(r.title)).difference({"transferencia"});

/// Names that only say which app the notification came from.
const _appNames = {"", "novobanco", "novo banco", "mb way", "mbway", "revolut", "moey", "google wallet", "caixadirecta", "trade republic"};

/// What [row] knows that [e] doesn't. A day's difference is normal (banks book later) and says nothing.
Set<RowNews> rowNews(StatementRow row, AppEntry e) {
  final noName = _appNames.contains(e.title.trim().toLowerCase());
  return {
    if (e.cents != row.cents) RowNews.amount,
    if (_days(e.date, row.date) > 1) RowNews.date,
    if (!e.paid) RowNews.paid,
    if (noName && _bankWords(row).difference(_words(e.title)).isNotEmpty) RowNews.name,
    if (_bankWords(row).difference(_words(e.title + " " + e.note)).isNotEmpty) RowNews.note,
  };
}

/// How far an app line is from a statement line: days, plus 4 when the names share no word.
int _cost(StatementRow r, AppEntry e) => _days(e.date, r.date) + (_sameShop(r, e) ? 0 : 4);

/// The app lines [row] could be (same direction, within 7 days), same amount first, then the closest.
List<AppEntry<T>> rowCandidates<T>(StatementRow row, Iterable<AppEntry<T>> free) =>
    free.where((e) => (row.cents == 0 || (e.cents < 0) == (row.cents < 0)) && _days(e.date, row.date) <= 7).toList()
      ..sort((a, b) {
        int rank(AppEntry e) => (e.cents == row.cents ? 0 : 1000) + _cost(row, e);
        return rank(a) - rank(b);
      });

/// The app lines a purchase about to be added could already be: the same amount within 3 days, or the same shop within
/// a day with another amount (cents 0 = not known). Scheduled ones up to 7 days, they are often paid early or late.
List<AppEntry<T>> purchaseCandidates<T>(StatementRow row, Iterable<AppEntry<T>> app) =>
    rowCandidates(row, app.where((e) => e.cents < 0))
        .where((e) =>
            _days(e.date, row.date) <= (!e.paid ? 7 : e.cents == row.cents ? 3 : 1) &&
            (e.cents == row.cents || _sameShop(row, e)))
        .take(3)
        .toList();

/// 1. Lines checked against this same row on an earlier statement. 2. Same amount within 7 days, closest name and
/// date first over the whole statement. 3. Same shop within 3 days with another amount: asked, never assumed.
/// Lines already checked against another row are only offered, so a repeated coffee isn't mistaken for last week's.
StatementCheck<T> checkStatement<T>(List<StatementRow> rows, List<AppEntry<T>> app, {(DateTime, DateTime)? period}) {
  if (rows.isEmpty && period == null) return StatementCheck([], []);
  final (start, end) = period ?? statementPeriod(rows);
  bool inPeriod(DateTime d) => !d.isBefore(start) && d.isBefore(DateTime(end.year, end.month, end.day + 1));
  final used = <AppEntry<T>>{};
  final result = List<RowCheck<T>?>.filled(rows.length, null);
  void take(int i, AppEntry<T> e, RowState state, Set<RowNews> news) {
    used.add(e);
    result[i] = RowCheck(rows[i], state, e, news);
  }

  for (var i = 0; i < rows.length; i++) {
    final same = app.where((e) => !used.contains(e) && e.link == rows[i].link && e.cents == rows[i].cents).toList()
      ..sort((a, b) => _cost(rows[i], a) - _cost(rows[i], b));
    if (same.isNotEmpty) take(i, same.first, RowState.ok, {});
  }

  final pairs = [
    for (var i = 0; i < rows.length; i++)
      if (result[i] == null)
        for (final e in app)
          if (!used.contains(e) && e.link == null && e.cents == rows[i].cents && _days(e.date, rows[i].date) <= 7)
            (i, e, _cost(rows[i], e)),
  ]..sort((a, b) => a.$3 != b.$3 ? a.$3 - b.$3 : a.$1 - b.$1);
  for (final (i, e, cost) in pairs) {
    if (result[i] != null || used.contains(e)) continue;
    // No name in common: sure only when it's near and nothing else is as near.
    final unsure = !_sameShop(rows[i], e) &&
        (_days(e.date, rows[i].date) > 3 ||
            !inPeriod(e.date) || // another month's, unless the name says it's the same
            pairs.any((p) => p.$1 == i && p.$2 != e && p.$3 == cost && !used.contains(p.$2)));
    final news = rowNews(rows[i], e);
    take(i, e, unsure ? RowState.maybe : (news.isEmpty ? RowState.ok : RowState.news), news);
  }

  for (var i = 0; i < rows.length; i++) {
    if (result[i] != null) continue;
    final e = rowCandidates(rows[i], app.where((e) => !used.contains(e)))
        .where((e) => e.cents == rows[i].cents || (e.link == null && _days(e.date, rows[i].date) <= 3 && _sameShop(rows[i], e)))
        .firstOrNull;
    e == null ? result[i] = RowCheck(rows[i], RowState.missing) : take(i, e, RowState.maybe, rowNews(rows[i], e));
  }

  final appOnly = app
      .where((e) => !used.contains(e) && e.paid && inPeriod(e.date) &&
          (e.link == null || rows.any((r) => r.link == e.link))) // not checked on another statement
      .toList();
  return StatementCheck(result.cast<RowCheck<T>>(), appOnly);
}

/// The statement's final balance, or null when the file has none or its lines don't follow from each other
/// (several accounts in one file). Works for oldest-first and newest-first files.
int? statementClosing(List<StatementRow> rows) {
  if (rows.isEmpty || rows.any((r) => r.balance == null)) return null;
  bool follows(List<StatementRow> l) {
    for (var i = 1; i < l.length; i++) {
      if (l[i].balance != l[i - 1].balance! + l[i].cents) return false;
    }
    return true;
  }

  if (follows(rows)) return rows.last.balance;
  return follows(rows.reversed.toList()) ? rows.first.balance : null;
}
