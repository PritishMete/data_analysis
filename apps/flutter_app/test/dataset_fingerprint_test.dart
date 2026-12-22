import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/features/auth/dataset_fingerprint.dart';
import 'package:liquid_glass_widgets/features/auth/dataset_preview_lines.dart';

void main() {
  test('preview skips blank lines and stops after ten data rows', () {
    final lines = ['header', for (var i = 0; i < 10; i++) 'row $i'];
    final bytes = utf8.encode('${lines.join("\r\n  \n")}\nignored');
    expect(datasetPreviewLines(bytes), lines);
    expect(datasetPreviewLines(utf8.encode('α\nb')), ['α', 'b']);
    expect(datasetPreviewLines(Uint8List(0)), isEmpty);
  });

  test(
    'full SHA-256 includes bytes beyond preview and respects byte views',
    () async {
      final bytes = utf8.encode('prefix${"x\n" * 12}a!');
      final view = Uint8List.sublistView(bytes, 6, bytes.length - 1);
      final original = await datasetFingerprint(view);
      expect(original, sha256.convert(view).toString());
      view.last++;
      expect(await datasetFingerprint(view), isNot(original));
      expect(
        await datasetFingerprint(Uint8List(0)),
        sha256.convert([]).toString(),
      );
    },
  );
}
