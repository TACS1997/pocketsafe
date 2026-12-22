import 'package:budget/database/tables.dart';
import 'package:budget/pages/addTransactionPage.dart';
import 'package:budget/pocketsafe/catchingPage.dart';
import 'package:budget/pocketsafe/statementMatch.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/widgets/categoryIcon.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/tappable.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:budget/widgets/util/appLinks.dart';
import 'package:budget/colors.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' as intl;

/// What happened on the cards, for the summary at the end.
class CardsResult {
  int added = 0, skipped = 0;
}

/// PocketSafe: the statement's missing movements one at a time. Beneficiary first, a suggested category
/// (what you used for that shop before), Skip / Edit (full add screen) / Add. Nothing is added without a tap.
class StatementCardsPage extends StatefulWidget {
  const StatementCardsPage({required this.rows, required this.walletPk, required this.result, super.key});
  final List<StatementRow> rows;
  final String walletPk;
  final CardsResult result;
  @override
  State<StatementCardsPage> createState() => _StatementCardsPageState();
}

class _StatementCardsPageState extends State<StatementCardsPage> {
  int index = 0;
  TransactionCategory? main, sub;

  StatementRow get row => widget.rows[index];

  @override
  void initState() {
    super.initState();
    suggest();
  }

  Future suggest() async {
    main = null;
    sub = null;
    final similar = await database.getSimilarAssociatedTitles(title: row.title, limit: 1, tryToCompleteSearch: true);
    TransactionCategory? found = similar.firstOrNull?.category;
    if (found?.mainCategoryPk != null) {
      sub = found;
      found = await database.getCategoryInstanceOrNull(found!.mainCategoryPk!);
    }
    if (mounted) setState(() => main = found);
  }

  Map<String, String?> params() => {
        "title": row.title,
        "amount": (row.cents / 100).toString(),
        "date": row.date.add(Duration(hours: 12)).toIso8601String(),
        "walletPk": widget.walletPk,
        if (main != null) "categoryPk": main!.categoryPk,
        if (sub != null) "subcategoryPk": sub!.categoryPk,
      };

  void next() {
    if (index + 1 >= widget.rows.length) {
      Navigator.pop(context);
      return;
    }
    setState(() => index++);
    suggest();
  }

  Future chooseCategory() async {
    final picked = await selectCategorySequence(
      context,
      selectedCategory: main,
      setSelectedCategory: (_) {},
      selectedSubCategory: sub,
      setSelectedSubCategory: (_) {},
      selectedIncomeInitial: null,
      allowReorder: false,
      fullSnap: true,
    );
    if (picked.main != null) setState(() {
      main = picked.main;
      sub = picked.sub;
    });
  }

  Future add() async {
    if (main == null) await chooseCategory(); // then add straight away
    if (main == null) return;
    if (await processAddTransactionFromParams(context, params(), quiet: true) != null) {
      widget.result.added++;
      next();
    }
  }

  Future edit() async {
    // Counted as added only if the add screen actually saved something.
    final int before = (await database.getAllTransactionsFromWallet(widget.walletPk)).length;
    await processAddTransactionRouteFromParams(context, params());
    final int after = (await database.getAllTransactionsFromWallet(widget.walletPk)).length;
    if (after > before) {
      widget.result.added++;
      next();
    }
  }

  void skip() {
    widget.result.skipped++;
    next();
  }

  @override
  Widget build(BuildContext context) {
    final bool income = row.cents > 0;
    return PageFramework(
      title: "ps-statement-title".tr(),
      dragDownToDismiss: true,
      listWidgets: [
        GestureDetector(
          onHorizontalDragEnd: (d) {
            if ((d.primaryVelocity ?? 0) < -400) skip();
          },
          child: Padding(
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              TextFont(
                text: "ps-cards-progress".tr(namedArgs: {"n": (index + 1).toString(), "total": widget.rows.length.toString()}),
                fontSize: 14,
                textColor: getColor(context, "textLight"),
              ),
              SizedBox(height: 14),
              Container(
                padding: EdgeInsetsDirectional.all(20),
                decoration: BoxDecoration(
                  color: getColor(context, "lightDarkAccent"),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  TextFont(text: row.title, fontSize: 28, fontWeight: FontWeight.bold, marquee: true),
                  SizedBox(height: 6),
                  TextFont(
                    text: caughtMoney(context, row.cents),
                    fontSize: 32,
                    fontWeight: FontWeight.bold,
                    textColor: getColor(context, income ? "incomeAmount" : "expenseAmount"),
                  ),
                  SizedBox(height: 6),
                  TextFont(
                    text: intl.DateFormat.yMMMd(context.locale.toString()).format(row.date),
                    fontSize: 14,
                    textColor: getColor(context, "textLight"),
                  ),
                  if (row.description != row.title)
                    TextFont(text: row.description, fontSize: 13, maxLines: 2, textColor: getColor(context, "textLight")),
                  SizedBox(height: 16),
                  Tappable(
                    color: Theme.of(context).colorScheme.secondaryContainer,
                    borderRadius: 15,
                    onTap: chooseCategory,
                    child: Padding(
                      padding: const EdgeInsetsDirectional.symmetric(horizontal: 12, vertical: 10),
                      child: Row(children: [
                        if (main != null)
                          CategoryIcon(categoryPk: main!.categoryPk, size: 28, margin: EdgeInsetsDirectional.zero),
                        SizedBox(width: 10),
                        Expanded(
                          child: TextFont(
                            text: main == null
                                ? "ps-cards-choose-category".tr()
                                : main!.name + (sub == null ? "" : " → " + sub!.name),
                            fontSize: 16,
                            marquee: true,
                          ),
                        ),
                        Icon(Icons.expand_more_rounded),
                      ]),
                    ),
                  ),
                ]),
              ),
              SizedBox(height: 18),
              Row(children: [
                Expanded(child: TextButton(onPressed: skip, child: Text("ps-cards-skip".tr()))),
                SizedBox(width: 8),
                Expanded(child: OutlinedButton(onPressed: edit, child: Text("edit".tr()))),
                SizedBox(width: 8),
                Expanded(child: FilledButton(onPressed: add, child: Text("add".tr()))),
              ]),
            ]),
          ),
        ),
      ],
    );
  }
}
