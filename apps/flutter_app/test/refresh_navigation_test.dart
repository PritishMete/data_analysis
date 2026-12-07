import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import '../lib/core/navigation/refresh_navigation.dart';

void main() {
  const scope = 'verified-user-workspace-role';
  String snapshot(Map<String, Object?> values, {String owner = scope}) =>
      jsonEncode({'scope': owner, 'values': values});

  test('a same-scope browser refresh retains the selected destinations', () {
    final saved = <String, String>{
      'management_section': 'dataAccess',
      'dataset_selection': 'dataset_123',
      'dataset_panel': 'access',
      'analysis_route': 'analysis',
      'analysis_view': 'PREVIEW',
      'analysis_working_copy': 'copy_123',
      'account_page': 'account',
    };
    expect(RefreshNavigation.decodeSnapshot(snapshot(saved), scope), saved);
  });

  test('different user, workspace or role cannot restore saved destinations', () {
    expect(RefreshNavigation.decodeSnapshot(
      snapshot({'management_section': 'audit'}, owner: 'another-scope'),
      scope,
    ), isEmpty);
  });

  test('malformed snapshots and unknown fields fail safely', () {
    expect(RefreshNavigation.decodeSnapshot('not json', scope), isEmpty);
    expect(RefreshNavigation.decodeSnapshot('[]', scope), isEmpty);
    expect(RefreshNavigation.decodeSnapshot(
      snapshot({
        'management_section': 'unknown-admin-page',
        'analysis_view': 'UNKNOWN',
        'dataset_panel': 'unknown',
        'analysis_route': 'https://example.invalid',
        'analysis_working_copy': '../private',
        'account_page': true,
        'access_token': 'not-navigation',
        'dataset_selection': 'authorized-id',
      }),
      scope,
    ), {'dataset_selection': 'authorized-id'});
  });

  test('logout and unbound navigation cannot leak hints to a different scope', () {
    RefreshNavigation.clear();
    RefreshNavigation.write('management_section', 'audit');
    expect(RefreshNavigation.read('management_section'), isNull);
    RefreshNavigation.bind('uid', 'workspace', 'manager');
    RefreshNavigation.write('management_section', 'audit');
    expect(RefreshNavigation.read('management_section'), 'audit');
    RefreshNavigation.bind('uid', 'workspace', 'employee');
    expect(RefreshNavigation.read('management_section'), isNull);
    RefreshNavigation.write('management_section', 'people');
    RefreshNavigation.clear();
    expect(RefreshNavigation.scope, isNull);
    expect(RefreshNavigation.read('management_section'), isNull);
  });

  test('management restore follows fresh role policy and never grants analysis', () {
    final gate = File('lib/features/auth/auth_gate.dart').readAsStringSync();
    final shell = File('lib/features/auth/management_shell.dart').readAsStringSync();
    final role = gate.indexOf('final landingRole = resolveInsightFlowLandingRole(');
    final bind = gate.indexOf('RefreshNavigation.bind(', role);
    expect(role, greaterThanOrEqualTo(0));
    expect(bind, greaterThan(role));
    expect(gate, contains('RefreshNavigation.clear();'));
    final policy = shell.indexOf("final policySections = _parseAllowedSections(r[0]['ui_policy']);");
    final selected = shell.indexOf('_section = policySections.firstWhere(', policy);
    final restore = shell.indexOf('_restoreNavigation(navigationScope);', selected);
    expect(policy, greaterThanOrEqualTo(0));
    expect(selected, greaterThan(policy));
    expect(restore, greaterThan(selected));
    expect(shell, contains("if (!_canUi('analysis.run'))"));
    expect(shell, contains('scope != RefreshNavigation.scope'));
  });

  test('dataset details restore only from the newly authorized catalogue', () {
    final source = File('lib/features/auth/managed_dataset_access_workspace.dart').readAsStringSync();
    expect(source, contains("RefreshNavigation.read('dataset_selection')"));
    expect(source, contains("if (item['dataset_id']?.toString() == selectedDatasetId)"));
    expect(source, contains('if (!hadCoreSnapshot && refreshedSelected != null)'));
    expect(source, contains('unawaited(_select(refreshedSelected));'));
    expect(source, contains("RefreshNavigation.write('dataset_selection', null);"));
  });

}
