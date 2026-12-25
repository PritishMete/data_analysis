import 'package:flutter_test/flutter_test.dart';
import '../lib/core/services/file_upload_handler.dart';
import '../lib/features/analysis/local_steps.dart';
import 'package:flutter/material.dart';

void main() {
  const original = FileUploadResult(
    fileName: 'demo.csv',
    formatLabel: 'CSV',
    rows: [
      ['Item', 'Price'],
      ['A', null],
      ['A', null],
      ['B', 0],
      ['C'],
    ],
  );
  test('branch after undo preserves source and drops future', () {
    final s = LocalSteps()..reset(original);
    expect(s.deduplicate(), 1);
    expect(s.fill(1, 5), 2);
    expect(s.current.rows[2][1], 0);
    s.index = 1;
    expect(s.current.rows[1][1], null);
    s.fill(1, 8);
    expect(s.length, 3);
    expect(s.current.rows[1][1], 8);
    expect(original.rows[1][1], null);
    s.reset(null);
    expect(s.length, 0);
  });
  testWidgets('restore and redo using side panel', (tester) async {
    final s = LocalSteps()..reset(original);
    var events = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StepsPanel(s, () {
            events++;
          }),
        ),
      ),
    );
    await tester.tap(find.text('Remove duplicate rows'));
    await tester.pumpAndSettle();
    expect(s.current.dataRowCount, 3);
    await tester.tap(find.byTooltip('Undo'));
    await tester.pumpAndSettle();
    expect(s.current, original);
    await tester.tap(find.byTooltip('Redo'));
    await tester.pumpAndSettle();
    expect(s.current.dataRowCount, 3);
    expect(events, 3);
  });
}
