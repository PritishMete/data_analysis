import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/core/security/outbound_privacy_guard.dart';
import 'package:liquid_glass_widgets/core/security/privacy_mode.dart';

PrivacyConsentRequest _request({
  required PrivacyOperation operation,
  required String destination,
  String scopeId = 'dataset-revision-1',
}) => PrivacyConsent.request(
  operation: operation,
  destination: destination,
  scopeId: scopeId,
  dataDescription: 'the selected worksheet rows and schema',
  operationDescription: 'perform the requested remote operation',
  sensitiveContent:
      'raw workbook values, filenames, schemas, identifiers, and derived data',
);

void main() {
  setUp(PrivacyConsent.revokeAll);

  test('remote file upload is blocked without explicit consent', () {
    final request = _request(
      operation: PrivacyOperation.remoteFileUpload,
      destination: 'https://oracle.example/upload',
    );
    expect(
      () => OutboundPrivacyGuard.requireFileUploadConsent(request),
      throwsA(isA<PrivacyConsentDenied>()),
    );
  });

  test('revocation blocks future remote file uploads', () {
    final request = _request(
      operation: PrivacyOperation.remoteFileUpload,
      destination: 'https://oracle.example/upload',
    );
    expect(request.explanation, contains('Data scope: dataset-revision-1'));
    expect(request.explanation, contains('Sensitive content:'));
    PrivacyConsent.grant(request);
    expect(
      () => OutboundPrivacyGuard.requireFileUploadConsent(request),
      returnsNormally,
    );

    PrivacyConsent.revoke(request);
    expect(
      () => OutboundPrivacyGuard.requireFileUploadConsent(request),
      throwsA(isA<PrivacyConsentDenied>()),
    );
  });

  test(
    'consent is scoped to the dataset revision, endpoint, and operation',
    () {
      final first = _request(
        operation: PrivacyOperation.remoteFileUpload,
        destination: 'https://oracle.example/upload',
        scopeId: 'dataset-revision-1',
      );
      final secondDataset = _request(
        operation: PrivacyOperation.remoteFileUpload,
        destination: first.destination,
        scopeId: 'dataset-revision-2',
      );
      final otherOperation = _request(
        operation: PrivacyOperation.telemetry,
        destination: first.destination,
        scopeId: first.scopeId,
      );
      PrivacyConsent.grant(first);

      expect(() => OutboundPrivacyGuard.requireConsent(first), returnsNormally);
      expect(
        () => OutboundPrivacyGuard.requireConsent(secondDataset),
        throwsA(isA<PrivacyConsentDenied>()),
      );
      expect(
        () => OutboundPrivacyGuard.requireConsent(otherOperation),
        throwsA(isA<PrivacyConsentDenied>()),
      );
    },
  );

  test('Power BI and telemetry consent are independent operations', () {
    final powerBi = _request(
      operation: PrivacyOperation.powerBiDetailAnalysis,
      destination: 'https://oracle.example/powerbi',
    );
    final telemetry = _request(
      operation: PrivacyOperation.telemetry,
      destination: 'https://oracle.example/diagnostics',
    );
    PrivacyConsent.grant(powerBi);

    expect(
      () => OutboundPrivacyGuard.requirePowerBiConsent(powerBi),
      returnsNormally,
    );
    expect(
      () => OutboundPrivacyGuard.requireTelemetryConsent(telemetry),
      throwsA(isA<PrivacyConsentDenied>()),
    );
  });

  test('incomplete consent cannot be granted', () {
    const request = PrivacyConsentRequest(
      operation: PrivacyOperation.remoteFileUpload,
      destination: 'https://oracle.example/upload',
      scopeId: '',
      dataDescription: 'selected rows',
      operationDescription: 'upload rows',
      sensitiveContent: 'raw values',
    );
    expect(() => PrivacyConsent.grant(request), throwsArgumentError);
  });
}
