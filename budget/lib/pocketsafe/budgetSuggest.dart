// PocketSafe: a new budget suggests its amount: the monthly average of the last 3 full months.
import 'package:budget/database/tables.dart';
import 'package:budget/pocketsafe/analysisPages.dart' show psMoney;
import 'package:budget/pocketsafe/psData.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// Pure: monthly average spent in [categoryPks] (null/empty = all) over the 3 months before [now]'s month.
double suggestedBudget(Iterable<Transaction> all, List<String>? categoryPks, DateTime now) {
  final from = DateTime(now.year, now.month - 3), to = DateTime(now.year, now.month);
  double sum = 0;
  for (final t in all) {
    if (!t.paid || t.income || t.amount >= 0 || t.categoryFk == "0" || t.objectiveLoanFk != null) continue;
    if (t.type == TransactionSpecialType.credit || t.type == TransactionSpecialType.debt) continue;
    if (t.dateCreated.isBefore(from) || !t.dateCreated.isBefore(to)) continue;
    if ((categoryPks ?? []).isNotEmpty && !categoryPks!.contains(t.categoryFk)) continue;
    sum -= t.amount;
  }
  return (sum / 3).roundToDouble();
}

class BudgetSuggestion extends StatelessWidget {
  const BudgetSuggestion({super.key, required this.categoryPks, required this.onPick});
  final List<String>? categoryPks;
  final ValueChanged<double> onPick;
  @override
  Widget build(BuildContext context) => FutureBuilder<PsData>(
        future: psData(),
        builder: (context, s) {
          final v = s.data == null ? 0.0 : suggestedBudget(s.data!.all, categoryPks, DateTime.now());
          if (v <= 0) return SizedBox.shrink();
          return Padding(
            padding: const EdgeInsetsDirectional.only(start: 18, end: 18, bottom: 6),
            child: ActionChip(
              avatar: Icon(Icons.auto_graph_rounded, size: 18),
              label: Text("ps-budget-suggest".tr(namedArgs: {"amount": psMoney(context, v)})),
              onPressed: () => onPick(v),
            ),
          );
        },
      );
}
