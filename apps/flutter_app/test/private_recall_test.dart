import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/features/analysis/private_recall.dart';

void main() {
  test('managed shape excludes filtered questions', () {
    expect(
      managedShapeAnswer('How many rows and columns are there?', 42, 3),
      '42 rows · 3 columns',
    );
    expect(
      managedShapeAnswer('Count rows and columns for sales', 42, 3),
      isNull,
    );
  });
  test('previous question skips unrelated notes', () {
    expect(
      describeMemory('previous question', [
        {'note': 'old label'},
        {'intent': 'shape'},
      ], false),
      contains('count rows and columns'),
    );
  });
  test('recalls a previous topic after switching topics', () {
    final items = [
      memoryIntent('sort data')!,
      memoryIntent('How many rows and columns and missing values?')!,
      memoryIntent('fill missing values with median')!,
    ];
    expect(items, ['sort', 'shape_missing', 'median']);
    final records = items.map((v) => {'intent': v});
    final q = recallRequest('What did I ask earlier about missing values?')!;
    expect(describeMemory(q, records, false), contains('count rows'));
    expect(
      describeMemory('first question', records, false),
      contains('median'),
    );
    expect(describeMemory('last question', records, false), contains('sort'));
  });
}
