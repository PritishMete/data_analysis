import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Management Cell dataset upload matches the 1440x1040 reference geometry', () {
    final access =
        File('lib/features/auth/managed_dataset_access_workspace.dart')
            .readAsStringSync();
    final shell =
        File('lib/features/auth/management_shell.dart').readAsStringSync();

    expect(shell, contains("ManagementSection.dataAccess => 'Datasets / Upload'"));
    expect(shell, contains('figmaWorkspaceUpload: true'));

    expect(access, contains('width: width,\n      height: 872'));
    expect(access, contains('left: 0,\n            top: 160'));
    expect(access, contains('right: 0,\n            top: 160'));
    expect(access, contains('left: 0,\n            top: 424'));
    expect(access, contains('left: 0,\n            top: 536'));
    expect(access, contains('right: 0,\n            top: 824'));
    expect(access, contains('width: 208,\n            height: 48'));

    expect(access, contains('width: width,\n            height: 240'));
    expect(access, contains('width: 432,\n      height: 352'));
    expect(access, contains('width: width,\n      height: 88'));
    expect(access, contains('width: width,\n      height: 256'));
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
      'CSV, XLSX or JSON · Up to 100 MB',
      'or browse files',
      'A smooth start',
      'Choose your source',
      'Let us check the details',
      'Keep control of your data',
      'Preview your dataset',
      'Private by default. Your source data is never modified.',
      'Continue to quality →',
    ]) {
      expect(source, contains(copy), reason: 'Missing reference copy: $copy');
    }

    expect(source, contains('BorderRadius.circular(16)'));
    expect(source, contains('_FigmaDatasetDashedBorderPainter'));
  });

  test('dataset upload keeps the real managed-dataset authorization and upload flow', () {
    final source =
        File('lib/features/auth/managed_dataset_access_workspace.dart')
            .readAsStringSync();

    expect(source, contains("bool _can(String capability) => widget.capabilities.contains(capability);"));
    expect(source, contains("bool get canUpload => !widget.readOnly"));
    expect(source, contains("FilePicker.platform.pickFiles("));
    expect(source, contains("allowedExtensions: const ['csv']"));
    expect(source, contains("'/v1/managed-datasets/duplicate-check'"));
    expect(source, contains("'/v1/managed-datasets'"));
    expect(source, contains("'/profile?preview_limit=5'"));
    expect(source, contains("'/rows?'"));
    expect(source, contains('unawaited(_select(ds.first))'));
    expect(source, contains('if (widget.figmaWorkspaceUpload) return _buildFigmaDatasetUpload();'));
  });

  test('dataset upload preserves Management Cell responsive breakpoints', () {
    final access =
        File('lib/features/auth/managed_dataset_access_workspace.dart')
            .readAsStringSync();
    final shell =
        File('lib/features/auth/management_shell.dart').readAsStringSync();

    expect(shell, contains('static const double _figmaDesktopBreakpoint = 1280;'));
    expect(shell, contains('static const double _figmaTabletBreakpoint = 768;'));
    expect(shell, contains('Widget _buildFigmaTabletRail()'));
    expect(shell, contains('Widget _buildFigmaMobileDrawer()'));
    expect(access, contains('if (constraints.maxWidth >= 1100)'));
    expect(access, contains('_buildFigmaDatasetUploadDesktop(constraints.maxWidth)'));
    expect(access, contains('final leftWidth = width - 432 - 24;'));
    expect(access, contains('_figmaPreviewPanel(dataset, width: width)'));
    expect(access, contains('final tablet = constraints.maxWidth >= 720;'));
  });
}
