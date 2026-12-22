import 'dart:convert';
import 'dart:typed_data';

Iterable<String> datasetPreviewLines(Uint8List bytes) sync* {
  var start = 0;
  var remaining = 11;
  while (start < bytes.length && remaining > 0) {
    final newline = bytes.indexOf(10, start);
    var end = newline < 0 ? bytes.length : newline;
    if (end > start && bytes[end - 1] == 13) end--;
    final line = utf8.decode(
      Uint8List.sublistView(bytes, start, end),
      allowMalformed: true,
    );
    if (line.trim().isNotEmpty) {
      yield line;
      remaining--;
    }
    if (newline < 0) break;
    start = newline + 1;
  }
}
