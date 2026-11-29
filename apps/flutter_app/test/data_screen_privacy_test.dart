import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/core/security/outbound_privacy_guard.dart';
import 'package:liquid_glass_widgets/core/security/privacy_mode.dart';
import 'package:liquid_glass_widgets/features/dashboard/data_screen.dart';

void main() {
  setUp(PrivacyConsent.revokeAll);

  test('screen consent text names the data, operation, and destination', () {
    final request = buildDataScreenConsentRequest(
      operation: PrivacyOperation.remoteFileUpload,
      destination: 'https://oracle.example/analyze',
      scopeId: 'worksheet-revision-1',
      dataDescription: 'the selected worksheet rows',
      operationDescription: 'run a remote analysis',
      sensitiveContent: 'raw worksheet values, schemas, and derived data',
    );

    expect(request.explanation, contains('Data: the selected worksheet rows'));
    expect(request.explanation, contains('Operation: run a remote analysis'));
    expect(
      request.explanation,
      contains('Destination: https://oracle.example/analyze'),
    );
  });

  test('denial keeps the exact destination blocked', () {
    const destination = 'https://oracle.example/analyze';

    expect(
      () => OutboundPrivacyGuard.requireConsent(
        buildDataScreenConsentRequest(
          operation: PrivacyOperation.remoteFileUpload,
          destination: destination,
          scopeId: 'worksheet-revision-1',
          dataDescription: 'selected worksheet rows',
          operationDescription: 'run a remote analysis',
          sensitiveContent: 'raw worksheet values and schemas',
        ),
      ),
      throwsA(isA<PrivacyConsentDenied>()),
    );
  });

  test('consent is explicit and does not transfer to another destination', () {
    final request = buildDataScreenConsentRequest(
      operation: PrivacyOperation.remoteFileUpload,
      destination: 'https://oracle.example/analyze',
      scopeId: 'worksheet-revision-1',
      dataDescription: 'selected workbook rows',
      operationDescription: 'analyze the workbook',
      sensitiveContent: 'raw workbook values, schemas, and derived data',
    );
    PrivacyConsent.grant(request);

    expect(() => OutboundPrivacyGuard.requireConsent(request), returnsNormally);
    expect(
      () => OutboundPrivacyGuard.requireConsent(
        buildDataScreenConsentRequest(
          operation: request.operation,
          destination: 'https://other.example/analyze',
          scopeId: request.scopeId,
          dataDescription: request.dataDescription,
          operationDescription: request.operationDescription,
          sensitiveContent: request.sensitiveContent,
        ),
      ),
      throwsA(isA<PrivacyConsentDenied>()),
    );
  });

  test('revocation blocks a previously allowed screen operation', () {
    final request = buildDataScreenConsentRequest(
      operation: PrivacyOperation.datasetCleaning,
      destination: 'https://oracle.example/clean_data',
      scopeId: 'worksheet-revision-1',
      dataDescription: 'the current worksheet rows',
      operationDescription: 'clean the dataset remotely',
      sensitiveContent:
          'raw worksheet values, schemas, and derived cleaned data',
    );
    PrivacyConsent.grant(request);
    expect(() => OutboundPrivacyGuard.requireConsent(request), returnsNormally);

    PrivacyConsent.revoke(request);
    expect(
      () => OutboundPrivacyGuard.requireConsent(request),
      throwsA(isA<PrivacyConsentDenied>()),
    );
  });

  test('revoke all access blocks every previously granted destination', () {
    final first = buildDataScreenConsentRequest(
      operation: PrivacyOperation.remoteFileUpload,
      destination: 'https://oracle.example/analyze',
      scopeId: 'worksheet-revision-1',
      dataDescription: 'worksheet rows',
      operationDescription: 'analyze remotely',
      sensitiveContent: 'raw worksheet values and schemas',
    );
    final second = buildDataScreenConsentRequest(
      operation: PrivacyOperation.chatPlanning,
      destination: 'https://oracle.example/agentic_command',
      scopeId: 'worksheet-revision-1',
      dataDescription: 'schema metadata',
      operationDescription: 'plan a command remotely',
      sensitiveContent: 'schema names and typed query values',
    );
    PrivacyConsent.grant(first);
    PrivacyConsent.grant(second);
    PrivacyConsent.revokeAll();

    expect(
      () => OutboundPrivacyGuard.requireConsent(first),
      throwsA(isA<PrivacyConsentDenied>()),
    );
    expect(
      () => OutboundPrivacyGuard.requireConsent(second),
      throwsA(isA<PrivacyConsentDenied>()),
    );
  });

  test('all audited outbound data paths are represented by a screen gate', () {
    final source = File(
      'lib/features/dashboard/data_screen.dart',
    ).readAsStringSync();
    for (final marker in [
      '_analysisUrl',
      '_smartQueryUrl',
      '_sentimentUrl',
      '_cleanDataUrl',
      '_agenticCommandUrl',
      '_agenticFilterPlanUrl',
      '_legacyCommandUrl',
      '_agenticSheetNameUrl',
      '_agenticCategorizeUrl',
      '_locationEnrichmentUrl',
      '_dynamicBacktrackUrl',
      '_reportUrl',
      '_focusedReportUrl',
      '_businessContextUrl',
      '_loadManagedDatasetProfile',
      'http.MultipartRequest',
      'http.Request',
      '.get(uri',
      '.post(',
      'request.send()',
      '_ensureRemoteConsent',
      'OutboundPrivacyGuard.requireConsent',
    ]) {
      expect(
        source,
        contains(marker),
        reason: 'missing privacy gate marker $marker',
      );
    }
  });
}
