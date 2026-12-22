import 'package:budget/database/tables.dart';
import 'package:budget/struct/databaseGlobal.dart';

/// PocketSafe: long-term loans you were given ("borrowed" in Cashew) are debts: money you owe and no longer have.
/// Payments on them (expenses linked to the loan) count as spending, unlike other loan transactions.
List<String> psDebtLoanPks = [];

void watchDebtLoans() {
  database.watchAllObjectives(objectiveType: ObjectiveType.loan).listen((loans) {
    psDebtLoanPks = loans.where((o) => o.income == false).map((o) => o.objectivePk).toList();
  });
}
