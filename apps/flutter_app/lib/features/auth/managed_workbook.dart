import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart'
    show ArchiveFile, InputStream, ZipDecoder, ZipDirectory, ZipEncoder;
import 'package:excel/excel.dart' as xl;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:xml/xml.dart';

const managedFileTypes = ['csv', 'xlsx'];
const _limit = 100 * 1024 * 1024;

// The Excel decoder prefers <f> over its saved <v>. Normalize the in-memory
// copy before decoding so the normal numeric and date styles still apply.
List<int> _useSavedResults(Uint8List bytes) {
  final archive = ZipDecoder().decodeBytes(bytes);
  var changed = false;
  for (final file in archive.files) {
    if (!file.name.startsWith('xl/worksheets/') ||
        !file.name.endsWith('.xml')) {
      continue;
    }
    final source = utf8.decode(file.content as List<int>);
    if (!source.contains('<f')) continue;
    final document = XmlDocument.parse(source);
    var modified = false;
    for (final cell in document.findAllElements('c')) {
      final formula = cell.getElement('f');
      if (formula == null) continue;
      modified = true;
      final type = cell.getAttribute('t');
      final result = cell.getElement('v');
      if (type == 'e' ||
          result == null ||
          (type != 'str' && result.innerText.trim().isEmpty)) {
        // Leave an explicit marker for validation on the selected sheet only.
        cell.setAttribute('t', 'n');
        formula.innerText = type == 'e' ? 'error' : 'missing';
        continue;
      }
      formula.remove();
      if (type == 'str') {
        cell.setAttribute('t', 'inlineStr');
        final text = XmlElement(XmlName('t'), [], [XmlText(result.innerText)]);
        result.replace(XmlElement(XmlName('is'), [], [text]));
      }
    }
    if (modified) {
      final data = utf8.encode(document.toXmlString());
      archive.addFile(ArchiveFile(file.name, data.length, data));
      changed = true;
    }
  }
  return changed ? ZipEncoder().encode(archive)! : bytes;
}

xl.Excel openManagedWorkbook(Uint8List bytes) {
  const unreadable = FormatException(
    'Cannot read this workbook. Save it as an unprotected .xlsx file.',
  );
  late final ZipDirectory directory;
  try {
    directory = ZipDirectory.read(InputStream(bytes));
  } catch (_) {
    throw unreadable;
  }
  var expanded = 0;
  for (final entry in directory.fileHeaders) {
    expanded += entry.uncompressedSize ?? 0;
    if (expanded > _limit) {
      throw const FormatException(
        'Workbook expands beyond 100 MB. Export a smaller worksheet.',
      );
    }
  }
  late final xl.Excel book;
  try {
    book = xl.Excel.decodeBytes(_useSavedResults(bytes));
  } catch (_) {
    throw unreadable;
  }
  if (book.sheets.isEmpty) {
    throw const FormatException('No worksheets found.');
  }
  return book;
}

String _csvCell(xl.CellValue? value) {
  final text = value is xl.DateCellValue
      ? value.toString().split('T').first
      : value?.toString() ?? '';
  return text.contains(RegExp('[,"\\r\\n]'))
      ? '"${text.replaceAll('"', '""')}"'
      : text;
}

/// The existing import, preview and duplicate check must see identical bytes.
Uint8List managedSheetCsv(xl.Sheet sheet) {
  if (sheet.maxRows * sheet.maxColumns > 5000000) {
    throw const FormatException(
      'Trim unused rows and columns or export as CSV.',
    );
  }
  final bytes = BytesBuilder(copy: false);
  var columns = 0;
  for (var i = 0; i < sheet.maxRows; i++) {
    final row = sheet.row(i);
    for (final cell in row) {
      final value = cell?.value;
      if (value is xl.FormulaCellValue) {
        final address = cell!.cellIndex.cellId;
        throw FormatException(
          value.formula == 'error'
              ? 'Excel reported an error in $address. Correct it and save the workbook.'
              : 'No saved result for $address. Recalculate and save in Excel, then upload again.',
        );
      }
    }
    var end = row.length;
    while (end > 0 && (row[end - 1]?.value?.toString().trim() ?? '').isEmpty) {
      end--;
    }
    if (end == 0) continue;
    if (columns == 0) columns = end;
    if (end > columns) {
      throw const FormatException(
        'Add a header for every column before importing.',
      );
    }
    final line = row
        .take(columns)
        .map((cell) => _csvCell(cell?.value))
        .join(',');
    bytes.add(utf8.encode('$line\n'));
    if (bytes.length > _limit) {
      throw const FormatException('The imported sheet exceeds 100 MB.');
    }
  }
  if (columns == 0) throw const FormatException('This worksheet is empty.');
  return bytes.takeBytes();
}

Future<PlatformFile?> prepareManagedFile(
  BuildContext context,
  PlatformFile file,
) async {
  if (file.size > _limit) {
    throw const FormatException('The file exceeds the 100 MB upload limit.');
  }
  if (file.extension?.toLowerCase() == 'csv') return file;
  if (file.extension?.toLowerCase() != 'xlsx') {
    throw const FormatException('Choose a CSV or Excel (.xlsx) file.');
  }
  final buffer = BytesBuilder(copy: false);
  if (file.bytes == null && file.readStream != null) {
    await for (final chunk in file.readStream!) {
      buffer.add(chunk);
      if (buffer.length > _limit) {
        throw const FormatException(
          'The file exceeds the 100 MB upload limit.',
        );
      }
    }
  }
  final book = openManagedWorkbook(file.bytes ?? buffer.takeBytes());
  if (!context.mounted) return null;
  final name = await showDialog<String>(
    context: context,
    builder: (dialog) => SimpleDialog(
      title: const Text('Choose a worksheet'),
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(24, 0, 24, 12),
          child: Text(
            'Only the selected sheet is imported as CSV using the last saved formula results. The workbook stays on this device.',
          ),
        ),
        for (final sheet in book.sheets.keys)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(dialog, sheet),
            child: Text(sheet),
          ),
        SimpleDialogOption(
          onPressed: () => Navigator.pop(dialog),
          child: const Text('Cancel'),
        ),
      ],
    ),
  );
  if (name == null) return null;
  final csv = managedSheetCsv(book.sheets[name]!);
  return PlatformFile(
    name: '${file.name.substring(0, file.name.length - 5)}.csv',
    size: csv.length,
    bytes: csv,
    readStream: Stream.value(csv),
  );
}
