import 'dart:convert';
import 'package:http/http.dart' as http;
import '../security/outbound_privacy_guard.dart';
import '../security/privacy_mode.dart';
import '../config/backend_origin.dart';

final String _locationBackendUrl = insightFlowBackendOrigin;

Future<Map<String, dynamic>> detectMissingLocations({
  required List<String> columns,
  required List<Map<String, dynamic>> rows,
  PrivacyConsentRequest? consent,
  http.Client? client,
}) async {
  if (secureLocalOnly) {
    return {
      "success": false,
      "error": "Remote location detection is disabled in secure local mode.",
    };
  }
  try {
    final uri = Uri.parse("$_locationBackendUrl/location/enrich");
    OutboundPrivacyGuard.requireConsentFor(
      operation: PrivacyOperation.locationEnrichment,
      destination: uri.toString(),
      request: consent,
    );
    final transport = client ?? http.Client();
    final response = await transport
        .post(
          uri,
          headers: {"Content-Type": "application/json"},
          body: jsonEncode({
            "columns": columns,
            "rows": rows,
            "preview_only": true,
          }),
        )
        .timeout(const Duration(seconds: 120));
    if (client == null) transport.close();

    if (response.statusCode < 200 || response.statusCode >= 300) {
      try {
        final body = jsonDecode(response.body);
        return {
          "success": false,
          "error":
              body["detail"] ??
              "Location service failed (${response.statusCode}).",
        };
      } catch (_) {
        return {
          "success": false,
          "error": "Location service failed (${response.statusCode}).",
        };
      }
    }
    return jsonDecode(response.body) as Map<String, dynamic>;
  } catch (e) {
    return {
      "success": false,
      "error": "Could not reach the location agent: $e",
    };
  }
}
