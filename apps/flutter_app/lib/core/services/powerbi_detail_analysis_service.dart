import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:http/http.dart' as http;
import '../config/backend_origin.dart';
import '../security/outbound_privacy_guard.dart';
import '../security/privacy_mode.dart';

/// Sends Power BI-exported tables to the remote profiling endpoints only
/// after a scoped, explicit consent decision. Secure-local mode is an absolute
/// block because this service has no local equivalent.
class PowerBiDetailAnalysisService {
  PowerBiDetailAnalysisService({http.Client? client})
    : _client = client ?? http.Client();

  final http.Client _client;

  static Uri get endpoint =>
      Uri.parse('$insightFlowBackendOrigin/powerbi/detail-analysis');
  static Uri get customerCleanEndpoint =>
      Uri.parse('$insightFlowBackendOrigin/powerbi/customer-clean');
  static Uri get productCleanEndpoint =>
      Uri.parse('$insightFlowBackendOrigin/powerbi/product-clean');
  static Uri get orderCleanEndpoint =>
      Uri.parse('$insightFlowBackendOrigin/powerbi/order-clean');
  static Uri get dateDimensionEndpoint =>
      Uri.parse('$insightFlowBackendOrigin/powerbi/date-dimension');
  static Uri get businessAnalysisEndpoint =>
      Uri.parse('$insightFlowBackendOrigin/powerbi/business-analysis');
  static Uri get dashboardEndpoint =>
      Uri.parse('$insightFlowBackendOrigin/powerbi/dashboard');

  Future<Map<String, dynamic>> _sendMultipart({
    required Uri endpoint,
    required List<PlatformFile> files,
    required PrivacyConsentRequest? consent,
    Map<String, String> fields = const <String, String>{},
  }) async {
    if (secureLocalOnly) {
      throw const PrivacyConsentDenied(PrivacyOperation.powerBiDetailAnalysis);
    }
    if (files.isEmpty) {
      throw const FormatException('Select at least one dataset to analyze.');
    }

    final request = http.MultipartRequest('POST', endpoint);
    request.fields.addAll(fields);
    var fileCount = 0;
    for (final file in files) {
      final bytes = file.bytes;
      if (bytes == null || bytes.isEmpty) continue;
      request.files.add(
        http.MultipartFile.fromBytes('files', bytes, filename: file.name),
      );
      fileCount++;
    }
    if (fileCount == 0) {
      throw const FormatException('Could not read the selected datasets.');
    }

    // Keep this immediately before the transport hand-off. The request body
    // is already assembled, so the consent covers the actual operation.
    OutboundPrivacyGuard.requireConsentFor(
      operation: PrivacyOperation.powerBiDetailAnalysis,
      destination: request.url.toString(),
      request: consent,
    );
    final streamed = await _client
        .send(request)
        .timeout(const Duration(minutes: 5));
    final response = await http.Response.fromStream(streamed);
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException(
        'Detail Analysis returned an invalid response.',
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw FormatException(
        decoded['error']?.toString() ?? 'Power BI Detail Analysis failed.',
      );
    }
    return decoded;
  }

  Future<Map<String, dynamic>> analyze(
    List<PlatformFile> files, {
    PrivacyConsentRequest? consent,
  }) => _sendMultipart(endpoint: endpoint, files: files, consent: consent);

  Future<Map<String, dynamic>> cleanCustomer(
    List<PlatformFile> files, {
    PrivacyConsentRequest? consent,
  }) => _sendMultipart(
    endpoint: customerCleanEndpoint,
    files: files,
    consent: consent,
  );

  Future<Map<String, dynamic>> cleanProduct(
    List<PlatformFile> files, {
    PrivacyConsentRequest? consent,
  }) => _sendMultipart(
    endpoint: productCleanEndpoint,
    files: files,
    consent: consent,
  );

  Future<Map<String, dynamic>> cleanOrders(
    List<PlatformFile> files, {
    PrivacyConsentRequest? consent,
  }) => _sendMultipart(
    endpoint: orderCleanEndpoint,
    files: files,
    consent: consent,
  );

  Future<Map<String, dynamic>> buildDateDimension(
    List<PlatformFile> files, {
    PrivacyConsentRequest? consent,
  }) => _sendMultipart(
    endpoint: dateDimensionEndpoint,
    files: files,
    consent: consent,
  );

  Future<Map<String, dynamic>> analyzeBusinessModel(
    List<PlatformFile> files, {
    Map<String, dynamic> filters = const <String, dynamic>{},
    String? query,
    Map<String, dynamic> context = const <String, dynamic>{},
    Map<String, dynamic>? predicate,
    PrivacyConsentRequest? consent,
  }) {
    final fields = <String, String>{};
    for (final entry in filters.entries) {
      if (entry.value != null && entry.value.toString().isNotEmpty) {
        fields[entry.key] = entry.value is List
            ? jsonEncode(entry.value)
            : entry.value.toString();
      }
    }
    if (query != null && query.trim().isNotEmpty) fields['query'] = query;
    if (context.isNotEmpty) fields['context_json'] = jsonEncode(context);
    if (predicate != null) fields['predicate_json'] = jsonEncode(predicate);
    fields['active_filters_json'] = jsonEncode(filters);
    return _sendMultipart(
      endpoint: businessAnalysisEndpoint,
      files: files,
      fields: fields,
      consent: consent,
    );
  }

  Future<Map<String, dynamic>> buildDashboard(
    List<PlatformFile> files, {
    int? year,
    String? region,
    String? category,
    PrivacyConsentRequest? consent,
  }) => _sendMultipart(
    endpoint: dashboardEndpoint,
    files: files,
    consent: consent,
    fields: {
      if (year != null) 'year': year.toString(),
      if (region != null) 'region': region,
      if (category != null) 'category': category,
    },
  );
}
