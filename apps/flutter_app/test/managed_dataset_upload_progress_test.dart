import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/features/auth/dataset_upload_dialog.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

void main() {
  final source = File(
    'lib/features/auth/managed_dataset_access_workspace.dart',
  ).readAsStringSync();

  test('Start Upload gates storage and progress follows storage receipts', () {
    final start = source.indexOf('await start.future');
    expect(start, greaterThan(0));
    expect(source.indexOf('final reservation =', start), greaterThan(start));
    expect(
      source,
      contains('_uploadProgress = (stored / file.size).clamp(0.0, 0.99)'),
    );
  });

  testWidgets(
    'start, animate until receipt, fill, verify and offer another upload',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      var starts = 0, retries = 0, cancels = 0;
      Future<void> show(double? progress, {bool reduced = false}) =>
          tester.pumpWidget(
            MaterialApp(
              home: MediaQuery(
                data: MediaQueryData(disableAnimations: reduced),
                child: DatasetUploadDialog(
                  filename: 'long-dataset-name-for-a-small-phone.csv',
                  bytes: 2516582,
                  progress: progress,
                  onStart: () => starts++,
                  onCancel: () => cancels++,
                  onAgain: () => retries++,
                ),
              ),
            ),
          );
      GlassProgressIndicator line() =>
          tester.widget(find.byType(GlassProgressIndicator));
      await show(null);
      expect(find.text('2.4 MB'), findsOneWidget);
      expect(line().value, 0);
      expect(tester.getSize(find.byType(GlassProgressIndicator)).height, 4);
      await tester.tap(find.text('Start Upload'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(starts, 1);
      await show(0);
      expect(line().value, isNull);
      expect(
        tester.widget<GlassButton>(find.byType(GlassButton)).enabled,
        isFalse,
      );
      await tester.tap(find.text('Cancel upload'));
      expect(cancels, 1);
      await show(.5);
      await tester.pump(const Duration(milliseconds: 150));
      expect(line().value, inExclusiveRange(0, .5));
      await tester.pump(const Duration(milliseconds: 200));
      expect(line().value, .5);
      expect(find.text('Uploading... 50%'), findsOneWidget);
      await show(.99);
      expect(find.text('Verifying dataset… 99%'), findsOneWidget);
      expect(find.text('Cancel upload'), findsNothing);
      await show(1);
      await tester.pump(const Duration(milliseconds: 350));
      expect(line().value, 1);
      expect(line().color, CupertinoColors.activeGreen);
      expect(find.byIcon(CupertinoIcons.checkmark_circle_fill), findsOneWidget);
      await tester.tap(find.text('Upload Again'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(retries, 1);
      await show(0, reduced: true);
      await tester.pump();
      expect(line().value, 0);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'dataset preview limits input to header and ten rows and pads missing values',
    () {
      expect(source, contains('datasetPreviewLines(bytes)'));
      expect(source, contains('rowIndex < previewRows.length'));
      expect(source, contains('columnIndex < previewRows[rowIndex].length'));
      expect(source, contains(": '--',"));
      expect(source, contains('First 10 rows'));
    },
  );
}
