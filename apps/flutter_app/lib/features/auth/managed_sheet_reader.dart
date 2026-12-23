import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:excel/excel.dart' as xl;
import 'package:xml/xml.dart';
import 'package:xml/xml_events.dart';
import 'worksheet_inflate_io.dart'
    if (dart.library.js_interop) 'worksheet_inflate_web.dart';

const managedFileLimit = 100 * 1024 * 1024;
typedef SheetPreview = Future<bool> Function(List<List<String>> rows);

Stream<List<int>> _read(ZipFileHeader part, int limit) async* {
  final size = part.uncompressedSize!;
  if (size > limit) {
    throw const FormatException(
      'This worksheet is too large to process safely.',
    );
  }
  final raw = part.file!.rawContent!.toUint8List();
  final chunks = switch (part.compressionMethod) {
    0 => Stream<List<int>>.value(raw),
    8 => unzipPart(raw),
    _ => throw const FormatException('Unsupported Excel compression.'),
  };
  var total = 0, crc = 0;
  final timer = Stopwatch()..start();
  await for (final chunk in chunks) {
    total += chunk.length;
    if (total > size) throw const FormatException('Invalid Excel part size.');
    for (var i = 0; i < chunk.length; i += 65536) {
      if (timer.elapsedMilliseconds > 24) {
        await Future<void>.delayed(Duration.zero);
        timer.reset();
      }
      final end = (i + 65536).clamp(0, chunk.length);
      final data = chunk is Uint8List
          ? Uint8List.sublistView(chunk, i, end)
          : chunk.sublist(i, end);
      crc = getCrc32(data, crc);
      yield data;
    }
  }
  if (total != size || crc != part.crc32) {
    throw const FormatException('Damaged Excel workbook.');
  }
}

Future<XmlDocument> _metadata(ZipFileHeader part) async => XmlDocument.parse(
  await _read(part, 8 * 1024 * 1024).transform(utf8.decoder).join(),
);
Stream<List<XmlEvent>> _events(ZipFileHeader part, int limit) => _read(
  part,
  limit,
).transform(utf8.decoder).toXmlEvents(validateNesting: true);

Future<ManagedWorkbook> openManagedWorkbook(Uint8List bytes) async {
  try {
    final zip = ZipDirectory.read(InputStream(bytes));
    final parts = {for (final entry in zip.fileHeaders) entry.filename: entry};
    final book = await _metadata(parts['xl/workbook.xml']!);
    final rels = await _metadata(parts['xl/_rels/workbook.xml.rels']!);
    final paths = <String, String>{};
    for (final rel in rels.rootElement.childElements) {
      if (rel.getAttribute('TargetMode') == 'External') continue;
      paths[rel.getAttribute('Id')!] = Uri.parse(
        '/xl/workbook.xml',
      ).resolve(rel.getAttribute('Target')!).path.substring(1);
    }
    final sheets = <String, ZipFileHeader>{};
    for (final sheet in book.findAllElements('sheet')) {
      final path = paths[sheet.getAttribute('r:id')];
      if (path != null &&
          path.startsWith('xl/worksheets/') &&
          parts[path] != null) {
        sheets[sheet.getAttribute('name')!] = parts[path]!;
      }
    }
    if (sheets.isEmpty) throw const FormatException('No worksheets found.');
    final epoch = book
        .findAllElements('workbookPr')
        .firstOrNull
        ?.getAttribute('date1904');
    return ManagedWorkbook._(
      sheets,
      parts['xl/sharedStrings.xml'],
      parts['xl/styles.xml'],
      epoch == '1' || epoch == 'true',
    );
  } catch (_) {
    throw const FormatException(
      'Cannot read this workbook. Save it as an unprotected .xlsx file.',
    );
  }
}

Future<List<xl.NumFormat?>> _formats(ZipFileHeader? part) async {
  if (part == null) return [];
  final styles = await _metadata(part);
  final standard = xl.NumFormatMaintainer();
  final custom = {
    for (final fmt in styles.findAllElements('numFmt'))
      int.parse(fmt.getAttribute('numFmtId')!): xl.NumFormat.custom(
        formatCode: fmt.getAttribute('formatCode')!,
      ),
  };
  final cells = styles.findAllElements('cellXfs').firstOrNull;
  if (cells == null) return [];
  return cells.childElements.map((xf) {
    final id = int.tryParse(xf.getAttribute('numFmtId') ?? '') ?? 0;
    return custom[id] ?? standard.getByNumFmtId(id);
  }).toList();
}

// Read shared strings only up to the highest index requested so far.
Stream<List<String>> _strings(ZipFileHeader? part) async* {
  if (part == null) return;
  final value = StringBuffer();
  var text = false;
  await for (final events in _events(part, managedFileLimit)) {
    final batch = <String>[];
    for (final event in events) {
      if (event is XmlStartElementEvent && event.localName == 't') {
        text = !event.isSelfClosing;
      }
      if (text && event is XmlTextEvent) value.write(event.value);
      if (event is XmlEndElementEvent && event.localName == 't') text = false;
      if ((event is XmlEndElementEvent && event.localName == 'si') ||
          (event is XmlStartElementEvent &&
              event.localName == 'si' &&
              event.isSelfClosing)) {
        batch.add(value.toString());
        value.clear();
      }
    }
    if (batch.isNotEmpty) yield batch;
  }
}

int _column(String ref) {
  var column = 0;
  for (final unit in ref.codeUnits) {
    if (unit < 65 || unit > 90) break;
    column = column * 26 + unit - 64;
    if (column > 16384) throw const FormatException('Invalid Excel column.');
  }
  return column - 1;
}

final _quote = RegExp('[,"\r\n]');
String _csv(String text) =>
    text.contains(_quote) ? '"' + text.replaceAll('"', '""') + '"' : text;

class ManagedWorkbook {
  ManagedWorkbook._(
    this.sheets,
    this._stringsPart,
    this._stylesPart,
    this._date1904,
  );
  final Map<String, ZipFileHeader> sheets;
  final ZipFileHeader? _stringsPart, _stylesPart;
  final bool _date1904;

  Future<Uint8List?> csv(
    String name, {
    SheetPreview? onPreview,
    bool Function(int)? onRows,
  }) async {
    final formats = await _formats(_stylesPart);
    final strings = StreamIterator(_strings(_stringsPart));
    final lookup = <String>[];
    final preview = <List<String>>[];
    final bytes = BytesBuilder(copy: false);
    var processed = 0;
    var columns = 0, index = 0, style = 0;
    var row = <String>[];
    var ref = '', type = '', tag = '';
    var formula = false, hasResult = false;
    final buffer = StringBuffer();
    try {
      // XML can be many times larger than the CSV. Never build the sheet DOM.
      await for (final batch in _events(sheets[name]!, 512 * 1024 * 1024)) {
        for (final event in batch) {
          if (event is XmlTextEvent) {
            if (tag == 'v' || tag == 't') buffer.write(event.value);
            continue;
          }
          if (event is XmlStartElementEvent) {
            tag = event.localName;
            if (tag == 'c') {
              ref = '';
              type = '';
              style = 0;
              formula = false;
              hasResult = false;
              buffer.clear();
              for (final attr in event.attributes) {
                switch (attr.name) {
                  case 'r':
                    ref = attr.value;
                  case 's':
                    style = int.tryParse(attr.value) ?? 0;
                  case 't':
                    type = attr.value;
                }
              }
              index = ref.isEmpty ? row.length : _column(ref);
              if (index < 0 || index >= 16384) {
                throw const FormatException('Invalid Excel column.');
              }
            } else if (tag == 'f') {
              formula = true;
            } else if (tag == 'v') {
              hasResult = true;
            }
            if (!event.isSelfClosing) continue;
          } else if (event is XmlEndElementEvent) {
            tag = event.localName;
          } else {
            continue;
          }
          final end = tag;
          tag = '';
          if (end == 'c') {
            var value = buffer.toString();
            if (type == 'e') {
              throw FormatException(
                'Excel reported an error in $ref. Correct it and save the workbook.',
              );
            }
            if (formula &&
                (!hasResult || (value.trim().isEmpty && type != 'str'))) {
              throw FormatException(
                'No saved result for $ref. Recalculate and save in Excel, then upload again.',
              );
            }
            if (value.isNotEmpty) {
              if (type == 's') {
                final id = int.parse(value);
                while (lookup.length <= id) {
                  if (!await strings.moveNext()) {
                    throw FormatException('Missing shared string in $ref.');
                  }
                  lookup.addAll(strings.current);
                }
                value = lookup[id];
              } else if (type == 'b') {
                value = value == '1' ? 'true' : 'false';
              } else if ((type == '' || type == 'n') &&
                  style >= 0 &&
                  style < formats.length &&
                  formats[style] is xl.DateTimeNumFormat) {
                final serial = _date1904
                    ? (double.parse(value) + 1462).toString()
                    : value;
                final date = formats[style]!.read(serial);
                value = date is xl.DateCellValue
                    ? date.toString().split('T').first
                    : date.toString();
              }
            }
            while (row.length <= index) {
              row.add('');
            }
            row[index] = value;
          } else if (end == 'row') {
            while (row.isNotEmpty && row.last.trim().isEmpty) {
              row.removeLast();
            }
            if (row.isEmpty) continue;
            if (columns == 0) columns = row.length;
            if (row.length > columns) {
              throw const FormatException(
                'Add a header for every column before importing.',
              );
            }
            while (row.length < columns) {
              row.add('');
            }
            bytes.add(utf8.encode(row.map(_csv).join(',') + '\n'));
            if (bytes.length > managedFileLimit) {
              throw const FormatException('The imported sheet exceeds 100 MB.');
            }
            if (onPreview != null && preview.length < 11) {
              preview.add(row);
              if (preview.length == 11 && !await onPreview(preview)) {
                return null;
              }
            }
            processed++;
            row = <String>[];
          }
        }
        if (onRows != null && !onRows(processed)) return null;
      }
      if (columns == 0) throw const FormatException('This worksheet is empty.');
      if (onPreview != null && preview.length < 11 && !await onPreview(preview)) {
        return null;
      }
      return bytes.takeBytes();
    } finally {
      await strings.cancel();
    }
  }
}
