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
  String knownAs = ""; // the names the user gave this shop before (set before comparing)
  late final Set<String> shop = _shopWords("$title $description") ..addAll(_shopWords(knownAs));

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
  late final Set<String> shop = _shopWords(title)..addAll(_shopWords(note));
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
  RowCheck(this.row, this.state, [this.entry, this.news = const {}, this.parts = const []]);
  final StatementRow row;
  final RowState state;
  final AppEntry<T>? entry; // the app's version (all but missing)
  final Set<RowNews> news;
  final List<AppEntry<T>> parts; // one payment kept as several lines in the app (entry is the first); else empty

  /// Every app line this row stands for.
  List<AppEntry<T>> get lines => parts.isNotEmpty ? parts : [if (entry != null) entry!];
}

class StatementCheck<T> {
  StatementCheck(this.rows, this.appOnly);
  final List<RowCheck<T>> rows;
  final List<AppEntry<T>> appOnly; // paid, in the statement's period but not on it
}

int _days(DateTime a, DateTime b) =>
    DateTime(a.year, a.month, a.day).difference(DateTime(b.year, b.month, b.day)).inDays.abs();


Set<String> _words(String s) => statementPlain(s).split(RegExp(r"[^a-z0-9]+")).where((w) => w.length >= 3).toSet();

/// Words that say how it was paid, not where.
const _payWords = {"compra", "compras", "pagamento", "pagamentos", "pag", "cartao", "transferencia", "transf", "trf", "tpa", "pos",
  "way", "mbway", "debito", "direto", "directo", "credito", "eur", "euro", "euros", "lda", "unipessoal", "www", "com", "para", "novobanco"};

/// The words of a shop's name, and each two in a row together: "Pingo Doce" is "PINGODOCE" at some banks.
Set<String> _shopWords(String s) {
  final w = statementPlain(s).replaceAll(RegExp("['’`]"), "").split(RegExp(r"[^a-z0-9]+"))
      .where((x) => x != "" && !_payWords.contains(x) && !RegExp(r"^\d+$").hasMatch(x)).toList();
  return {
    for (final x in w) if (x.length >= 3) x,
    for (var i = 1; i < w.length; i++) if (w[i - 1].length + w[i].length >= 5) w[i - 1] + w[i],
  };
}

/// The same word, or one cut short ("CONTINEN").
bool sameNames(Set<String> a, Set<String> b) =>
    a.any((x) => b.contains(x) || (x.length >= 6 && b.any((y) => y.length >= 6 && (x.startsWith(y) || y.startsWith(x)))));

bool _sameShop(StatementRow r, AppEntry e) => sameNames(r.shop, e.shop);

/// What to remember when the user says [row] is the app's [title]: null when the names already match or say nothing.
String? nameToLearn(StatementRow row, String title) {
  final given = _shopWords(title);
  return _bankWords(row).isEmpty || given.isEmpty || sameNames(row.shop, given) ? null : title.trim();
}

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
List<AppEntry<T>> rowCandidates<T>(StatementRow row, Iterable<AppEntry<T>> free) {
  final ranked = [
    for (final e in free)
      if ((row.cents == 0 || (e.cents < 0) == (row.cents < 0)) && _days(e.date, row.date) <= 7)
        ((e.cents == row.cents ? 0 : 1000) + _cost(row, e), e)
  ]..sort((a, b) => a.$1 - b.$1);
  return [for (final r in ranked) r.$2];
}

/// The fewest of [lines] (two or more, up to [most]) that add up to [cents].
List<AppEntry<T>>? partsOf<T>(List<AppEntry<T>> lines, int cents, int most) {
  final l = lines.take(12).toList(); // every combination is tried: 12 lines are at most 4096
  List<AppEntry<T>>? pick(int from, int left, int n) {
    if (n == 0) return left == 0 ? [] : null;
    for (var i = from; i <= l.length - n; i++) {
      final rest = pick(i + 1, left - l[i].cents, n - 1);
      if (rest != null) return [l[i], ...rest];
    }
    return null;
  }

  for (var n = 2; n <= most && n <= l.length; n++) {
    final found = pick(0, cents, n);
    if (found != null) return found;
  }
  return null;
}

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
/// date first over the whole statement. 3. One payment kept as several lines that add up to it: the same shop within
/// 3 days, or asked when they only share the day. 4. Same shop within 3 days with another amount: asked, never assumed.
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
    if (same.isNotEmpty) take(i, same.first, RowState.ok, rowNews(rows[i], same.first));
  }
  void takeParts(int i, List<AppEntry<T>> parts, RowState state) {
    used.addAll(parts);
    result[i] = RowCheck(rows[i], state, parts.first, {}, parts);
  }

  List<AppEntry<T>> free(int i, bool Function(AppEntry<T> e) test) => [
        for (final e in app)
          if (!used.contains(e) && e.paid && (e.cents < 0) == (rows[i].cents < 0) && e.cents.abs() < rows[i].cents.abs() && test(e)) e
      ];
  for (var i = 0; i < rows.length; i++) {
    if (result[i] != null) continue;
    final parts = partsOf(free(i, (e) => e.link == rows[i].link), rows[i].cents, 12);
    if (parts != null) takeParts(i, parts, RowState.ok);
  }

  final pairs = [
    for (var i = 0; i < rows.length; i++)
      if (result[i] == null)
        for (final e in app)
          if (!used.contains(e) && e.link == null && e.cents == rows[i].cents && _days(e.date, rows[i].date) <= 7)
            (i, e, _cost(rows[i], e)),
  ]..sort((a, b) => a.$3 != b.$3 ? a.$3 - b.$3 : a.$1 - b.$1);
  final alike = <int>{};
  for (final (i, e, cost) in pairs) {
    if (result[i] != null || used.contains(e)) continue;
    // No name in common: sure only when it's near and no more lines are as near than the bank has of them.
    final named = _sameShop(rows[i], e);
    final others = named ? 0 : pairs.where((p) => p.$1 == i && p.$2 != e && p.$3 == cost && !used.contains(p.$2)).length;
    final twins = others == 0 ? const <int>[] : [for (final p in pairs) if (p.$2 == e && p.$1 != i && p.$3 == cost && result[p.$1] == null) p.$1];
    final unsure = !named &&
        (_days(e.date, rows[i].date) > 3 ||
            !inPeriod(e.date) || // another month's, unless the name says it's the same
            others > twins.length);
    // all of them are there, but not which is which: the bank's name could go to the wrong one
    if (others > 0 && !unsure) alike.addAll([i, ...twins]);
    final news = rowNews(rows[i], e).difference(alike.contains(i) ? {RowNews.name, RowNews.note} : {});
    take(i, e, unsure ? RowState.maybe : (news.isEmpty ? RowState.ok : RowState.news), news);
  }

  for (var i = 0; i < rows.length; i++) {
    if (result[i] != null) continue;
    final named = partsOf(free(i, (e) => e.link == null && _days(e.date, rows[i].date) <= 3 && _sameShop(rows[i], e)), rows[i].cents, 12);
    if (named != null) takeParts(i, named, RowState.ok);
  }
  for (var i = 0; i < rows.length; i++) {
    for (final near in const [0, -1, 1]) {
      if (result[i] != null) break;
      final d = rows[i].date;
      final day = DateTime(d.year, d.month, d.day + near);
      final parts = partsOf(free(i, (e) => e.link == null && _days(e.date, day) == 0), rows[i].cents, 3);
      if (parts != null) takeParts(i, parts, RowState.maybe);
    }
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
