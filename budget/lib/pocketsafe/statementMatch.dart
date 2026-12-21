/// One movement read from the bank statement (native readStatement).
class StatementRow {
  StatementRow(this.date, this.description, this.title, this.cents);
  final DateTime date; // day only
  final String description, title;
  final int cents; // < 0 = money out

  static StatementRow fromNative(Map m) {
    final d = DateTime.utc(1970).add(Duration(days: (m["day"] as num).toInt()));
    return StatementRow(DateTime(d.year, d.month, d.day), m["description"], m["title"], (m["cents"] as num).toInt());
  }
}

/// What the app has for a day/amount/title (a Cashew transaction, kept generic so this file is testable).
class AppEntry<T> {
  AppEntry(this.item, this.date, this.cents, this.title);
  final T item;
  final DateTime date;
  final int cents;
  final String title;
}

enum RowState { ok, differs, missing }

class RowCheck<T> {
  RowCheck(this.row, this.state, [this.entry]);
  final StatementRow row;
  final RowState state;
  final AppEntry<T>? entry; // the app's version (ok / differs)
}

class StatementCheck<T> {
  StatementCheck(this.rows, this.appOnly);
  final List<RowCheck<T>> rows;
  final List<AppEntry<T>> appOnly; // in the statement's dates but not on it
}

int _days(DateTime a, DateTime b) =>
    DateTime(a.year, a.month, a.day).difference(DateTime(b.year, b.month, b.day)).inDays.abs();

String _plain(String s) => s.toLowerCase().replaceAll(RegExp(r"[^a-z0-9à-ÿ ]"), " ");

bool _sameShop(String a, String b) {
  final wa = _plain(a).split(" ").where((w) => w.length >= 3).toSet();
  final wb = _plain(b).split(" ").where((w) => w.length >= 3).toSet();
  return wa.intersection(wb).isNotEmpty;
}

/// Same amount within 3 days = recorded (ok when within a day, else the date differs);
/// same shop within 3 days with another amount = amount differs; anything else is missing from the app.
StatementCheck<T> checkStatement<T>(List<StatementRow> rows, List<AppEntry<T>> app) {
  final used = <AppEntry<T>>{};
  final result = List<RowCheck<T>?>.filled(rows.length, null);
  AppEntry<T>? closest(StatementRow r, bool Function(AppEntry<T>) ok) {
    final c = app.where((e) => !used.contains(e) && _days(e.date, r.date) <= 3 && ok(e)).toList()
      ..sort((a, b) => _days(a.date, r.date) - _days(b.date, r.date));
    return c.firstOrNull;
  }

  for (var i = 0; i < rows.length; i++) {
    final e = closest(rows[i], (e) => e.cents == rows[i].cents);
    if (e == null) continue;
    used.add(e);
    result[i] = RowCheck(rows[i], _days(e.date, rows[i].date) <= 1 ? RowState.ok : RowState.differs, e);
  }
  for (var i = 0; i < rows.length; i++) {
    if (result[i] != null) continue;
    final e = closest(rows[i], (e) => (e.cents < 0) == (rows[i].cents < 0) && _sameShop(e.title, rows[i].title));
    if (e != null) used.add(e);
    result[i] = RowCheck(rows[i], e == null ? RowState.missing : RowState.differs, e);
  }
  if (rows.isEmpty) return StatementCheck([], []);
  final first = rows.map((r) => r.date).reduce((a, b) => a.isBefore(b) ? a : b);
  final last = rows.map((r) => r.date).reduce((a, b) => a.isAfter(b) ? a : b);
  final appOnly = app
      .where((e) => !used.contains(e) && !e.date.isBefore(first) && e.date.isBefore(last.add(Duration(days: 1))))
      .toList();
  return StatementCheck(result.cast<RowCheck<T>>(), appOnly);
}
