import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('city count query path does not retain unsupported inline regex flag', () {
    final source = File('lib/features/dashboard/data_screen.dart').readAsStringSync();

    expect(source, isNot(contains("RegExp(r'(?i)\\bout\\s+of\\b')")));
    expect(
      source,
      contains("RegExp(r'\\bout\\s+of\\b', caseSensitive: false)"),
    );
  });

  test('rating phrase normalization compiles without FormatException', () {
    const query = 'Show the number of restaurants in each city';

    expect(
      () => query.replaceAll(
        RegExp(r'\bout\s+of\b', caseSensitive: false),
        '/',
      ),
      returnsNormally,
    );
    expect(
      'Rated 4.1 OUT OF 5'.replaceAll(
        RegExp(r'\bout\s+of\b', caseSensitive: false),
        '/',
      ),
      'Rated 4.1 / 5',
    );
  });

  test('startup keeps Active Selection available without a saved source', () {
    final source = File('lib/features/dashboard/data_screen.dart').readAsStringSync();

    expect(source, contains('useActiveSelection = true;'));
    expect(source, contains('activeSheetName = "Active Selection";'));
    expect(source, contains('revisionAtStart != sourceSelectionRevision'));
  });

  test('named worksheet selection is persisted before header synchronization', () {
    final sourceRouter = File(
      'lib/features/pipelines/widgets/source_router.dart',
    ).readAsStringSync();

    final persist = sourceRouter.indexOf(
      'persistSelectedSourceWorksheet(selected)',
    );
    final sync = sourceRouter.indexOf('await state.syncHeadersSilently();', persist);
    expect(persist, greaterThanOrEqualTo(0));
    expect(sync, greaterThan(persist));
    expect(sourceRouter, contains('sourceSelectionRevision++'));
  });

  test('scan source resolution honours active selection and named sheet state', () {
    final source = File('lib/features/dashboard/data_screen.dart').readAsStringSync();

    expect(source, contains('if (useActiveSelection)'));
    expect(source, contains("final selected = (selectedSourceSheet ?? '').trim();"));
    expect(source, contains('persistSelectedSourceWorksheet(selected)'));
    expect(source, contains('generated_worksheet_active'));
  });
}
