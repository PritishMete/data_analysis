import 'dart:io';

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
        '{"dataset_id":"dataset-1","workspace_id":"workspace-1","revision_id":"rev-1","content_description":"customer rows","status":"active"}',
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
      principalId: 'principal-1',
      workspaceId: 'workspace-1',
      revisionId: 'rev-1',
      contentDescription: 'customer rows',
      expiresAt: DateTime.utc(2099),
    );
    PrivacyConsent.grant(consent);
    PrivacyConsent.revoke(consent);
    expect(
      () => OutboundPrivacyGuard.requireConsent(consent),
      throwsA(isA<PrivacyConsentDenied>()),
    );
  });

  test('expired consent is denied even when it was explicitly granted', () {
    final consent = PrivacyConsent.request(
      operation: PrivacyOperation.datasetContent,
      destination: 'https://example.test/data',
      scopeId: 'dataset-1',
      principalId: 'principal-1',
      workspaceId: 'workspace-1',
      revisionId: 'rev-1',
      contentDescription: 'customer rows',
      expiresAt: DateTime.utc(2020),
    );
    PrivacyConsent.grant(consent);
    expect(
      () => OutboundPrivacyGuard.requireConsent(consent),
      throwsA(isA<PrivacyConsentDenied>()),
    );
  });

  test('server resource requires revision and content description', () {
    expect(
      CanonicalResource.fromServerResponse(
        http.Response(
          '{"dataset_id":"dataset-1","workspace_id":"workspace-1","status":"active"}',
          200,
        ),
      ),
      isNull,
    );
  });

  test('managed dataset metadata preserves canonical identity, revision, and hashes', () {
    final resource = CanonicalResource.fromServerMetadata({
      'resource_id': 'dataset-1',
      'dataset_id': 'dataset-1',
      'workspace_id': 'workspace-1',
      'revision': 'v2',
      'current_version': 'v2',
      'content_description': 'Managed dataset CSV: sales',
      'content_sha256': 'a' * 64,
      'schema_sha256': 'b' * 64,
      'status': 'ready',
    });
    expect(resource, isNotNull);
    expect(resource!.id, 'dataset-1');
    expect(resource.datasetId, 'dataset-1');
    expect(resource.revisionId, 'v2');
    expect(resource.contentDescription, 'Managed dataset CSV: sales');
    expect(resource.contentSha256, 'a' * 64);
    expect(resource.schemaSha256, 'b' * 64);
    expect(resource.status, 'ready');
  });

  test('distinct server resource and dataset identities remain bound separately', () {
    final resource = CanonicalResource.fromServerResponse(
      http.Response(
        '{"resource_id":"resource-1","dataset_id":"dataset-1","workspace_id":"workspace-1","revision_id":"rev-1","content_description":"customer rows","status":"active"}',
        200,
      ),
    );
    expect(resource, isNotNull);
    expect(resource!.id, 'resource-1');
    expect(resource.datasetId, 'dataset-1');
  });

  test('upload intent accepts only a server-created processing resource', () {
    final resource = CanonicalResource.fromUploadIntentResponse({
      'resource_id': 'dataset-1',
      'dataset_id': 'dataset-1',
      'workspace_id': 'workspace-1',
      'revision_id': 'upload-dataset-1',
      'content_description': 'Managed dataset CSV: sales',
      'content_sha256': 'a' * 64,
      'status': 'processing',
    });
    expect(resource, isNotNull);
    expect(resource!.status, 'processing');
    expect(
      CanonicalResource.fromServerMetadata({
        'resource_id': 'dataset-1',
        'dataset_id': 'dataset-1',
        'workspace_id': 'workspace-1',
        'revision_id': 'upload-dataset-1',
        'content_description': 'Managed dataset CSV: sales',
        'status': 'processing',
      }),
      isNull,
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
      'revision_id': 'rev-1',
      'content_description': 'customer rows',
      'status': 'active',
    });
    final consent = PrivacyConsent.request(
      operation: PrivacyOperation.datasetContent,
      destination: 'https://example.test/data',
      scopeId: 'dataset-1',
      principalId: 'principal-1',
      workspaceId: 'workspace-1',
      revisionId: 'rev-1',
      contentDescription: 'customer rows',
      expiresAt: DateTime.utc(2099),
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

  test('operation, destination, and scope must match at final hand-off', () {
    final request = PrivacyConsent.request(
      operation: PrivacyOperation.datasetContent,
      destination: 'https://example.test/data',
      scopeId: 'dataset-1',
      principalId: 'principal-1',
      workspaceId: 'workspace-1',
      revisionId: 'rev-1',
      contentDescription: 'customer rows',
      expiresAt: DateTime.utc(2099),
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

  test('consent binds dataset and canonical resource independently', () {
    final consent = PrivacyConsent.request(
      operation: PrivacyOperation.datasetContent,
      destination: 'https://example.test/data',
      scopeId: 'dataset-1',
      datasetId: 'dataset-1',
      canonicalResourceId: 'resource-1',
      principalId: 'principal-1',
      workspaceId: 'workspace-1',
      revisionId: 'rev-1',
      contentDescription: 'customer rows',
      expiresAt: DateTime.utc(2099),
    );
    PrivacyConsent.grant(consent);
    expect(PrivacyConsent.has(consent), isTrue);
    expect(
      PrivacyConsent.has(
        PrivacyConsent.request(
          operation: consent.operation,
          destination: consent.destination,
          scopeId: consent.scopeId,
          datasetId: consent.datasetId,
          canonicalResourceId: 'resource-2',
          principalId: consent.principalId,
          workspaceId: consent.workspaceId,
          revisionId: consent.revisionId,
          contentDescription: consent.contentDescription,
          expiresAt: consent.expiresAt,
        ),
      ),
      isFalse,
    );
  });

  test('server resource preserves distinct dataset and resource identities', () {
    final resource = CanonicalResource.fromServerResponse(
      http.Response(
        '{"resource_id":"resource-1","dataset_id":"dataset-1","workspace_id":"workspace-1","revision_id":"rev-1","content_description":"customer rows","status":"active"}',
        200,
      ),
    );
    expect(resource, isNotNull);
    expect(resource!.id, 'resource-1');
    expect(resource.datasetId, 'dataset-1');
  });

  test('final hand-off uses one authorized session snapshot', () {
    final source = File(
      'lib/core/auth/authenticated_http.dart',
    ).readAsStringSync();
    expect(
      source,
      contains('final workspace = await _resolveWorkspace(session);'),
    );
    expect(
      source,
      contains("'Authorization': 'Bearer \${session.accessToken}'"),
    );
    expect(
      source,
      isNot(
        contains(
          "'Authorization': 'Bearer \${(await _session()).accessToken}'",
        ),
      ),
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
          '{"dataset_id":"dataset-1","workspace_id":"workspace-1","revision_id":"rev-1","content_description":"customer rows","status":"active"}',
          200,
        ),
      );
      final request = PrivacyConsent.request(
        operation: PrivacyOperation.datasetContent,
        destination: 'https://example.test/data',
        scopeId: 'dataset-1',
        principalId: 'principal-1',
        workspaceId: 'workspace-1',
        revisionId: 'rev-1',
        contentDescription: 'customer rows',
        expiresAt: DateTime.utc(2099),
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
    expect(source, contains("method: 'POST'"));
    expect(source, isNot(contains('_client.post(uri')));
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
          '{"dataset_id":"dataset-1","workspace_id":"workspace-1","revision_id":"rev-1","content_description":"customer rows","status":"active"}',
          200,
        ),
      )!;
      final consent = PrivacyConsent.request(
        operation: PrivacyOperation.datasetContent,
        destination: 'https://example.test/data',
        scopeId: resource.id,
        principalId: 'principal-1',
        workspaceId: 'workspace-1',
        revisionId: 'rev-1',
        contentDescription: 'customer rows',
        expiresAt: DateTime.utc(2099),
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
    'stream body factory is not opened when context validation fails',
    () async {
      final client = _CaptureClient();
      var bodyOpened = false;
      final transport = AuthenticatedHttpTransport(
        client: client,
        localOnly: false,
        sessionProvider: () async => null,
      );
      final resource = CanonicalResource.fromServerResponse(
        http.Response(
          '{"dataset_id":"dataset-1","workspace_id":"workspace-1","revision_id":"rev-1","content_description":"customer rows","status":"active"}',
          200,
        ),
      );
      final consent = PrivacyConsent.request(
        operation: PrivacyOperation.datasetContent,
        destination: 'https://example.test/upload',
        scopeId: 'dataset-1',
        principalId: 'principal-1',
        workspaceId: 'workspace-1',
        revisionId: 'rev-1',
        contentDescription: 'customer rows',
        expiresAt: DateTime.utc(2099),
      );
      PrivacyConsent.grant(consent);

      expect(
        () => transport.sendProtectedStream(
          Uri.parse(consent.destination),
          method: 'POST',
          requestHeaders: const {'Content-Type': 'application/octet-stream'},
          contentLength: 1,
          resource: resource,
          consent: consent,
          body: () {
            bodyOpened = true;
            return Stream<List<int>>.value(const [1]);
          },
        ),
        throwsA(isA<AuthenticatedTransportException>()),
      );
      await Future<void>.delayed(Duration.zero);
      expect(bodyOpened, isFalse);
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
