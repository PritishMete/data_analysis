import 'dart:convert';
import 'dart:js_interop';

@JS('window.InsightFlowAuthCaptcha.requestOutcome')
external JSPromise<JSString> _requestOutcome(JSString siteKey, JSString action);

Future<String> requestAuthCaptcha(String siteKey, String action) async {
  final raw = await _requestOutcome(siteKey.toJS, action.toJS).toDart;
  final outcome = jsonDecode(raw.toDart);
  if (outcome is Map && outcome['token'] is String) {
    return outcome['token'] as String;
  }
  final code = outcome is Map ? outcome['error'] : null;
  // Never surface arbitrary provider text, tokens or credential material.
  final String message = switch (code) {
    '110100' || '110110' || '110200' || '400020' || '400070' =>
      'CAPTCHA configuration is unavailable for this website. Please contact support.',
    '200100' =>
      'CAPTCHA could not verify your device clock. Check the date and time, then retry.',
    '200500' || 'provider_unavailable' =>
      'CAPTCHA could not connect. Check your internet connection and try again.',
    '110600' || '110620' || 'challenge_timeout' || 'challenge_expired' =>
      'CAPTCHA timed out. Please try again.',
    'unsupported_browser' =>
      'CAPTCHA is not supported in this browser. Try an updated browser.',
    _ => 'CAPTCHA could not be completed. Please try again.',
  };
  throw StateError(message);
}
