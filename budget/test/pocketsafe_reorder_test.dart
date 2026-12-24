import 'package:budget/widgets/selectItems.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget app(List<String> items, Function(int, int)? onReorder) => MaterialApp(
      home: Scaffold(
          body: SingleChildScrollView(
              child: SelectItems(items: items, initialItems: [], onReorder: onReorder))));

  testWidgets('dragging a handle down gives the final index', (tester) async {
    final moves = <(int, int)>[];
    await tester.pumpWidget(app(["a", "b", "c"], (o, n) => moves.add((o, n))));
    final handles = find.byIcon(Icons.drag_handle_rounded);
    expect(handles, findsNWidgets(3));
    final step = tester.getCenter(handles.at(1)).dy - tester.getCenter(handles.at(0)).dy;
    final g = await tester.startGesture(tester.getCenter(handles.at(0)));
    await tester.pump(const Duration(milliseconds: 50));
    for (int i = 0; i < 10; i++) {
      await g.moveBy(Offset(0, step * 0.25));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await g.up();
    await tester.pumpAndSettle();
    expect(moves, [(0, 2)]);
  });

  testWidgets('no handles without onReorder or with one item', (tester) async {
    await tester.pumpWidget(app(["a", "b"], null));
    expect(find.byIcon(Icons.drag_handle_rounded), findsNothing);
    await tester.pumpWidget(app(["a"], (_, __) {}));
    expect(find.byIcon(Icons.drag_handle_rounded), findsNothing);
  });
}
