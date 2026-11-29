import 'dart:io';

import 'package:test/test.dart';

void main() {
  test('authorization management uses server-authoritative control-plane transport', () {
    final source = File(
      'lib/features/auth/authorization_management_screen.dart',
    ).readAsStringSync();

    expect(source, contains('AuthenticatedHttpTransport().getControlPlane('));
    expect(source, isNot(contains("http.get(\n        Uri.parse('\$insightFlowBackendBaseUrl/v1/authz/management')")));
  });

  test('caller-derived workspace and resource values are not transport context', () {
    final source = File('lib/core/auth/authenticated_http.dart').readAsStringSync();

    expect(source, contains('resource._serverDerived'));
    expect(source, contains('resource.workspaceId != workspace.id'));
    expect(source, contains('consent.scopeId != resource.id'));
  });
}
