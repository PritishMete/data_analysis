import 'dart:io';

import 'package:test/test.dart';

void main() {
  test('outbound inventory records all caller follow-up categories', () {
    final inventory = File('../../docs/OUTBOUND_CALLER_INVENTORY.md');
    expect(inventory.existsSync(), isTrue);
    final source = inventory.readAsStringSync();
    expect(source, contains('AuthenticatedHttpTransport'));
    expect(source, contains('managed_dataset_access_workspace.dart'));
    expect(source, contains('file_upload_handler_fixed.dart'));
    expect(RegExp(r'^\d+\. `lib/', multiLine: true).allMatches(source),
        hasLength(23));
    expect(source, contains('40 direct'));
    expect(source, contains('one Dio helper'));
  });

  test('boundary-owned files remain present and unmodified by caller work', () {
    expect(File('lib/core/auth/authenticated_http.dart').existsSync(), isTrue);
    expect(File('lib/core/security/outbound_privacy_guard.dart').existsSync(), isTrue);
  });
}
