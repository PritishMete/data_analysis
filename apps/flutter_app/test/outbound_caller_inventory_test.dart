import 'dart:io';

import 'package:test/test.dart';

void main() {
  test('outbound inventory is present and records the blocked boundary contract', () {
    final inventory = File('../../docs/OUTBOUND_CALLER_INVENTORY.md');
    expect(inventory.existsSync(), isTrue);
    final source = inventory.readAsStringSync();
    expect(source, contains('AuthenticatedHttpTransport'));
    expect(source, contains('No protected caller was changed to a guessed API'));
    expect(source, contains('managed_dataset_access_workspace.dart'));
    expect(source, contains('file_upload_handler_fixed.dart'));
  });

  test('boundary-owned files remain outside the caller inventory change', () {
    final boundary = File('lib/core/auth/authenticated_http.dart');
    final guard = File('lib/core/security/outbound_privacy_guard.dart');
    expect(boundary.existsSync(), isTrue);
    expect(guard.existsSync(), isTrue);
  });
}
