import 'dart:async';
import 'dart:convert';
import '../lib/features/auth/dataset_preview_read.dart';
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

  group('single-use dataset preview', () {
    DatasetPreviewRead? start(Future<dynamic> Function(String) fetch,
        {bool allowed = true, String? owner = scope, String id = 'ds_1'}) =>
        DatasetPreviewRead.start(id: id, scope: owner, workspace: 'workspace',
            canViewOriginal: allowed, fetch: fetch);
    const page = {'dataset_id': 'ds_1', 'version_id': 'v2', 'offset': 0, 'rows': []};

    test('starts immediately and consumes the same request after authorization', () async {
      final data = Completer<dynamic>();
      var calls = 0;
      final preview = start((id) { calls++; return data.future; })!;
      expect(calls, 1);
      data.complete(page);
      expect(await preview.pageFor(datasetId: 'ds_1', currentVersion: 'v2',
          stillAuthorized: () => true), same(page));
      expect(calls, 1);
    });

    test('never requests a member preview, missing scope or invalid ID', () {
      Future<dynamic> unexpected(String id) => throw StateError('unexpected fetch');
      expect(start(unexpected, allowed: false), isNull);
      expect(start(unexpected, owner: null), isNull);
      expect(start(unexpected, id: '../other'), isNull);
    });

    test('rejects a changed scope and discards mismatched versions or IDs', () async {
      final preview = start((_) async => page)!;
      expect(await preview.pageFor(datasetId: 'other', currentVersion: 'v2',
          stillAuthorized: () => true), isNull);
      expect(await preview.pageFor(datasetId: 'ds_1', currentVersion: 'v3',
          stillAuthorized: () => true), isNull);
      await expectLater(preview.pageFor(datasetId: 'ds_1', currentVersion: 'v2',
          stillAuthorized: () => false), throwsStateError);
    });

    test('captures early denials without issuing another request', () async {
      var calls = 0;
      final preview = start((_) async { calls++; throw StateError('denied'); })!;
      await Future<void>.delayed(Duration.zero);
      await expectLater(preview.pageFor(datasetId: 'ds_1', currentVersion: 'v2',
          stillAuthorized: () => true), throwsStateError);
      expect(calls, 1);
    });
  });

  test('dataset details restore only from the newly authorized catalogue', () {
    final source = File('lib/features/auth/managed_dataset_access_workspace.dart').readAsStringSync();
    expect(source, contains("RefreshNavigation.read('dataset_selection')"));
    expect(source, contains("if (item['dataset_id']?.toString() == selectedDatasetId)"));
    expect(source, contains('if (!widget.background && (!hadCoreSnapshot || selectedVersionChanged) && refreshedSelected != null)'));
    expect(source, contains('if (!selectedStillAuthorized) {'));
    expect(source, contains('selection == _selectionGeneration'));
    expect(source, contains('unawaited(_select(refreshedSelected, preview: preview));'));
    expect(source, contains('preview.workspace == workspace'));
    expect(source, contains('preview.scope == scope'));
    final start = source.indexOf('void startPreview(String? id)');
    final restore = source.indexOf('if (savedId != null) startPreview(savedId);');
    final wait = source.indexOf('final values = await Future.wait([', restore);
    expect(start, greaterThan(0));
    expect(restore, greaterThan(start));
    expect(wait, greaterThan(restore));
    // A saved selection is restored in Manage datasets & access too.
    final savedPreview = source.substring(start, wait);
    expect(savedPreview, contains('widget.memberView || !canViewOriginal'));
    expect(savedPreview, isNot(contains('_showAccessControls')));
    expect(source, contains('savedId == null && widget.figmaWorkspaceUpload && !_showAccessControls'));
    expect(source, contains("RefreshNavigation.write('dataset_selection', null);"));
  });

}
