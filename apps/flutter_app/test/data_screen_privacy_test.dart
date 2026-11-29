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
      dataDescription: 'the selected worksheet rows',
      operationDescription: 'run a remote analysis',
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
        PrivacyOperation.remoteFileUpload,
        destination: destination,
      ),
      throwsA(isA<PrivacyConsentDenied>()),
    );
  });

  test('consent is explicit and does not transfer to another destination', () {
    final request = buildDataScreenConsentRequest(
      operation: PrivacyOperation.remoteFileUpload,
      destination: 'https://oracle.example/analyze',
      dataDescription: 'selected workbook rows',
      operationDescription: 'analyze the workbook',
    );
    PrivacyConsent.grant(request);

    expect(
      () => OutboundPrivacyGuard.requireConsent(
        request.operation,
        destination: request.destination,
      ),
      returnsNormally,
    );
    expect(
      () => OutboundPrivacyGuard.requireConsent(
        request.operation,
        destination: 'https://other.example/analyze',
      ),
      throwsA(isA<PrivacyConsentDenied>()),
    );
  });

  test('revocation blocks a previously allowed screen operation', () {
    final request = buildDataScreenConsentRequest(
      operation: PrivacyOperation.datasetCleaning,
      destination: 'https://oracle.example/clean_data',
      dataDescription: 'the current worksheet rows',
      operationDescription: 'clean the dataset remotely',
    );
    PrivacyConsent.grant(request);
    expect(
      () => OutboundPrivacyGuard.requireConsent(
        request.operation,
        destination: request.destination,
      ),
      returnsNormally,
    );

    PrivacyConsent.revoke(request);
    expect(
      () => OutboundPrivacyGuard.requireConsent(
        request.operation,
        destination: request.destination,
      ),
      throwsA(isA<PrivacyConsentDenied>()),
    );
  });

  test('revoke all access blocks every previously granted destination', () {
    final first = buildDataScreenConsentRequest(
      operation: PrivacyOperation.remoteFileUpload,
      destination: 'https://oracle.example/analyze',
      dataDescription: 'worksheet rows',
      operationDescription: 'analyze remotely',
    );
    final second = buildDataScreenConsentRequest(
      operation: PrivacyOperation.chatPlanning,
      destination: 'https://oracle.example/agentic_command',
      dataDescription: 'schema metadata',
      operationDescription: 'plan a command remotely',
    );
    PrivacyConsent.grant(first);
    PrivacyConsent.grant(second);
    PrivacyConsent.revokeAll();

    expect(
      () => OutboundPrivacyGuard.requireConsent(
        first.operation,
        destination: first.destination,
      ),
      throwsA(isA<PrivacyConsentDenied>()),
    );
    expect(
      () => OutboundPrivacyGuard.requireConsent(
        second.operation,
        destination: second.destination,
      ),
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
      '_currencyRatesUrl',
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
      'http.get',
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
