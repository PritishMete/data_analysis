import 'dart:convert';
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
}
