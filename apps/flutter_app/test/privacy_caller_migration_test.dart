import 'dart:io';

import 'package:test/test.dart';

void main() {
  test('authorization management uses the final control-plane transport', () {
    final source = File(
      'lib/features/auth/authorization_management_screen.dart',
    ).readAsStringSync();

    expect(source, contains('AuthenticatedHttpTransport().getControlPlane('));
    expect(source, contains('AuthenticatedHttpTransport().sendControlPlane('));
    expect(source, isNot(contains(r"http.get(\n        Uri.parse('$insightFlowBackendBaseUrl/v1/authz/management')")));
    expect(source, isNot(contains(r"http.post(\n      Uri.parse('$insightFlowBackendBaseUrl/v1/authz/")));
  });

  test('protected content callers remain documented until server context exists', () {
    final source = File('../../docs/PRIVACY_CALLER_MIGRATION_V5.md').readAsStringSync();
    expect(source, contains('server-derived'));
    expect(source, contains('Protected JSON callers remain blocked'));
  });
}
