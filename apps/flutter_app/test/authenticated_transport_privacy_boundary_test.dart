import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import '../lib/core/auth/authenticated_http.dart';
import '../lib/core/security/outbound_privacy_guard.dart';

class _CaptureClient extends http.BaseClient {
  int calls = 0;
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    calls++;
    return http.StreamedResponse(Stream.value(const <int>[]), 200);
  }
}

void main() {
  test('missing consent stops before request hand-off', () async {
    final client = _CaptureClient();
    final transport = AuthenticatedHttpTransport(
      client: client,
      localOnly: false,
      sessionProvider: () async => null,
    );
    final resource = CanonicalResource.fromServerJson({
      'dataset_id': 'dataset-1',
      'workspace_id': 'workspace-1',
      'status': 'active',
    });
    expect(
      () => transport.postJson(
        Uri.parse('https://example.test/data'),
        resource: resource,
      ),
      throwsA(isA<AuthenticatedTransportException>()),
    );
    await Future<void>.delayed(Duration.zero);
    expect(client.calls, 0);
  });

  test('revoked exact consent is rejected before transport', () async {
    final consent = PrivacyConsent.request(
      operation: PrivacyOperation.datasetContent,
      destination: 'https://example.test/data',
      scopeId: 'dataset-1',
    );
    PrivacyConsent.grant(consent);
    PrivacyConsent.revoke(consent);
    expect(
      () => OutboundPrivacyGuard.requireConsent(consent),
      throwsA(isA<PrivacyConsentDenied>()),
    );
  });

  test('caller-shaped resource is not transport-authorized', () async {
    final client = _CaptureClient();
    final transport = AuthenticatedHttpTransport(
      client: client,
      localOnly: false,
      sessionProvider: () async => null,
    );
    final resource = CanonicalResource.fromServerJson({
      'dataset_id': 'dataset-1',
      'workspace_id': 'workspace-1',
      'status': 'active',
    });
    final consent = PrivacyConsent.request(
      operation: PrivacyOperation.datasetContent,
      destination: 'https://example.test/data',
      scopeId: 'dataset-1',
    );
    PrivacyConsent.grant(consent);
    expect(
      () => transport.getJson(
        Uri.parse(consent.destination),
        resource: resource,
        consent: consent,
      ),
      throwsA(isA<AuthenticatedTransportException>()),
    );
    await Future<void>.delayed(Duration.zero);
    expect(client.calls, 0);
  });
}
