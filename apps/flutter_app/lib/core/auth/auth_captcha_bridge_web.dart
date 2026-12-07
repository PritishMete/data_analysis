import 'dart:convert';
import 'dart:js_interop';

import 'captcha_timeout.dart';

import '../services/diagnostic_telemetry_service.dart';

@JS('window.InsightFlowAuthCaptcha.requestOutcome')
external JSPromise<JSString> _requestOutcome(
  JSString siteKey, JSString action, JSFunction onDiagnostic, JSString fallbackKey,
);

@JS('window.InsightFlowAuthCaptcha.preload')
external JSPromise<JSBoolean> _preload();

Future<void> preloadAuthCaptcha() async {
  try {
    await _preload().toDart;
  } catch (_) {
    // Loading ahead is optional. The explicit challenge remains fail closed.
  }
}

// Accept only known provider code families or fixed internal lifecycle codes.
String _safeCode(Object? value) {
  if (value is! String) return 'provider_unavailable';
  if (RegExp(r'^(110100|110110|110200|110600|110620|200100|200500|300\d{3}|400020|400070|600\d{3})$').hasMatch(value)) {
    return value;
  }
  const internalCodes = {
    'provider_unavailable', 'script_load_failed', 'render_failed',
    'dialog_unavailable', 'challenge_timeout', 'challenge_expired',
    'interactive_timeout', 'challenge_slow', 'unsupported_browser',
    'invalid_token', 'cancelled', 'bridge_failure',
  };
  return internalCodes.contains(value) ? value : 'provider_unavailable';
}

Future<String> requestAuthCaptcha(String siteKey, String action) async {
  final correlation = InsightFlowDiagnosticTelemetry.correlationId('captcha');
  final timer = Stopwatch()..start();
  void report(String stage, String status, [String? code]) {
    try {
      InsightFlowDiagnosticTelemetry.record(
        category: 'captcha',
        status: status,
        stage: stage,
        component: 'turnstile',
        operation: action,
        code: code,
        correlation: correlation,
        metadata: {'duration_ms': timer.elapsedMilliseconds},
      );
    } catch (_) {
      // Diagnostics must never alter the security decision.
    }
  }

  report('captcha_challenge_started', 'started');
  final Object? outcome;
  try {
    final raw = await _requestOutcome(
      siteKey.toJS,
      action.toJS,
      ((JSString code) {
        report('captcha_provider_event', 'warning', _safeCode(code.toDart));
      }).toJS,
      const String.fromEnvironment('INSIGHTFLOW_HCAPTCHA_SITE_KEY').toJS,
    ).toDart;
    outcome = jsonDecode(raw.toDart);
  } catch (_) {
    report('captcha_challenge_failed', 'failed', 'bridge_failure');
    throw StateError('CAPTCHA could not connect. Check your internet connection and try again.');
  }

  if (outcome is Map && outcome['token'] is String) {
    final token = outcome['token'] as String;
    if (token.isEmpty) {
      report('captcha_challenge_cancelled', 'cancelled', 'cancelled');
      return '';
    }
    if (token.trim().isNotEmpty && token.length <= 2048) {
      report('captcha_challenge_completed', 'success');
      return token;
    }
    report('captcha_challenge_failed', 'failed', 'invalid_token');
    throw StateError('CAPTCHA verification failed. Please try again.');
  }
  final code = _safeCode(outcome is Map ? outcome['error'] : null);
  // Only allowlisted codes, never raw provider payloads or the verification token.
  report('captcha_challenge_failed', 'failed', code);
  if (outcome is Map && outcome['lastProviderCode'] != null) {
    report('captcha_last_provider_error', 'failed', _safeCode(outcome['lastProviderCode']));
  }
  final String message = switch (code) {
    '110100' || '110110' || '110200' || '400020' || '400070' =>
      'CAPTCHA configuration is unavailable for this website. Please contact support.',
    '200100' =>
      'CAPTCHA could not verify your device clock. Check the date and time, then retry.',
    '200500' || 'provider_unavailable' || 'script_load_failed' || 'render_failed' =>
      'CAPTCHA could not connect. Check your internet connection and try again.',
    '110600' || '110620' || 'challenge_timeout' || 'challenge_expired' ||
    'interactive_timeout' => throw CaptchaTimeout(
        code.startsWith('110') ? code : _safeCode(outcome is Map ? outcome['lastProviderCode'] : null),
      ),
    'unsupported_browser' =>
      'CAPTCHA is not supported in this browser. Try an updated browser.',
    _ => 'CAPTCHA could not be completed. Please try again.',
  };
  throw StateError(message);
}
