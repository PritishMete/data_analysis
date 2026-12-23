import 'dart:convert';
import 'dart:typed_data';
import 'package:excel/excel.dart' as xl;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/features/auth/managed_workbook.dart';
import 'package:liquid_glass_widgets/features/auth/management_dataset_preview.dart';

void main() {
  testWidgets('choose one Excel sheet and stream the same CSV as the preview', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Text('home'))),
    );
    final context = tester.element(find.text('home'));
    final csv = PlatformFile(name: 'data.csv', size: 4);
    expect(await prepareManagedFile(context, csv), same(csv));
    final book = xl.Excel.createExcel();
    book['Sheet1'].appendRow([xl.TextCellValue('ignored')]);
    final sales = book['Sales'];
    sales.appendRow([xl.TextCellValue('item'), xl.TextCellValue('count')]);
    sales.appendRow([xl.TextCellValue('Blue, "XL"'), xl.IntCellValue(3)]);
    sales.appendRow([xl.TextCellValue('two\nlines')]);
    final bytes = Uint8List.fromList(book.encode()!);
    final future = prepareManagedFile(
      context,
      PlatformFile(name: 'report.XLSX', size: bytes.length, bytes: bytes),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sales'));
    await tester.pumpAndSettle();
    final file = (await future)!;
    expect(file.name, 'report.csv');
    expect(
      utf8.decode(file.bytes!),
      'item,count\n"Blue, ""XL""",3\n"two\nlines",\n',
    );
    expect(await file.readStream!.expand((b) => b).toList(), file.bytes!);
  });
  test('reject corrupt workbooks, empty sheets and formulas', () {
    expect(() => openManagedWorkbook(Uint8List(5)), throwsFormatException);
    final sheet = xl.Excel.createExcel()['Sheet1'];
    expect(() => managedSheetCsv(sheet), throwsFormatException);
    sheet.appendRow([xl.TextCellValue('count')]);
    sheet.appendRow([xl.FormulaCellValue('1+1')]);
    expect(() => managedSheetCsv(sheet), throwsFormatException);
  });
  for (final width in [260.0, 320.0, 390.0]) {
    testWidgets(
      'wide dataset fields stay inside $width and scroll vertically',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: width,
                height: 300,
                child: ManagementDatasetPreview(
                  columns: List.generate(12, (i) => 'column $i'),
                  rowCount: 2,
                  valueAt: (r, c) => c == 0 ? 'X' * 80 : 'value $r $c',
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        expect(
          tester.widget<Scrollable>(find.byType(Scrollable)).axisDirection,
          AxisDirection.down,
        );
        expect(tester.getRect(find.text('X' * 80)).right, lessThan(width));
        await tester.scrollUntilVisible(find.text('value 1 11'), 200);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
