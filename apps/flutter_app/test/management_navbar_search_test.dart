import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/features/auth/management_navbar_search.dart';

void main() {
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
