// PocketSafe: charts and report pages (net worth, spending calendar, report, money flow, per shop,
// bill calendar, debt payoff plan). Opened from Insights; each can be switched off in Features.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:budget/pocketsafe/budgetCap.dart' show refreshMoneyFree;
import 'package:budget/colors.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart' show convertToMoney, psMask, psPrivate, pushRoute;
import 'package:budget/widgets/selectAmount.dart' show removeTrailingZeroes;
import 'package:budget/pages/objectivesListPage.dart' show getIsDifferenceOnlyLoan;
import 'package:budget/pocketsafe/analysis.dart';
import 'package:budget/pocketsafe/psForm.dart';
import 'package:budget/pocketsafe/insightsLogic.dart' show Line;
import 'package:budget/pocketsafe/features.dart';
import 'package:budget/pocketsafe/psData.dart';
import 'package:budget/pocketsafe/splitPage.dart' show askAmount;
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/framework/popupFramework.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/settingsContainers.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:budget/widgets/navigationFramework.dart' show navigatorKey;

String psMoney(BuildContext context, double v, {bool mask = true}) =>
    convertToMoney(mask: mask, Provider.of<AllWallets>(context, listen: false), v);

/// For notifications and other places without a widget context.
String psMoneyNoContext(double v) {
  final c = navigatorKey.currentContext;
  return c == null ? psPrivate ? psMask : "€" + v.toStringAsFixed(2) : psMoney(c, v);
}

/// Chart touch tooltips: money with 2 decimals (the library would show the raw number). [title] (x) goes on top
/// once, [name] (line index) before each value.
LineTouchData psLineTouch(BuildContext context, {String Function(int x)? title, String Function(int bar)? name}) => LineTouchData(
      touchTooltipData: LineTouchTooltipData(
        fitInsideHorizontally: true,
        fitInsideVertically: true,
        maxContentWidth: 280,
        tooltipRoundedRadius: 8,
        getTooltipColor: (_) => Colors.black.withOpacity(0.85),
        getTooltipItems: (spots) => [
          for (final (i, s) in spots.indexed)
            LineTooltipItem(
              (i == 0 && title != null ? title(s.x.round()) + "\n" : "") +
                  (name == null ? "" : name(s.barIndex) + ": ") +
                  psMoney(context, s.y),
              TextStyle(color: Color.lerp(s.bar.color ?? Colors.white, Colors.white, 0.35), fontWeight: FontWeight.bold, fontSize: 13),
            )
        ],
      ),
    );

Widget psHeader(String key) => Padding(
      padding: const EdgeInsetsDirectional.only(start: 20, end: 20, top: 18, bottom: 6),
      child: TextFont(text: key.tr(), fontSize: 18, fontWeight: FontWeight.bold, maxLines: 2),
    );

/// A month chooser: ‹ December 2026 ›
class MonthPicker extends StatelessWidget {
  const MonthPicker({super.key, required this.month, required this.onChanged, this.year = false});
  final DateTime month;
  final bool year;
  final ValueChanged<DateTime> onChanged;
  @override
  Widget build(BuildContext context) => Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        IconButton(
            icon: Icon(Icons.chevron_left_rounded),
            onPressed: () => onChanged(year ? DateTime(month.year - 1) : DateTime(month.year, month.month - 1))),
        TextFont(
            text: year ? "${month.year}" : DateFormat.yMMMM(context.locale.toString()).format(month),
            fontSize: 17,
            fontWeight: FontWeight.bold),
        IconButton(
            icon: Icon(Icons.chevron_right_rounded),
            onPressed: () => onChanged(year ? DateTime(month.year + 1) : DateTime(month.year, month.month + 1))),
      ]);
}

// ---------- Net worth ----------

class NetWorthChart extends StatelessWidget {
  const NetWorthChart({super.key, required this.points});
  final List<(DateTime, double)> points;
  @override
  Widget build(BuildContext context) {
    if (points.length < 2) return SizedBox.shrink();
    final color = Theme.of(context).colorScheme.primary;
    final ys = points.map((p) => p.$2);
    final lo = ys.reduce(math.min), hi = ys.reduce(math.max);
    final pad = (hi - lo).abs() * 0.15 + 1;
    return SizedBox(
      height: 190,
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: 8, end: 20, top: 10),
        child: LineChart(LineChartData(
          minY: lo - pad,
          maxY: hi + pad,
          gridData: FlGridData(show: false),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            topTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
            leftTitles: AxisTitles(
                sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 52,
                    getTitlesWidget: (v, m) => v == m.min || v == m.max
                        ? SizedBox.shrink()
                        : Text(psPrivate ? psMask : NumberFormat.compact().format(v), style: TextStyle(fontSize: 11)))),
            bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                    showTitles: true,
                    interval: 1,
                    getTitlesWidget: (v, m) {
                      final i = v.round();
                      if (i < 0 || i >= points.length || (points.length > 6 && i.isOdd)) return SizedBox.shrink();
                      return Text(DateFormat.MMM(context.locale.toString()).format(points[i].$1), style: TextStyle(fontSize: 11));
                    })),
          ),
          lineTouchData: psLineTouch(context,
              title: (x) => x >= 0 && x < points.length ? DateFormat.yMMM(context.locale.toString()).format(points[x].$1) : ""),
          lineBarsData: [
            LineChartBarData(
              spots: [for (int i = 0; i < points.length; i++) FlSpot(i.toDouble(), points[i].$2)],
              isCurved: true,
              preventCurveOverShooting: true,
              color: color,
              barWidth: 3,
              dotData: FlDotData(show: false),
              belowBarData: BarAreaData(show: true, color: color.withOpacity(0.15)),
            ),
          ],
        )),
      ),
    );
  }
}

// ---------- Spending calendar (heatmap) ----------

class SpendingHeatmap extends StatelessWidget {
  const SpendingHeatmap({super.key, required this.month, required this.daily, this.lines = const []});
  final DateTime month;
  final Map<int, double> daily;
  final Iterable<Line> lines; // spending lines, for the day sheet

  void _openDay(BuildContext context, int d) {
    final day = [
      for (final l in lines)
        if (l.amount < 0 && l.date.year == month.year && l.date.month == month.month && l.date.day == d) l
    ]..sort((a, b) => a.amount.compareTo(b.amount));
    openBottomSheet(
      context,
      PopupFramework(
        title: DateFormat.yMMMMEEEEd(context.locale.toString()).format(DateTime(month.year, month.month, d)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextFont(
              text: day.isEmpty ? "ps-nospend-day".tr() : "ps-day-total".tr(namedArgs: {"amount": psMoney(context, daily[d] ?? 0)}),
              fontSize: 20,
              fontWeight: FontWeight.bold,
              textAlign: TextAlign.center,
              maxLines: 2),
          SizedBox(height: 8),
          for (final l in day)
            ListTile(
              dense: true,
              title: Text(l.title.isEmpty ? (l.category ?? "") : l.title),
              subtitle: l.category == null || l.title.isEmpty ? null : Text(l.category!),
              trailing: Text(psMoney(context, -l.amount), style: TextStyle(fontWeight: FontWeight.bold)),
            ),
        ]),
      ),
    );
  }
  @override
  Widget build(BuildContext context) {
    final days = DateTime(month.year, month.month + 1, 0).day;
    final firstWeekday = DateTime(month.year, month.month, 1).weekday; // 1 = Monday
    final maxV = daily.values.fold(0.0, math.max);
    final today = DateTime.now();
    final scheme = Theme.of(context).colorScheme;
    return Center(child: ConstrainedBox(constraints: BoxConstraints(maxWidth: 520), child: Padding(
      padding: const EdgeInsetsDirectional.symmetric(horizontal: 16),
      child: Column(children: [
        Row(children: [
          for (int i = 0; i < 7; i++)
            Expanded(
                child: Center(
                    child: Text(DateFormat.E(context.locale.toString()).format(DateTime(2024, 1, 1 + i)).substring(0, 1),
                        style: TextStyle(fontSize: 12, color: getColor(context, "textLight"))))),
        ]),
        SizedBox(height: 4),
        GridView.count(
          crossAxisCount: 7,
          shrinkWrap: true,
          physics: NeverScrollableScrollPhysics(),
          mainAxisSpacing: 4,
          crossAxisSpacing: 4,
          childAspectRatio: 1.3,
          children: [
            for (int i = 1; i < firstWeekday; i++) SizedBox.shrink(),
            for (int d = 1; d <= days; d++)
              Builder(builder: (context) {
                final v = daily[d] ?? 0;
                final future = DateTime(month.year, month.month, d).isAfter(today);
                final t = maxV == 0 ? 0.0 : (v / maxV).clamp(0.0, 1.0);
                return GestureDetector(
                  onTap: future ? null : () => _openDay(context, d),
                  child: Container(
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: future
                          ? Colors.transparent
                          : v == 0
                              ? Colors.green.withOpacity(0.18)
                              : Color.lerp(scheme.secondaryContainer, Colors.redAccent, t),
                      borderRadius: BorderRadius.circular(6),
                      border: future ? Border.all(color: scheme.secondaryContainer) : null,
                    ),
                    child: Text("$d", style: TextStyle(fontSize: 12)),
                  ),
                );
              }),
          ],
        ),
      ]),
    )));
  }
}

// ---------- Report (month / year) ----------

class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key});
  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  DateTime month = DateTime(DateTime.now().year, DateTime.now().month);
  bool year = false;
  PsData? data;

  @override
  void initState() {
    super.initState();
    psData().then((d) => mounted ? setState(() => data = d) : null);
  }

  Widget bars(List<Total> items, double max) => Column(children: [
        for (final t in items.take(8))
          Padding(
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 20, vertical: 5),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: TextFont(text: t.name, fontSize: 15)),
                TextFont(text: psMoney(context, t.amount), fontSize: 15, fontWeight: FontWeight.bold),
              ]),
              SizedBox(height: 3),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(value: max == 0 ? 0 : t.amount / max, minHeight: 7),
              ),
            ]),
          ),
      ]);

  @override
  Widget build(BuildContext context) {
    final d = data;
    final from = year ? DateTime(month.year) : month;
    final to = year ? DateTime(month.year + 1) : DateTime(month.year, month.month + 1);
    final prevFrom = year ? DateTime(month.year - 1) : DateTime(month.year, month.month - 1);
    final r = d == null ? null : report(d.spending, from, to, prevFrom);
    return PageFramework(
      title: "ps-f-reports".tr(),
      dragDownToDismiss: true,
      horizontalPaddingConstrained: true,
      listWidgets: [
        Center(
          child: SegmentedButton<bool>(
            segments: [
              ButtonSegment(value: false, label: Text("ps-month".tr())),
              ButtonSegment(value: true, label: Text("ps-year".tr())),
            ],
            selected: {year},
            onSelectionChanged: (s) => setState(() => year = s.first),
          ),
        ),
        MonthPicker(month: month, year: year, onChanged: (m) => setState(() => month = m)),
        if (r == null) Center(child: CircularProgressIndicator()),
        if (r != null) ...[
          Padding(
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 20, vertical: 6),
            child: Row(children: [
              for (final (k, v, c) in [
                ("ps-in", r.income, Colors.green),
                ("ps-out", r.spent, Colors.redAccent),
                ("ps-rep-saved", r.saved, Theme.of(context).colorScheme.primary),
              ])
                Expanded(
                  child: Column(children: [
                    TextFont(text: k.tr(), fontSize: 14, textColor: getColor(context, "textLight")),
                    TextFont(text: psMoney(context, v), fontSize: 18, fontWeight: FontWeight.bold, textColor: c),
                  ]),
                ),
            ]),
          ),
          if (r.prevSpent > 0)
            Padding(
              padding: const EdgeInsetsDirectional.symmetric(horizontal: 20),
              child: TextFont(
                  text: "ps-report-vs".tr(namedArgs: {
                    "pct": "${r.spent >= r.prevSpent ? "+" : ""}${((r.spent / r.prevSpent - 1) * 100).round()}%",
                    "amount": psMoney(context, r.prevSpent),
                  }),
                  fontSize: 14,
                  maxLines: 2),
            ),
          psHeader("ps-report-cats"),
          bars(r.categories, r.categories.isEmpty ? 0 : r.categories.first.amount),
          psHeader("ps-report-shops"),
          bars(r.shops, r.shops.isEmpty ? 0 : r.shops.first.amount),
        ],
        SizedBox(height: 40),
      ],
    );
  }
}

// ---------- Money flow ----------

class MoneyFlowPage extends StatefulWidget {
  const MoneyFlowPage({super.key});
  @override
  State<MoneyFlowPage> createState() => _MoneyFlowPageState();
}

class _MoneyFlowPageState extends State<MoneyFlowPage> {
  DateTime month = DateTime(DateTime.now().year, DateTime.now().month);
  PsData? data;
  @override
  void initState() {
    super.initState();
    psData().then((d) => mounted ? setState(() => data = d) : null);
  }

  @override
  Widget build(BuildContext context) {
    final d = data;
    final lines = d?.spending.where((l) => l.date.year == month.year && l.date.month == month.month).toList() ?? [];
    final ins = perCategory(lines, income: true), outs = perCategory(lines);
    final inTotal = ins.fold(0.0, (a, t) => a + t.amount), outTotal = outs.fold(0.0, (a, t) => a + t.amount);
    final right = [...outs.take(7), if (outs.length > 7) Total("ps-others".tr(), outs.skip(7).fold(0.0, (a, t) => a + t.amount), 0)];
    if (inTotal > outTotal) right.add(Total("ps-rep-saved".tr(), inTotal - outTotal, 0));
    final left = [...ins.take(5), if (ins.length > 5) Total("ps-others".tr(), ins.skip(5).fold(0.0, (a, t) => a + t.amount), 0)];
    if (outTotal > inTotal) left.add(Total("ps-from-savings".tr(), outTotal - inTotal, 0));
    return PageFramework(
      title: "ps-f-moneyFlow".tr(),
      dragDownToDismiss: true,
      horizontalPaddingConstrained: true,
      listWidgets: [
        MonthPicker(month: month, onChanged: (m) => setState(() => month = m)),
        if (d == null) Center(child: CircularProgressIndicator()),
        if (d != null && (left.isEmpty || right.isEmpty))
          Padding(padding: const EdgeInsets.all(20), child: TextFont(text: "ps-ins-none".tr(), maxLines: 3)),
        if (d != null && left.isNotEmpty && right.isNotEmpty)
          Padding(
            padding: const EdgeInsets.all(16),
            child: SizedBox(
              height: math.max(320.0, 48.0 * math.max(left.length, right.length)),
              child: CustomPaint(
                painter: _FlowPainter(left, right, Theme.of(context).colorScheme, (v) => psMoney(context, v),
                    Theme.of(context).textTheme.bodyMedium!.color!),
                size: Size.infinite,
              ),
            ),
          ),
        SizedBox(height: 40),
      ],
    );
  }
}

class _FlowPainter extends CustomPainter {
  _FlowPainter(this.left, this.right, this.scheme, this.money, this.textColor);
  final List<Total> left, right;
  final ColorScheme scheme;
  final String Function(double) money;
  final Color textColor;
  static const palette = [
    Color(0xFF5B8DEF), Color(0xFFEF6F6C), Color(0xFF4CB782), Color(0xFFF2B134),
    Color(0xFF9B6EF3), Color(0xFF2EC4B6), Color(0xFFE9724C), Color(0xFF8D99AE), Color(0xFF6A994E),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (left.isEmpty || right.isEmpty) return;
    const gap = 6.0, barW = 14.0, minH = 30.0; // minH: room for a two-line label
    final labelW = size.width * 0.28;
    final xl = labelW, xr = size.width - labelW - barW;
    // each side: every block gets minH, the rest of the height is shared by amount
    List<Rect> blocks(List<Total> items, double x) {
      final sum = items.fold(0.0, (a, t) => a + t.amount);
      final free = size.height - gap * (items.length - 1) - minH * items.length;
      double y = 0;
      return [
        for (final t in items)
          () {
            final h = minH + (free > 0 && sum > 0 ? free * t.amount / sum : 0);
            final r = Rect.fromLTWH(x, y, barW, h);
            y += h + gap;
            return r;
          }()
      ];
    }

    final lb = blocks(left, xl), rb = blocks(right, xr);
    // bands: left blocks flow into the right blocks in order; each end is as thick as its share of its block
    double li = 0, ri = 0;
    int a = 0, b = 0;
    double leftLeft = left.isEmpty ? 0 : left[0].amount, rightLeft = right.isEmpty ? 0 : right[0].amount;
    while (a < left.length && b < right.length) {
      final take = math.min(leftLeft, rightLeft);
      final hL = left[a].amount == 0 ? 0.0 : lb[a].height * take / left[a].amount;
      final hR = right[b].amount == 0 ? 0.0 : rb[b].height * take / right[b].amount;
      final y0 = lb[a].top + li, y1 = rb[b].top + ri;
      final path = Path()
        ..moveTo(xl + barW, y0)
        ..cubicTo((xl + xr) / 2, y0, (xl + xr) / 2, y1, xr, y1)
        ..lineTo(xr, y1 + hR)
        ..cubicTo((xl + xr) / 2, y1 + hR, (xl + xr) / 2, y0 + hL, xl + barW, y0 + hL)
        ..close();
      canvas.drawPath(path, Paint()..color = palette[b % palette.length].withOpacity(0.35));
      li += hL;
      ri += hR;
      leftLeft -= take;
      rightLeft -= take;
      if (leftLeft <= 0.0001) {
        a++;
        li = 0;
        if (a < left.length) leftLeft = left[a].amount;
      }
      if (rightLeft <= 0.0001) {
        b++;
        ri = 0;
        if (b < right.length) rightLeft = right[b].amount;
      }
    }
    void label(String text, String amount, Rect r, bool isLeft) {
      final tp = TextPainter(
        text: TextSpan(children: [
          TextSpan(text: "$text\n", style: TextStyle(fontSize: 12, color: textColor)),
          TextSpan(text: amount, style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: textColor)),
        ]),
        textDirection: ui.TextDirection.ltr,
        maxLines: 2,
        ellipsis: "…",
      )..layout(maxWidth: labelW - 8);
      tp.paint(canvas, Offset(isLeft ? r.left - tp.width - 6 : r.right + 6, r.center.dy - tp.height / 2));
    }

    for (int i = 0; i < left.length; i++) {
      canvas.drawRRect(RRect.fromRectAndRadius(lb[i], Radius.circular(3)), Paint()..color = scheme.primary);
      label(left[i].name, money(left[i].amount), lb[i], true);
    }
    for (int i = 0; i < right.length; i++) {
      canvas.drawRRect(RRect.fromRectAndRadius(rb[i], Radius.circular(3)), Paint()..color = palette[i % palette.length]);
      label(right[i].name, money(right[i].amount), rb[i], false);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

// ---------- Per shop ----------

class PerShopPage extends StatefulWidget {
  const PerShopPage({super.key});
  @override
  State<PerShopPage> createState() => _PerShopPageState();
}

class _PerShopPageState extends State<PerShopPage> {
  int months = 1;
  PsData? data;
  @override
  void initState() {
    super.initState();
    psData().then((d) => mounted ? setState(() => data = d) : null);
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final from = DateTime(now.year, now.month - months + 1);
    final shops = data == null ? <Total>[] : perShop(data!.spending.where((l) => !l.date.isBefore(from)));
    final max = shops.isEmpty ? 0.0 : shops.first.amount;
    return PageFramework(
      title: "ps-f-perShop".tr(),
      dragDownToDismiss: true,
      horizontalPaddingConstrained: true,
      listWidgets: [
        Center(
          child: SegmentedButton<int>(
            segments: [
              ButtonSegment(value: 1, label: Text("ps-month".tr())),
              ButtonSegment(value: 3, label: Text("ps-3-months".tr())),
              ButtonSegment(value: 12, label: Text("ps-year".tr())),
            ],
            selected: {months},
            onSelectionChanged: (s) => setState(() => months = s.first),
          ),
        ),
        if (data == null) Center(child: CircularProgressIndicator()),
        for (final t in shops.take(40))
          Padding(
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 20, vertical: 6),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: TextFont(text: t.name, fontSize: 15)),
                TextFont(text: "${t.count}× · ", fontSize: 13, textColor: getColor(context, "textLight")),
                TextFont(text: psMoney(context, t.amount), fontSize: 15, fontWeight: FontWeight.bold),
              ]),
              SizedBox(height: 3),
              ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: max == 0 ? 0 : t.amount / max, minHeight: 6)),
            ]),
          ),
        SizedBox(height: 40),
      ],
    );
  }
}

// ---------- Bill calendar ----------

/// Bills, subscriptions and paydays falling in [month] (repeating ones counted every time), by day.
Map<int, List<Transaction>> billsByDay(List<Transaction> all, DateTime month) {
  final out = <int, List<Transaction>>{};
  final end = DateTime(month.year, month.month + 1);
  for (final t in all) {
    if (t.paid || t.skipPaid == true) continue;
    if (![TransactionSpecialType.upcoming, TransactionSpecialType.subscription, TransactionSpecialType.repetitive].contains(t.type)) continue;
    DateTime d = t.dateCreated;
    for (int i = 0; i < 400 && d.isBefore(end); i++) {
      if (!d.isBefore(month)) (out[d.day] ??= []).add(t);
      if (t.type == TransactionSpecialType.upcoming) break;
      final n = t.periodLength ?? 1;
      d = switch (t.reoccurrence) {
        BudgetReoccurence.daily => d.add(Duration(days: n)),
        BudgetReoccurence.weekly => d.add(Duration(days: 7 * n)),
        BudgetReoccurence.yearly => DateTime(d.year + n, d.month, d.day),
        _ => DateTime(d.year, d.month + n, d.day),
      };
    }
  }
  return out;
}

final _mbRef = RegExp(r"(?:entidade|ent\.?)\s*:?\s*(\d{5}).*?(?:refer[eê]ncia|ref\.?)\s*:?\s*([\d ]{9,11})", caseSensitive: false, dotAll: true);

class BillCalendarPage extends StatefulWidget {
  const BillCalendarPage({super.key});
  @override
  State<BillCalendarPage> createState() => _BillCalendarPageState();
}

class _BillCalendarPageState extends State<BillCalendarPage> {
  DateTime month = DateTime(DateTime.now().year, DateTime.now().month);
  PsData? data;
  int? selected;
  @override
  void initState() {
    super.initState();
    psData().then((d) => mounted ? setState(() => data = d) : null);
  }

  @override
  Widget build(BuildContext context) {
    final bills = data == null ? <int, List<Transaction>>{} : billsByDay(data!.all, month);
    final days = DateTime(month.year, month.month + 1, 0).day;
    final firstWeekday = DateTime(month.year, month.month, 1).weekday;
    final scheme = Theme.of(context).colorScheme;
    final sel = selected == null ? <Transaction>[] : bills[selected] ?? [];
    return PageFramework(
      title: "ps-f-billCalendar".tr(),
      dragDownToDismiss: true,
      horizontalPaddingConstrained: true,
      listWidgets: [
        MonthPicker(month: month, onChanged: (m) => setState(() {
              month = m;
              selected = null;
            })),
        Center(child: ConstrainedBox(constraints: BoxConstraints(maxWidth: 700), child: Padding(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 12),
          child: Column(children: [
            Row(children: [
              for (int i = 0; i < 7; i++)
                Expanded(
                    child: Center(
                        child: Text(DateFormat.E(context.locale.toString()).format(DateTime(2024, 1, 1 + i)).substring(0, 1),
                            style: TextStyle(fontSize: 12, color: getColor(context, "textLight"))))),
            ]),
            SizedBox(height: 4),
            GridView.count(
            crossAxisCount: 7,
            shrinkWrap: true,
            physics: NeverScrollableScrollPhysics(),
            mainAxisSpacing: 4,
            crossAxisSpacing: 4,
            childAspectRatio: 1.1,
            children: [
              for (int i = 1; i < firstWeekday; i++) SizedBox.shrink(),
              for (int d = 1; d <= days; d++)
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => setState(() => selected = d),
                  child: Container(
                    decoration: BoxDecoration(
                      color: selected == d ? scheme.primaryContainer : scheme.secondaryContainer.withOpacity(0.5),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    padding: const EdgeInsets.all(4),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text("$d", style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                      Spacer(),
                      Wrap(spacing: 2, runSpacing: 2, children: [
                        for (final t in (bills[d] ?? []).take(4))
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(shape: BoxShape.circle, color: t.income ? Colors.green : Colors.redAccent),
                          ),
                      ]),
                    ]),
                  ),
                ),
            ],
          ),
          ]),
        ))),
        if (selected != null) ...[
          psHeader("ps-bills-day"),
          if (sel.isEmpty) Padding(padding: const EdgeInsetsDirectional.symmetric(horizontal: 20), child: Text("ps-bills-none".tr())),
          for (final t in sel)
            Builder(builder: (context) {
              final m = psOn("mbRefs") ? _mbRef.firstMatch(t.note) : null;
              return ListTile(
                leading: Icon(t.income ? Icons.south_west_rounded : Icons.north_east_rounded, color: t.income ? Colors.green : Colors.redAccent),
                title: Text(t.name),
                subtitle: m == null ? null : Text("Ent. ${m.group(1)} · Ref. ${m.group(2)!.replaceAll(" ", "")}"),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (m != null)
                    IconButton(
                      tooltip: "ps-copy-ref".tr(),
                      icon: Icon(Icons.copy_rounded),
                      onPressed: () => Clipboard.setData(ClipboardData(text: "${m.group(1)} ${m.group(2)!.replaceAll(" ", "")}")),
                    ),
                  Text(psMoney(context, t.amount), style: TextStyle(fontWeight: FontWeight.bold)),
                ]),
              );
            }),
          if (psOn("mbRefs"))
            Padding(
              padding: const EdgeInsetsDirectional.symmetric(horizontal: 20, vertical: 8),
              child: TextFont(text: "ps-mb-hint".tr(), fontSize: 13, maxLines: 3, textColor: getColor(context, "textLight")),
            ),
        ],
        SizedBox(height: 40),
      ],
    );
  }
}

// ---------- Debt payoff plan ----------

/// What's still owed on a loan (positive), the same way the loan cards count it.
Future<double> loanRemaining(AllWallets aw, Objective o) async {
  final done = await database.watchTotalTowardsObjective(aw, o).first ?? 0;
  final linked = await database.watchTotalAmountObjectiveLoan(aw, o).first ?? 0;
  double target = linked;
  if (!getIsDifferenceOnlyLoan(o)) target += o.amount * (o.income ? -1 : 1);
  final total = (done - linked) * -1;
  return (target - total).abs();
}

Map<String, dynamic> _terms() => Map<String, dynamic>.from(appStateSettings["psDebtTerms"] ?? {});

class DebtPlannerPage extends StatefulWidget {
  const DebtPlannerPage({super.key});
  @override
  State<DebtPlannerPage> createState() => _DebtPlannerPageState();
}

class _DebtPlannerPageState extends State<DebtPlannerPage> {
  List<(Objective, double)>? debts;
  double extra = 0;

  @override
  void initState() {
    super.initState();
    extra = ((appStateSettings["psDebtExtra"] ?? 0) as num).toDouble();
    _load();
  }

  Future _load() async {
    final aw = Provider.of<AllWallets>(context, listen: false);
    final loans = (await database.getAllObjectives(objectiveType: ObjectiveType.loan, isArchived: false)).where((o) => o.income == false);
    final out = <(Objective, double)>[];
    for (final o in loans) {
      final r = await loanRemaining(aw, o);
      if (r > 0.005) out.add((o, r));
    }
    if (mounted) setState(() => debts = out);
  }

  /// The chart colour of a debt: chosen here, else the loan's own colour, else one from the palette.
  Color _color(Objective o, int i) {
    final c = _terms()[o.objectivePk]?["color"];
    if (c is int) return Color(c);
    if (o.colour != null) return HexColor(o.colour);
    final p = selectableColors(context);
    return p[(i * 3) % p.length];
  }

  /// The month payment of a debt: from its "pay off by" date when it has one, else the payment chosen.
  double _pay(Map? t, double remaining) {
    final by = DateTime.tryParse((t?["by"] ?? "").toString());
    if (by != null) return paymentToClear(remaining, ((t?["rate"] ?? 0) as num).toDouble(), monthsUntil(by, DateTime.now()));
    return ((t?["pay"] ?? (remaining / 24).ceilToDouble()) as num).toDouble();
  }

  Future _edit(Objective o, double remaining) async {
    final t = Map<String, dynamic>.from(_terms()[o.objectivePk] ?? {});
    final now = DateTime.now();
    final v = await psForm(
      context,
      title: "ps-debt-how".tr(namedArgs: {"name": o.name}),
      // delete = back to the default terms
      onDelete: t.isEmpty
          ? null
          : () async {
              await updateSettings("psDebtTerms", _terms()..remove(o.objectivePk), updateGlobalState: false);
              if (mounted) setState(() {});
            },
      fields: [
        PsField.number("rate", "ps-debt-rate".tr(namedArgs: {"name": o.name}),
            initial: ((t["rate"] ?? 0) as num).toDouble(), suffix: "%", icon: Icons.percent_rounded),
        PsField.choice("how", "ps-debt-how-q".tr(),
            initial: t["by"] != null ? "date" : "pay",
            options: [("pay", "ps-debt-how-pay".tr()), ("date", "ps-debt-how-date".tr())]),
        PsField.money("pay", "ps-debt-pay".tr(namedArgs: {"name": o.name}),
            initial: _pay(t, remaining), icon: Icons.payments_rounded, showIf: (v) => v["how"] == "pay"),
        PsField.color("color", "ps-debt-color".tr(),
            colors: selectableColors(context), initial: _color(o, (debts ?? []).indexWhere((d) => d.$1.objectivePk == o.objectivePk)).value),
        PsField.date("by", "ps-debt-by".tr(),
            initial: DateTime.tryParse((t["by"] ?? "").toString()) ?? DateTime(now.year + 2, now.month, now.day),
            first: DateTime(now.year, now.month + 1, now.day),
            last: DateTime(now.year + 50),
            icon: Icons.event_rounded,
            showIf: (v) => v["how"] == "date"),
      ],
    );
    if (v == null || !mounted) return;
    final Map<String, dynamic> next = {"rate": v["rate"] ?? 0, "color": v["color"]};
    if (v["how"] == "date") {
      final DateTime by = v["by"];
      next["by"] = DateTime(by.year, by.month, by.day).toIso8601String().substring(0, 10);
    } else {
      next["pay"] = v["pay"];
    }
    await updateSettings("psDebtTerms", {..._terms(), o.objectivePk: next}, updateGlobalState: false);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final ds = debts;
    final terms = _terms();
    final list = [
      for (final (o, r) in ds ?? <(Objective, double)>[])
        Debt(o.name, r, ((terms[o.objectivePk]?["rate"] ?? 0) as num).toDouble(), _pay(terms[o.objectivePk], r))
    ];
    final snow = list.isEmpty ? null : payoff(list, extra);
    final aval = list.isEmpty ? null : payoff(list, extra, avalanche: true);
    final bool avalanche = appStateSettings["psDebtAvalanche"] == true;
    final plan = avalanche ? aval : snow;
    // the month each debt is paid off in the chosen plan (null = never)
    int? paidOffMonth(int i) {
      final s = plan?.perDebt.elementAtOrNull(i);
      if (s == null) return null;
      final m = s.indexWhere((v) => v <= 0.005);
      return m < 0 ? null : m + 1;
    }
    final debtList = ds ?? <(Objective, double)>[];
    String when(PayoffPlan? p) => p?.months == null
        ? "ps-debt-never".tr()
        : DateFormat.yMMMM(context.locale.toString()).format(DateTime(DateTime.now().year, DateTime.now().month + p!.months!));
    return PageFramework(
      title: "ps-f-debtPlanner".tr(),
      dragDownToDismiss: true,
      horizontalPaddingConstrained: true,
      listWidgets: [
        Padding(padding: const EdgeInsetsDirectional.all(18), child: TextFont(text: "ps-debt-intro".tr(), fontSize: 15, maxLines: 6)),
        if (ds == null) Center(child: CircularProgressIndicator()),
        if (ds != null && ds.isEmpty) Padding(padding: const EdgeInsets.all(20), child: TextFont(text: "ps-debt-none".tr(), maxLines: 3)),
        for (final (i, (o, r)) in debtList.indexed)
          ListTile(
            leading: Icon(Icons.circle, color: _color(o, i), size: 18),
            title: Text(o.name),
            subtitle: Text("ps-debt-terms".tr(namedArgs: {
                  "rate": removeTrailingZeroes(((terms[o.objectivePk]?["rate"] ?? 0) as num).toString()),
                  "pay": psMoney(context, _pay(terms[o.objectivePk], r)),
                }) +
                (DateTime.tryParse((terms[o.objectivePk]?["by"] ?? "").toString()) == null
                    ? ""
                    : " · " +
                        "ps-debt-until".tr(namedArgs: {
                          "date": DateFormat.yMMMM(context.locale.toString())
                              .format(DateTime.parse(terms[o.objectivePk]!["by"]))
                        }))),
            trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(psMoney(context, r), style: TextStyle(fontWeight: FontWeight.bold)),
              Text(
                  paidOffMonth(i) == null
                      ? "ps-debt-never".tr()
                      : DateFormat.yMMM(context.locale.toString())
                          .format(DateTime(DateTime.now().year, DateTime.now().month + paidOffMonth(i)!)),
                  style: TextStyle(fontSize: 12)),
            ]),
            onTap: () => _edit(o, r),
          ),
        if (list.isNotEmpty) ...[
          ListTile(
            leading: Icon(Icons.add_card_rounded),
            title: Text("ps-debt-extra".tr()),
            trailing: Text(psMoney(context, extra), style: TextStyle(fontWeight: FontWeight.bold)),
            onTap: () async {
              final a = await askAmount(context, "ps-debt-extra".tr(), initial: extra);
              if (a == null) return;
              await updateSettings("psDebtExtra", a, updateGlobalState: false);
              setState(() => extra = a);
            },
          ),
          psHeader("ps-debt-result"),
          for (final (k, p, a) in [("ps-debt-snowball", snow, false), ("ps-debt-avalanche", aval, true)])
            ListTile(
              leading: Icon(avalanche == a ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded),
              title: Text(k.tr()),
              subtitle: Text("ps-debt-plan".tr(namedArgs: {"date": when(p), "interest": psMoney(context, p?.interest ?? 0)})),
              onTap: () async {
                await updateSettings("psDebtAvalanche", a, updateGlobalState: false);
                setState(() {});
              },
            ),
          SizedBox(
            height: 200,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: 8, end: 20, top: 10),
              child: LineChart(LineChartData(
                gridData: FlGridData(show: false),
                borderData: FlBorderData(show: false),
                titlesData: FlTitlesData(
                  topTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  rightTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 48,
                          getTitlesWidget: (v, m) => Text(psPrivate ? psMask : NumberFormat.compact().format(v), style: TextStyle(fontSize: 11)))),
                  bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 24,
                          interval: math.max(1, ((plan?.remaining.length ?? 6) / 6).ceilToDouble()),
                          getTitlesWidget: (v, m) => Text("${v.round()}m", style: TextStyle(fontSize: 11)))),
                ),
                lineTouchData: psLineTouch(context,
                    title: (x) => DateFormat.yMMM(context.locale.toString()).format(DateTime(DateTime.now().year, DateTime.now().month + x)),
                    name: (i) => i < debtList.length ? debtList[i].$1.name : ""),
                lineBarsData: [
                  // one line per debt, in its colour, ending on the month it is paid off
                  for (final (i, d) in list.indexed)
                    LineChartBarData(
                      spots: [
                        FlSpot(0, d.balance),
                        for (int m = 0; m < (plan?.perDebt.elementAtOrNull(i)?.length ?? 0); m++)
                          if (m == 0 || plan!.perDebt[i][m - 1] > 0.005) FlSpot(m + 1.0, plan!.perDebt[i][m])
                      ],
                      color: _color(debtList[i].$1, i),
                      barWidth: 3,
                      dotData: FlDotData(show: false),
                    ),
                ],
              )),
            ),
          ),
        ],
        SizedBox(height: 40),
      ],
    );
  }
}

void openPsPage(BuildContext context, Widget page) => pushRoute(context, page);

/// Settings → Budgets row for the debt plan, and a payday choice for "left to spend".
List<Widget> psBudgetsRows(BuildContext context) => [
      if (psOn("debtPlanner"))
        SettingsContainer(
          icon: Icons.trending_down_rounded,
          title: "ps-f-debtPlanner".tr(),
          description: "ps-f-debtPlanner-desc".tr(),
          afterWidget: Icon(Icons.chevron_right_rounded),
          onTap: () => pushRoute(context, DebtPlannerPage()),
        ),
      if (psOn("leftToSpend") || psOn("budgetCap"))
        StatefulBuilder(
          builder: (context, setState) => SettingsContainer(
            icon: Icons.event_available_rounded,
            title: "ps-payday".tr(),
            description: (appStateSettings["psPayday"] ?? 0) == 0
                ? "ps-payday-end".tr()
                : "ps-payday-day".tr(namedArgs: {"day": "${appStateSettings["psPayday"]}"}),
            onTap: () async {
              int? picked;
              await openBottomSheet(
                context,
                PopupFramework(
                  title: "ps-payday".tr(),
                  child: Wrap(spacing: 6, runSpacing: 6, children: [
                    for (int d = 0; d <= 31; d++)
                      ChoiceChip(
                        label: Text(d == 0 ? "ps-payday-end-short".tr() : "$d"),
                        selected: (appStateSettings["psPayday"] ?? 0) == d,
                        onSelected: (_) {
                          picked = d;
                          Navigator.pop(context);
                        },
                      ),
                  ]),
                ),
              );
              if (picked == null) return;
              await updateSettings("psPayday", picked, updateGlobalState: false);
              refreshMoneyFree();
              setState(() {});
            },
          ),
        ),
    ];
