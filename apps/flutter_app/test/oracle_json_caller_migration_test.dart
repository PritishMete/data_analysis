import 'dart:io';

import 'package:test/test.dart';

void main() {
  test('account cleanup uses the final control-plane transport', () {
    final source = File(
      'lib/features/auth/account_management_screen.dart',
    ).readAsStringSync();
    expect(source, contains('AuthenticatedHttpTransport().sendControlPlane('));
    expect(source, contains('/v1/authz/account/cleanup'));
    expect(source, isNot(contains("'Authorization': 'Bearer")));
  });

  test('organization registration uses the final control-plane transport', () {
    final source = File(
      'lib/features/auth/company_registration_screen.dart',
    ).readAsStringSync();
    expect(source, contains('AuthenticatedHttpTransport().sendControlPlane('));
    expect(source, contains('/v1/authz/organizations/register'));
    expect(source, isNot(contains('organizationServiceRequest(')));
  });

  test('content and multipart callers remain explicitly out of scope', () {
    final inventory = File(
      '../../docs/OUTBOUND_CALLER_INVENTORY.md',
    ).readAsStringSync();
    expect(inventory, contains('managed_dataset_access_workspace.dart'));
    expect(inventory, contains('server-derived resource and exact consent'));
    expect(inventory, contains('multipart/stream'));
  });
}
