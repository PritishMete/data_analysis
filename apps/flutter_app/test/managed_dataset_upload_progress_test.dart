import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('managed dataset upload uses an accessible determinate progress ring', () {
    final source = File('lib/features/auth/managed_dataset_access_workspace.dart').readAsStringSync();
    expect(source, contains('_DatasetUploadProgressRing'));
    expect(source, contains('strokeWidth: 7'));
    expect(source, contains("'Dataset upload \$percent percent complete'"));
    expect(source, contains('_uploadProgress = (stored / file.size)'));
  });

  test('dataset preview uses placeholders before upload and ten rows after upload', () {
    final source = File('lib/features/auth/managed_dataset_access_workspace.dart').readAsStringSync();
    expect(source, contains("const ['--', '--', '--', '--', '--']"));
    expect(source, contains('rows.take(10)'));
    expect(source, contains('List.generate(10'));
    expect(source, contains('First 10 rows'));
  });
}
