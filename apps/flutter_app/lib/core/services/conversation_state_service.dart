import 'dart:convert';

import 'package:http/http.dart' as http;
import '../config/backend_origin.dart';
import '../security/outbound_privacy_guard.dart';
import '../security/privacy_mode.dart';

/// Local-only client for InsightFlow's structured conversation-state APIs.
///
/// These endpoints never need dataset values and are deliberately separate
/// from Gemini-backed reasoning. The backend stores only bounded analytical
/// context (scope, filters, selected entity, history and report metadata).
class ConversationStateService {
  ConversationStateService({http.Client? client, Uri? baseUri})
    : _client = client ?? http.Client(),
      _baseUri = baseUri ?? Uri.parse(insightFlowBackendOrigin);

  final http.Client _client;
  final Uri _baseUri;

  Uri _uri(String path) => _baseUri.resolve(path);

  bool get _localOnly {
    if (!secureLocalOnly) return false;
    final host = _baseUri.host.toLowerCase();
    return host != 'localhost' && host != '127.0.0.1' && host != '::1';
  }

  void _requireConsent(Uri uri, PrivacyConsentRequest? consent) {
    if (_isLoopback) return;
    OutboundPrivacyGuard.requireConsentFor(
      operation: PrivacyOperation.conversationState,
      destination: uri.toString(),
      request: consent,
    );
  }

  Future<Map<String, dynamic>> meta(
    String text, {
    PrivacyConsentRequest? consent,
  }) async {
    if (_localOnly) return _blocked('Conversation metadata is local-only.');
    final uri = _uri('/v1/assistant/meta');
    _requireConsent(uri, consent);
    final response = await _client
        .post(
          uri,
          headers: const {'content-type': 'application/x-www-form-urlencoded'},
          body: {'text': text, 'surface': 'detail_analysis'},
        )
        .timeout(const Duration(seconds: 15));
    return _decode(
      response,
      'Could not answer this InsightFlow help question.',
    );
  }

  Future<Map<String, dynamic>> suggestions({
    required String sessionId,
    Map<String, dynamic> context = const <String, dynamic>{},
    int limit = 5,
    PrivacyConsentRequest? consent,
  }) async {
    if (_localOnly) return _blocked('Conversation suggestions are local-only.');
    final uri = _uri('/v1/conversation/suggestions');
    _requireConsent(uri, consent);
    final response = await _client
        .post(
          uri,
          headers: const {'content-type': 'application/json'},
          body: jsonEncode({
            'session_id': sessionId,
            'context': context,
            'limit': limit,
          }),
        )
        .timeout(const Duration(seconds: 15));
    return _decode(response, 'Could not load suggested next questions.');
  }

  Future<Map<String, dynamic>> summary(
    String sessionId, {
    PrivacyConsentRequest? consent,
  }) async {
    if (_localOnly) return _blocked('Conversation summaries are local-only.');
    final uri = _uri(
      '/v1/conversation/summary/${Uri.encodeComponent(sessionId)}',
    );
    _requireConsent(uri, consent);
    final response = await _client
        .get(uri)
        .timeout(const Duration(seconds: 15));
    return _decode(response, 'Could not summarize this analysis session.');
  }

  Future<Map<String, dynamic>> state(
    String sessionId, {
    PrivacyConsentRequest? consent,
  }) async {
    if (_localOnly) return _blocked('Conversation state is local-only.');
    final uri = _uri(
      '/v1/conversation/state/${Uri.encodeComponent(sessionId)}',
    );
    _requireConsent(uri, consent);
    final response = await _client
        .get(uri)
        .timeout(const Duration(seconds: 15));
    return _decode(response, 'Could not read this analysis session.');
  }

  Future<Map<String, dynamic>> update({
    required String sessionId,
    required Map<String, dynamic> update,
    PrivacyConsentRequest? consent,
  }) async {
    if (_localOnly) return _blocked('Conversation state is local-only.');
    final uri = _uri('/v1/conversation/state/update');
    _requireConsent(uri, consent);
    final response = await _client
        .post(
          uri,
          headers: const {'content-type': 'application/json'},
          body: jsonEncode({'session_id': sessionId, 'update': update}),
        )
        .timeout(const Duration(seconds: 15));
    return _decode(response, 'Could not update this analysis session.');
  }

  Future<Map<String, dynamic>> reset(
    String sessionId, {
    PrivacyConsentRequest? consent,
  }) async {
    if (_localOnly) return _blocked('Conversation state is local-only.');
    final uri = _uri(
      '/v1/conversation/reset/${Uri.encodeComponent(sessionId)}',
    );
    _requireConsent(uri, consent);
    final response = await _client
        .post(uri)
        .timeout(const Duration(seconds: 15));
    return _decode(response, 'Could not reset this analysis session.');
  }

  Future<Map<String, dynamic>> snapshot(
    String sessionId, {
    PrivacyConsentRequest? consent,
  }) async {
    if (_localOnly) return _blocked('Conversation state is local-only.');
    final uri = _uri(
      '/v1/conversation/transaction/${Uri.encodeComponent(sessionId)}/snapshot',
    );
    _requireConsent(uri, consent);
    final response = await _client
        .post(uri)
        .timeout(const Duration(seconds: 15));
    return _decode(response, 'Could not snapshot this analysis session.');
  }

  Future<Map<String, dynamic>> restore({
    required String sessionId,
    required Map<String, dynamic> snapshot,
    PrivacyConsentRequest? consent,
  }) async {
    if (_localOnly) return _blocked('Conversation state is local-only.');
    final uri = _uri(
      '/v1/conversation/transaction/${Uri.encodeComponent(sessionId)}/restore',
    );
    _requireConsent(uri, consent);
    final response = await _client
        .post(
          uri,
          headers: const {'content-type': 'application/json'},
          body: jsonEncode({'snapshot': snapshot}),
        )
        .timeout(const Duration(seconds: 15));
    return _decode(response, 'Could not restore the last good analysis state.');
  }

  bool get _isLoopback {
    final host = _baseUri.host.toLowerCase();
    return host == 'localhost' || host == '127.0.0.1' || host == '::1';
  }

  Map<String, dynamic> _blocked(String message) => {
    'success': false,
    'error': 'SECURE_LOCAL_ONLY',
    'message': message,
  };

  Map<String, dynamic> _decode(http.Response response, String fallback) {
    dynamic decoded;
    try {
      decoded = jsonDecode(response.body);
    } catch (_) {
      throw FormatException(fallback);
    }
    if (decoded is! Map) throw FormatException(fallback);
    final map = Map<String, dynamic>.from(decoded);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw FormatException(map['error']?.toString() ?? fallback);
    }
    if (map['success'] == false) {
      throw FormatException(map['error']?.toString() ?? fallback);
    }
    return map;
  }

  void dispose() => _client.close();
}
