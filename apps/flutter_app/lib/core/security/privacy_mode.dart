/// Local-only remains the safe default, but can be explicitly changed at
/// build time for a deployment that also uses the consent flow.
const bool secureLocalOnly = bool.fromEnvironment(
  'INSIGHTFLOW_SECURE_LOCAL_ONLY',
  defaultValue: true,
);
const bool agenticCategorizationEnabled = true;

enum PrivacyOperation {
  remoteFileUpload,
  powerBiDetailAnalysis,
  datasetCleaning,
  chatPlanning,
  conversationState,
  locationEnrichment,
  currencyRates,
  commandFeedback,
  telemetry,
}

class PrivacyConsentRequest {
  const PrivacyConsentRequest({
    required this.operation,
    required this.destination,
    required this.scopeId,
    required this.dataDescription,
    required this.operationDescription,
    required this.sensitiveContent,
  });

  final PrivacyOperation operation;

  /// The exact URI used by the request, including query parameters.
  final String destination;

  /// A stable, non-secret identifier for the current dataset revision/scope.
  /// Do not use raw workbook values here.
  final String scopeId;
  final String dataDescription;
  final String operationDescription;
  final String sensitiveContent;

  String get explanation =>
      'Data scope: $scopeId\n'
      'Data: $dataDescription\n'
      'Operation: $operationDescription\n'
      'Destination: $destination\n'
      'Sensitive content: $sensitiveContent';

  bool get isComplete => [
    destination,
    scopeId,
    dataDescription,
    operationDescription,
    sensitiveContent,
  ].every((value) => value.trim().isNotEmpty);
}

class PrivacyConsentDenied implements Exception {
  const PrivacyConsentDenied(this.operation, {this.destination, this.scopeId});

  final PrivacyOperation operation;
  final String? destination;
  final String? scopeId;

  @override
  String toString() =>
      'Explicit consent required for ${operation.name}'
      '${destination == null ? '' : ' to $destination'}.';
}

/// Process-local, fail-closed consent. Consent is never inferred from login,
/// secureLocalOnly, or a previous operation and can be revoked immediately.
class PrivacyConsent {
  PrivacyConsent._();

  static final Set<String> _granted = <String>{};

  static String _key(PrivacyConsentRequest request) => [
    request.operation.name,
    request.destination,
    request.scopeId,
    request.dataDescription,
    request.operationDescription,
    request.sensitiveContent,
  ].join('|');

  static bool has(PrivacyConsentRequest request) =>
      request.isComplete && _granted.contains(_key(request));

  static void grant(PrivacyConsentRequest request) {
    _validate(request);
    _granted.add(_key(request));
  }

  static void revoke(PrivacyConsentRequest request) {
    _validate(request);
    _granted.remove(_key(request));
  }

  static PrivacyConsentRequest request({
    required PrivacyOperation operation,
    required String destination,
    required String scopeId,
    required String dataDescription,
    required String operationDescription,
    required String sensitiveContent,
  }) {
    final result = PrivacyConsentRequest(
      operation: operation,
      destination: destination,
      scopeId: scopeId,
      dataDescription: dataDescription,
      operationDescription: operationDescription,
      sensitiveContent: sensitiveContent,
    );
    _validate(result);
    return result;
  }

  static void _validate(PrivacyConsentRequest request) {
    if (!request.isComplete) {
      throw ArgumentError.value(
        request,
        'request',
        'Consent must identify the exact destination, data scope, data, '
            'operation, and sensitive content.',
      );
    }
  }

  static void revokeAll() => _granted.clear();
}
