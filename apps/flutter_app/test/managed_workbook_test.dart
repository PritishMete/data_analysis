import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show AdaptiveGlass;
import 'package:excel/excel.dart' as xl;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/features/auth/managed_workbook.dart';
import 'package:liquid_glass_widgets/features/auth/managed_sheet_reader.dart';
import 'package:liquid_glass_widgets/features/auth/management_dataset_preview.dart';

// Excel's Dart writer doesn't save formula caches. Supply worksheet XML
// with the same result types that Excel writes when saving a workbook.
Uint8List formulaWorkbook(String cells) {
  final book = xl.Excel.createExcel();
  final archive = ZipDecoder().decodeBytes(book.encode()!);
  final xml = utf8.encode(
    '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
    '<sheetData><row r="1"><c r="A1" t="inlineStr"><is><t>result</t></is></c></row>'
    '$cells</sheetData></worksheet>',
  );
  archive.addFile(ArchiveFile('xl/worksheets/sheet1.xml', xml.length, xml));
  return Uint8List.fromList(ZipEncoder().encode(archive)!);
}

void main() {
  testWidgets('Continue upload uses one green glass surface', (tester) async {
    var tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: ContinueUploadButton(onPressed: () => tapped = true),
          ),
        ),
      ),
    );
    final glass = tester.widget<AdaptiveGlass>(find.byType(AdaptiveGlass));
    expect(glass.settings.glassColor, const Color(0x7060D99F));
    expect(find.byType(FilledButton), findsNothing);
    await tester.tap(find.text('Continue upload'));
    expect(tapped, isTrue);
  });

  test(
    'automatically import numeric, shared, text, boolean and zero results',
    () async {
      final bytes = formulaWorkbook(
        '<row r="2"><c r="A2"><f t="shared" si="0" ref="A2:A3">SUM(1,2)</f><v>3</v></c></row>'
        '<row r="3"><c r="A3"><f t="shared" si="0"/><v>3</v></c></row>'
        '<row r="4"><c r="A4" t="str"><f>CONCAT("A, ","B")</f><v>A, B</v></c></row>'
        '<row r="5"><c r="A5" t="b"><f>1=1</f><v>1</v></c></row>'
        '<row r="6"><c r="A6"><f>1-1</f><v>0</v></c></row>'
        '<row r="7"><c r="A7"><f>1/4</f><v>0.25</v></c></row>',
      );
      final book = await openManagedWorkbook(bytes);
      expect(
        utf8.decode((await book.csv(book.sheets.keys.first))!),
        'result\n3\n3\n"A, B"\ntrue\n0\n0.25\n',
      );
    },
  );

  test('flag the cell for absent results or calculation errors', () async {
    for (final cell in [
      '<c r="A2"><f>1+1</f><v/></c>',
      '<c r="A2" t="e"><f>1/0</f><v>#DIV/0!</v></c>',
    ]) {
      final bytes = formulaWorkbook('<row r="2">$cell</row>');
      final book = await openManagedWorkbook(bytes);
      await expectLater(
        book.csv(book.sheets.keys.first),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('A2'),
          ),
        ),
      );
    }
  });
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
  test('reject corrupt workbooks and empty sheets', () async {
    await expectLater(openManagedWorkbook(Uint8List(5)), throwsFormatException);
    final book = await openManagedWorkbook(
      Uint8List.fromList(xl.Excel.createExcel().encode()!),
    );
    await expectLater(book.csv(book.sheets.keys.first), throwsFormatException);
  });
  test('pause after ten rows before decoding later formula errors', () async {
    final bytes = formulaWorkbook(
      List.generate(
            10,
            (i) => '<row><c r="A${i + 2}"><v>$i</v></c></row>',
          ).join() +
          '<row><c r="A12"><f>1+1</f></c></row>',
    );
    final book = await openManagedWorkbook(bytes);
    var prompts = 0;
    final result = await book.csv(
      book.sheets.keys.first,
      onPreview: (rows) async {
        prompts++;
        expect(rows.length, 11);
        expect(rows.last.single, '9');
        return false;
      },
    );
    expect(prompts, 1);
    expect(result, isNull);
  });

  test(
    'resume the same sheet across chunk boundaries with escaped text',
    () async {
      final book = await openManagedWorkbook(
        formulaWorkbook(
          List.generate(
            2500,
            (i) =>
                '<row><c r="A${i + 2}" t="inlineStr"><is><t>Blue &amp; green $i</t></is></c></row>',
          ).join(),
        ),
      );
      var calls = 0;
      final bytes = await book.csv(
        book.sheets.keys.first,
        onPreview: (rows) async {
          calls++;
          expect(rows.last.single, 'Blue & green 9');
          return true;
        },
      );
      expect(calls, 1);
      final lines = const LineSplitter().convert(utf8.decode(bytes!));
      expect(lines.length, 2501);
      expect(lines.last, 'Blue & green 2499');
    },
  );

  testWidgets(
    'upload preview aligns rows and scrolls columns within a narrow dialog',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 260,
              height: 180,
              child: UploadPreviewTable(
                rows: List.generate(
                  11,
                  (r) => List.generate(14, (c) => 'R$r C$c'),
                ),
              ),
            ),
          ),
        ),
      );
      expect(
        tester.getTopLeft(find.text('R1 C0')).dy,
        tester.getTopLeft(find.text('R1 C1')).dy,
      );
      expect(
        tester.getTopLeft(find.text('R1 C0')).dx,
        tester.getTopLeft(find.text('R0 C0')).dx,
      );
      await tester.drag(find.byType(ListView), const Offset(-1600, 0));
      await tester.pumpAndSettle();
      expect(find.text('R0 C13'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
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
