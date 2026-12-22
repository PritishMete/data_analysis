import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/features/auth/management_navbar_search.dart';

void main() {
  // Space left for search on 320px and 424px phones after the account actions.
  for (final available in [136.0, 240.0]) {
    testWidgets(
      'mobile search expands left, submits and dismisses at $available',
      (tester) async {
        final controller = TextEditingController();
        addTearDown(controller.dispose);
        final queries = <String>[];
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: available,
                child: ManagementNavbarSearch(
                  controller: controller,
                  onSearch: queries.add,
                  collapsedContent: const Text('Menu'),
                ),
              ),
            ),
          ),
        );
        final button = find.byTooltip('Search people');
        final field = find.byType(TextField);
        final anchor = tester.getRect(button);
        expect(field, findsNothing);
        await tester.tap(button);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));
        final reveal = find
            .ancestor(of: field, matching: find.byType(SizeTransition))
            .first;
        final partial = tester.getRect(reveal);
        expect(tester.getRect(button), anchor);
        await tester.pumpAndSettle();
        final full = tester.getRect(reveal);
        expect(partial.width, inExclusiveRange(0, full.width));
        expect(partial.right, closeTo(full.right, .01));
        expect(tester.getRect(button), anchor);
        expect(
          tester
              .widget<EditableText>(find.byType(EditableText))
              .focusNode
              .hasFocus,
          isTrue,
        );
        expect(queries, isEmpty);
        await tester.enterText(field, 'Alex');
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(queries, ['Alex']);
        expect(field, findsNothing);
        await tester.tap(button);
        await tester.pumpAndSettle();
        await tester.tapAt(const Offset(80, 200));
        await tester.pumpAndSettle();
        expect(find.text('Menu'), findsOneWidget);
        expect(field, findsNothing);
        expect(queries, ['Alex']);
        expect(tester.takeException(), isNull);
      },
    );
  }
  for (final width in [216.0, 296.0, 300.0]) {
    testWidgets('separate right button and keyboard submit at width $width', (
      tester,
    ) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      final queries = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: width,
              child: ManagementNavbarSearch(
                controller: controller,
                onSearch: queries.add,
              ),
            ),
          ),
        ),
      );
      final button = find.byTooltip('Search people');
      final field = find.byType(TextField);
      expect(
        tester.getRect(field).right,
        lessThan(tester.getRect(button).left),
      );
      await tester.enterText(field, 'Alex');
      expect(queries, isEmpty);
      await tester.tap(button);
      await tester.pump();
      expect(queries, ['Alex']);
      await tester.enterText(field, 'EMP-02');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      expect(queries, ['Alex', 'EMP-02']);
      expect(tester.takeException(), isNull);
    });
  }
}
