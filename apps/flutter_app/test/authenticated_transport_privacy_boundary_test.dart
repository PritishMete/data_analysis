import 'dart:io';

import 'dart:convert';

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
  setUp(PrivacyConsent.revokeAll);

  test('missing consent stops before request hand-off', () async {
    final client = _CaptureClient();
    final transport = AuthenticatedHttpTransport(
      client: client,
      localOnly: false,
      sessionProvider: () async => null,
    );
    final resource = CanonicalResource.fromServerResponse(
      http.Response(
        '{"dataset_id":"dataset-1","workspace_id":"workspace-1","revision":"v1","status":"active","content_sha256":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"}',
        200,
      ),
    );
    expect(resource, isNotNull);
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

  test('server resource preserves revision, content identity, and lifecycle status', () {
    final resource = CanonicalResource.fromServerResponse(
      http.Response(jsonEncode({
        'dataset_id': 'dataset-1',
        'workspace_id': 'workspace-1',
        'revision': 'v2',
        'current_version': 'v2',
        'status': 'ready',
        'content_sha256': 'a' * 64,
        'schema_sha256': 'b' * 64,
      }), 200),
    );

    expect(resource, isNotNull);
    expect(resource!.id, 'dataset-1');
    expect(resource.revision, 'v2');
    expect(resource.contentSha256, 'a' * 64);
    expect(resource.schemaSha256, 'b' * 64);
    expect(resource.status, 'ready');
  });

  test('deleted or incomplete server resource cannot reach content transport', () {
    expect(
      CanonicalResource.fromServerResponse(http.Response(jsonEncode({
        'dataset_id': 'dataset-1',
        'workspace_id': 'workspace-1',
        'revision': 'v2',
        'status': 'deleted',
        'content_sha256': 'a' * 64,
      }), 200)),
      isNull,
    );
    expect(
      CanonicalResource.fromServerResponse(http.Response(jsonEncode({
        'dataset_id': 'dataset-1',
        'workspace_id': 'workspace-1',
        'status': 'ready',
      }), 200)),
      isNull,
    );
  });

  test('operation, destination, and scope must match at final hand-off', () {
    final request = PrivacyConsent.request(
      operation: PrivacyOperation.datasetContent,
      destination: 'https://example.test/data',
      scopeId: 'dataset-1',
    );
    PrivacyConsent.grant(request);
    expect(
      () => OutboundPrivacyGuard.requireConsentFor(
        operation: PrivacyOperation.controlPlane,
        destination: request.destination,
        request: request,
      ),
      throwsA(isA<PrivacyConsentDenied>()),
    );
    expect(
      () => OutboundPrivacyGuard.requireConsentFor(
        operation: PrivacyOperation.datasetContent,
        destination: 'https://example.test/other',
        request: request,
      ),
      throwsA(isA<PrivacyConsentDenied>()),
    );
  });

  test(
    'local-only content denial happens before session or client hand-off',
    () async {
      final client = _CaptureClient();
      final transport = AuthenticatedHttpTransport(
        client: client,
        localOnly: true,
        sessionProvider: () async => null,
      );
      final resource = CanonicalResource.fromServerResponse(
        http.Response(
          '{"dataset_id":"dataset-1","workspace_id":"workspace-1","revision":"v1","status":"active","content_sha256":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"}',
          200,
        ),
      );
      final request = PrivacyConsent.request(
        operation: PrivacyOperation.datasetContent,
        destination: 'https://example.test/data',
        scopeId: 'dataset-1',
      );
      PrivacyConsent.grant(request);
      expect(
        () => transport.getJson(
          Uri.parse(request.destination),
          resource: resource,
          consent: request,
        ),
        throwsA(isA<AuthenticatedTransportException>()),
      );
      expect(client.calls, 0);
    },
  );

  test('transport source has no raw, multipart, stream, or Dio bypass', () {
    final source = File(
      'lib/core/auth/authenticated_http.dart',
    ).readAsStringSync();
    expect(source, contains('ensureSession()'));
    expect(source, contains('_hasCurrentBearerSession'));
    expect(source, contains('getControlPlane'));
    expect(source, contains('sendProtected'));
    expect(source, contains('requestJson'));
    expect(source, isNot(contains('Future<Map<String, String>> headers(')));
    expect(source, isNot(contains('Dio(')));
  });

  test(
    'protected request factories support verbs and streams after denial checks',
    () async {
      final client = _CaptureClient();
      final transport = AuthenticatedHttpTransport(
        client: client,
        localOnly: false,
        sessionProvider: () async => null,
      );
      final resource = CanonicalResource.fromServerResponse(
        http.Response(
          '{"dataset_id":"dataset-1","workspace_id":"workspace-1","revision":"v1","status":"active","content_sha256":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"}',
          200,
        ),
      )!;
      final consent = PrivacyConsent.request(
        operation: PrivacyOperation.datasetContent,
        destination: 'https://example.test/data',
        scopeId: resource.id,
      );
      PrivacyConsent.grant(consent);
      expect(
        () => transport.sendProtected(
          Uri.parse(consent.destination),
          method: 'PUT',
          resource: resource,
          consent: consent,
          build: (headers) async =>
              http.StreamedRequest('PUT', Uri.parse(consent.destination)),
        ),
        throwsA(isA<AuthenticatedTransportException>()),
      );
      expect(client.calls, 0);
    },
  );

  test(
    'control-plane stream is separate and still fails before hand-off',
    () async {
      final client = _CaptureClient();
      final transport = AuthenticatedHttpTransport(
        client: client,
        sessionProvider: () async => null,
      );
      expect(
        () => transport.sendControlPlane(
          Uri.parse('https://example.test/authz'),
          build: (headers) async =>
              http.Request('POST', Uri.parse('https://example.test/authz')),
        ),
        throwsA(isA<AuthenticatedTransportException>()),
      );
      expect(client.calls, 0);
    },
  );
}
