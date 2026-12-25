import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Management Cell dataset upload matches the 1440x1040 reference geometry', () {
    final access =
        File('lib/features/auth/managed_dataset_access_workspace.dart')
            .readAsStringSync();
    final shell =
        File('lib/features/auth/management_shell.dart').readAsStringSync();

    expect(shell, contains("ManagementSection.dataAccess => 'Datasets & Access'"));
    expect(shell, contains('figmaWorkspaceUpload: true'));

    expect(access, contains('width: width,\n      height: 680'));
    expect(access, contains('left: 0,\n            top: 160'));
    expect(access, contains('right: 0,\n            top: 160'));
    expect(access, contains('left: 0,\n            top: 424'));
    
    expect(access, contains('right: 0,\n            top: 632'));
    expect(access, contains('width: 208,\n            height: 48'));

    expect(access, contains('width: width,\n            height: 240'));
    expect(access, contains('width: 432,\n      height: 352'));
    expect(access, contains('width: width,\n      height: 88'));
    expect(access, isNot(contains('width: width,\n      height: 520')));
  });

  test('dataset upload uses the exact workspace visual tokens and copy', () {
    final source =
        File('lib/features/auth/managed_dataset_access_workspace.dart')
            .readAsStringSync();

    for (final token in <String>[
      'Color(0xFF151922)',
      'Color(0xFF2B3344)',
      'Color(0xFFF3F5FA)',
      'Color(0xFFA6B0C3)',
      'Color(0xFFA995FF)',
      'Color(0xFF66DFE8)',
      'Color(0xFF78DEAF)',
    ]) {
      expect(source, contains(token), reason: 'Missing token: $token');
    }

    for (final copy in <String>[
      'Bring your data into focus',
      'Upload once. Ask better questions, instantly.',
      '1  Upload dataset      →      2  Review quality      →      3  Start exploring',
      'Drop your dataset here',
      'CSV or Excel (.xlsx) · Up to 100 MB',
      'or browse files',
      'A smooth start',
      'Choose your source',
      'Let us check the details',
      'Keep control of your data',
      'Preview',
      'First 10 rows',
      'Private by default. Your source data is never modified.',
      'Continue to quality →',
    ]) {
      expect(source, contains(copy), reason: 'Missing reference copy: $copy');
    }

    expect(source, contains('_previewCsvRows'));
    expect(source, contains('_promptDatasetName(suggestedName, _previewCsvRows(file.bytes!))'));
    expect(source, isNot(contains('_figmaPreviewPanel(dataset')));
    expect(source, contains('BorderRadius.circular(16)'));
    expect(source, contains('_FigmaDatasetDashedBorderPainter'));
  });

  test('dataset upload keeps the real managed-dataset authorization and upload flow', () {
    final source =
        File('lib/features/auth/managed_dataset_access_workspace.dart')
            .readAsStringSync();

    expect(source, contains('bool _can(String capability) => widget.memberView'));
    expect(source, contains("? capability == 'dataset.copy.request' && _memberPermissions.contains('dataset.create_working_copy')"));
    expect(source, contains(': widget.capabilities.contains(capability);'));
    expect(source, contains("bool get canUpload => !widget.readOnly"));
    expect(source, contains("FilePicker.platform.pickFiles("));
    expect(source, contains("allowedExtensions: managedFileTypes"));
    expect(source, contains("'/v1/managed-datasets/duplicate-check'"));
    expect(source, contains("'/v1/managed-datasets/oracle/uploads'"));
    expect(source, contains("page['column_names']"));
    expect(source, contains("'/profile?preview_limit=1&version_id='"));
    expect(source, contains('if (!canViewOriginal) return;'));
    expect(source, contains("'/rows?'"));
    expect(source, contains('unawaited(_select(ds.first, preview: preview))'));
    expect(source, contains('child: !_showAccessControls && error == null'));
    expect(source, contains('SkeletonReveal('));
    expect(source, contains('_buildFigmaDatasetUpload()'));
    expect(source, contains('_buildManagedAccessControls()'));
  });

  test('dataset upload preserves Management Cell responsive breakpoints', () {
    final access =
        File('lib/features/auth/managed_dataset_access_workspace.dart')
            .readAsStringSync();
    final shell =
        File('lib/features/auth/management_shell.dart').readAsStringSync();

    expect(shell, contains('static const double _figmaDesktopBreakpoint = 1280;'));
    expect(shell, contains('static const double _figmaTabletBreakpoint = 768;'));
    expect(shell, isNot(contains('_buildFigmaTabletRail(')));
    expect(shell, contains('drawer: _buildNavigationDrawer()'));
    expect(access, contains('if (constraints.maxWidth >= 1100)'));
    expect(access, contains('_buildFigmaDatasetUploadDesktop(constraints.maxWidth)'));
    expect(access, contains('final leftWidth = width - 432 - 24;'));
    expect(access, isNot(contains('_figmaPreviewPanel(dataset, width: width)')));
    expect(access, contains('final tablet = constraints.maxWidth >= 720;'));
  });
  test('current upload design exposes the original dataset and access workflows', () {
    final source = File('lib/features/auth/managed_dataset_access_workspace.dart').readAsStringSync();
    expect(source, contains("'Upload & preview'"));
    expect(source, contains("'Manage datasets & access'"));
    expect(source, contains("RefreshNavigation.read('dataset_panel')"));
    expect(source, contains("RefreshNavigation.write('dataset_panel', access ? 'access' : 'upload')"));
    final controlsStart = source.indexOf('Widget _buildManagedAccessControls()');
    final detailsStart = source.indexOf('Widget _detail()', controlsStart);
    expect(controlsStart, greaterThanOrEqualTo(0));
    expect(detailsStart, greaterThan(controlsStart));
    final controls = source.substring(controlsStart, detailsStart);
    expect(controls, contains("_can('dataset.upload_grants.manage')"));
    expect(controls, contains("_can('dataset.copy.request')"));
    expect(controls, contains("_can('dataset.copy_requests.review')"));
    expect(controls, contains("_can('dataset.proposal.review')"));
    expect(controls, contains('_proposalPanel()'));
    expect(controls, contains('_accessPanel()'));
    expect(controls.indexOf('_accessPanel()'),
        lessThan(controls.indexOf('if (selected != null)')));
    for (final action in <String>[
      'MANAGER UPLOAD GRANTS', 'REVOKE MANAGER UPLOAD', 'IMPORT CSV / EXCEL',
      'OPEN WORKING COPY', 'DOWNLOAD CSV', 'NEW VERSION', 'SUBMIT PROPOSAL',
      'DELETE', 'REQUEST COPY', 'APPROVE', 'REJECT', 'Search managed resources',
    ]) {
      expect(source, contains(action));
    }
    expect(source, contains('Widget _resourcePanel('));
    expect(source, contains('Border.all(color: _figmaLine)'));
  });
  test('dataset upload shows a recovery notification after failure', () {
    final source = File('lib/features/auth/managed_dataset_access_workspace.dart').readAsStringSync();
    expect(source, contains('Previous upload was cancelled before confirmation.'));
    expect(source, contains('Previous upload failed because the connection ended before confirmation.'));
    expect(source, contains('the incomplete upload will be cleaned up automatically.'));
  });
}
