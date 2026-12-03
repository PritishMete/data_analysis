import 'dart:convert';

enum PrivacyOperation { datasetContent, controlPlane }

class PrivacyConsentRequest {
  const PrivacyConsentRequest({
    required this.operation,
    required this.destination,
    required this.scopeId,
    required this.principalId,
    required this.workspaceId,
    required this.revisionId,
    required this.contentDescription,
    required this.expiresAt,
    String? datasetId,
    String? canonicalResourceId,
    this.dataDescription = '',
    this.operationDescription = '',
    this.sensitiveContent = '',
  }) : datasetId = datasetId ?? scopeId,
       canonicalResourceId = canonicalResourceId ?? scopeId;
  final PrivacyOperation operation;
  final String destination;
  final String scopeId;

  /// The dataset bound to this grant. Kept separate from [scopeId] for the
  /// unified transport contract while preserving existing callers.
  final String datasetId;

  /// The exact server-derived resource identity authorized by this grant.
  final String canonicalResourceId;
  final String principalId;
  final String workspaceId;
  final String revisionId;
  final String contentDescription;
  final DateTime expiresAt;
  final String dataDescription;
  final String operationDescription;
  final String sensitiveContent;
  bool get isComplete =>
      destination.trim().isNotEmpty &&
      scopeId.trim().isNotEmpty &&
      datasetId.trim().isNotEmpty &&
      canonicalResourceId.trim().isNotEmpty &&
      principalId.trim().isNotEmpty &&
      workspaceId.trim().isNotEmpty &&
      revisionId.trim().isNotEmpty &&
      contentDescription.trim().isNotEmpty;
  bool get isUnexpired => DateTime.now().toUtc().isBefore(expiresAt.toUtc());
}

class PrivacyConsentDenied implements Exception {
  const PrivacyConsentDenied(this.operation, {this.destination, this.scopeId});
  final PrivacyOperation operation;
  final String? destination;
  final String? scopeId;
}

class PrivacyConsent {
  PrivacyConsent._();
  static final Set<String> _granted = <String>{};
  static String _key(PrivacyConsentRequest r) =>
      '${r.operation.name}|${r.destination}|${r.scopeId}|${r.datasetId}|${r.canonicalResourceId}|${r.principalId}|${r.workspaceId}|${r.revisionId}|${r.expiresAt.toUtc().toIso8601String()}|${r.contentDescription}|${r.dataDescription}|${r.operationDescription}|${r.sensitiveContent}';
  static bool has(PrivacyConsentRequest r) =>
      r.isComplete && r.isUnexpired && _granted.contains(_key(r));
  static PrivacyConsentRequest request({
    required PrivacyOperation operation,
    required String destination,
    required String scopeId,
    required String principalId,
    required String workspaceId,
    required String revisionId,
    required String contentDescription,
    required DateTime expiresAt,
    String? datasetId,
    String? canonicalResourceId,
    String dataDescription = '',
    String operationDescription = '',
    String sensitiveContent = '',
  }) => PrivacyConsentRequest(
    operation: operation,
    destination: destination,
    scopeId: scopeId,
    principalId: principalId,
    workspaceId: workspaceId,
    revisionId: revisionId,
    contentDescription: contentDescription,
    expiresAt: expiresAt,
    datasetId: datasetId,
    canonicalResourceId: canonicalResourceId,
    dataDescription: dataDescription,
    operationDescription: operationDescription,
    sensitiveContent: sensitiveContent,
  );
  static void grant(PrivacyConsentRequest r) {
    if (!r.isComplete) throw ArgumentError.value(r, 'request');
    _granted.add(_key(r));
  }

  static void revoke(PrivacyConsentRequest r) => _granted.remove(_key(r));
  static void revokeAll() => _granted.clear();
}

class OutboundPrivacyGuard {
  static void requireConsent(PrivacyConsentRequest request) {
    if (!PrivacyConsent.has(request)) {
      throw PrivacyConsentDenied(
        request.operation,
        destination: request.destination,
        scopeId: request.scopeId,
      );
    }
  }

  static void requireConsentFor({
    required PrivacyOperation operation,
    required String destination,
    required PrivacyConsentRequest? request,
  }) {
    if (request == null ||
        request.operation != operation ||
        request.destination != destination) {
      throw PrivacyConsentDenied(operation, destination: destination);
    }
    requireConsent(request);
  }

  static const Set<String> forbiddenKeys = {
    'rows',
    'row_data',
    'data',
    'dataset',
    'dataset_rows',
    'records',
    'values',
    'value',
    'distinct_values',
    'sample',
    'samples',
    'sample_values',
    'column_samples',
    'cells',
    'cell_values',
    'preview',
    'csv',
    'file',
    'file_name',
    'filename',
    'file_bytes',
    'upload',
    'workbook',
    'dataframe',
    'df',
    'raw_data',
    'raw_rows',
    'sheet_data',
    'sheet_name',
    'sheet_names',
    'original_columns',
    'raw_columns',
  };

  static final RegExp _safeAliasPattern = RegExp(
    r'^(?:column|field|entity)_[0-9]{3}$',
    caseSensitive: false,
  );

  static void validateMetadataOnlyPayload(
    Object? payload, {
    String path = 'payload',
  }) {
    void scan(dynamic value, String currentPath) {
      if (value is Map) {
        for (final entry in value.entries) {
          final key = entry.key.toString();
          if (forbiddenKeys.contains(key.toLowerCase())) {
            throw StateError(
              'Forbidden outbound workbook content at $currentPath.$key',
            );
          }
          scan(entry.value, '$currentPath.$key');
        }
        return;
      }
      if (value is List) {
        for (var i = 0; i < value.length; i++) {
          scan(value[i], '$currentPath[$i]');
        }
      }
    }

    scan(payload, path);
  }

  static void validateFilterPlannerPayload({
    required String text,
    required List<String> availableColumns,
  }) {
    validateMetadataOnlyPayload({
      'text': text,
      'available_columns': availableColumns,
    });

    if (text.trim().isEmpty) {
      throw StateError('Filter planner text is empty.');
    }
    if (availableColumns.isEmpty) {
      throw StateError('Filter planner requires at least one column.');
    }
  }

  static bool isSafeAlias(String value) =>
      _safeAliasPattern.hasMatch(value.trim());

  static Map<String, String> buildSequentialAliases(
    List<String> values, {
    String prefix = 'entity',
  }) {
    final out = <String, String>{};
    for (var i = 0; i < values.length; i++) {
      out[values[i]] = '${prefix}_${(i + 1).toString().padLeft(3, '0')}';
    }
    return out;
  }

  static String replaceTokens(String input, Map<String, String> replacements) {
    var output = input;
    if (replacements.isEmpty) return output;
    final sources = replacements.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    for (final source in sources) {
      final replacement = replacements[source] ?? source;
      if (source.trim().isEmpty) continue;
      final pattern = RegExp(
        r'(?<!\w)' + RegExp.escape(source) + r'(?!\w)',
        caseSensitive: false,
      );
      output = output.replaceAll(pattern, replacement);
    }
    return output;
  }

  static dynamic remapValues(dynamic value, Map<String, String> reverseMap) {
    if (reverseMap.isEmpty) return value;
    if (value is Map) {
      return {
        for (final entry in value.entries)
          entry.key: remapValues(entry.value, reverseMap),
      };
    }
    if (value is List) {
      return value.map((item) => remapValues(item, reverseMap)).toList();
    }
    if (value is String) {
      return reverseMap[value] ?? value;
    }
    return value;
  }

  static Map<String, dynamic> remapPlanValues(
    Map<String, dynamic> plan,
    Map<String, String> reverseMap,
  ) {
    final mapped = remapValues(plan, reverseMap);
    if (mapped is Map<String, dynamic>) {
      return mapped;
    }
    return jsonDecode(jsonEncode(mapped)) as Map<String, dynamic>;
  }
}
