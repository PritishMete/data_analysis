import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config/backend_origin.dart';
import 'auth_captcha_bridge_stub.dart'
    if (dart.library.js_interop) 'auth_captcha_bridge_web.dart' as bridge;

/// Resolve a fresh token for one explicit auth operation. An enabled
/// deployment never continues with an empty, cancelled or failed challenge.
Future<String?> resolveAuthCaptchaToken({
  required bool enabled,
  required String siteKey,
  required String action,
  required Future<String> Function(String siteKey, String action) challenge,
}) async {
  if (!enabled) return null;
  if (siteKey.trim().isEmpty) {
    throw StateError('CAPTCHA is not configured. Please contact support.');
  }
  String token;
  try {
    token = (await challenge(siteKey, action)).trim();
  } on StateError catch (error) {
    const safeMessages = {
      'CAPTCHA configuration is unavailable for this website. Please contact support.',
      'CAPTCHA could not verify your device clock. Check the date and time, then retry.',
      'CAPTCHA could not connect. Check your internet connection and try again.',
      'CAPTCHA timed out. Please try again.',
      'CAPTCHA is not supported in this browser. Try an updated browser.',
    };
    if (safeMessages.contains(error.message)) rethrow;
    throw StateError('CAPTCHA could not be completed. Please try again.');
  } catch (_) {
    throw StateError('CAPTCHA could not be completed. Please try again.');
  }
  if (token.isEmpty) {
    throw StateError('CAPTCHA was cancelled. Please try again.');
  }
  if (token.length > 2048) {
    throw StateError('CAPTCHA verification failed. Please try again.');
  }
  return token;
}

/// Google redirect OAuth does not accept Supabase's captchaToken argument.
/// Verify its token once with the InsightFlow backend before initiating OAuth.
/// The endpoint does not issue a session or grant any authorization.
Future<void> verifyGoogleCaptchaToken({
  required http.Client client,
  required Uri endpoint,
  required String token,
}) async {
  if (token.isEmpty || token.length > 2048) {
    throw StateError('CAPTCHA verification failed. Please try again.');
  }
  final http.Response response;
  try {
    response = await client.post(
      endpoint,
      headers: const {'Content-Type': 'application/json'},
      body: jsonEncode({'token': token}),
    ).timeout(const Duration(seconds: 15));
  } catch (_) {
    throw StateError('CAPTCHA verification is unavailable. Please try again.');
  }
  if (response.statusCode != 204) {
    throw StateError('CAPTCHA verification failed. Please try again.');
  }
}

abstract final class InsightFlowAuthCaptcha {
  static const enabled = bool.fromEnvironment('INSIGHTFLOW_CAPTCHA_ENABLED');
  static const siteKey = String.fromEnvironment('INSIGHTFLOW_TURNSTILE_SITE_KEY');

  static Future<String?> requestToken(String action) => resolveAuthCaptchaToken(
    enabled: enabled, siteKey: siteKey, action: action,
    challenge: bridge.requestAuthCaptcha,
  );

  static Future<void> verifyGoogle() async {
    final token = await requestToken('google_sign_in');
    if (token == null) return; // Only possible when rollout is disabled.
    final client = http.Client();
    try {
      await verifyGoogleCaptchaToken(
        client: client,
        endpoint: Uri.parse('$insightFlowBackendOrigin/v1/authz/captcha/google'),
        token: token,
      );
    } finally {
      client.close();
    }
  }
}
