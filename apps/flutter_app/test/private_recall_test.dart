import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/features/analysis/private_recall.dart';

void main() {
  test('recalls a previous topic after switching topics', () {
    final items = [
      memoryIntent('sort data')!,
      memoryIntent('How many rows and columns and missing values?')!,
      memoryIntent('fill missing values with median')!,
    ];
    expect(items, ['sort','shape_missing','median']);
    final q = recallRequest('What did I ask earlier about missing values?')!;
    expect(describeMemory(q,items,false), contains('count rows'));
    expect(describeMemory('first question',items,false), contains('median'));
    expect(describeMemory('last question',items,false), contains('sort'));
  });
}
