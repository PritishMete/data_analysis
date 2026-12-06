import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../lib/core/auth/auth_captcha.dart';

void main() {
  test('disabled rollout never opens a challenge', () async {
    expect(await resolveAuthCaptchaToken(
      enabled: false, siteKey: '', action: 'sign_up',
      challenge: (_, _) async => throw StateError('must not open'),
    ), isNull);
  });

  test('enabled CAPTCHA uses a fresh provider token for every action', () async {
    var requests = 0;
    Future<String> challenge(String key, String action) async {
      expect(key, 'configured-site-key');
      expect(action, 'sign_up');
      return 'fresh-${++requests}';
    }
    for (var i = 1; i <= 2; i++) {
      expect(await resolveAuthCaptchaToken(
        enabled: true, siteKey: 'configured-site-key', action: 'sign_up',
        challenge: challenge,
      ), 'fresh-$i');
    }
  });

  test('enabled CAPTCHA fails closed on missing key, cancellation and provider failure', () async {
    for (final entry in <(String, Future<String> Function(String, String))>[
      ('', (_, _) async => 'token'),
      ('configured-site-key', (_, _) async => ''),
      ('configured-site-key', (_, _) async => throw StateError('provider unavailable')),
    ]) {
      await expectLater(resolveAuthCaptchaToken(
        enabled: true, siteKey: entry.$1, action: 'password_sign_in',
        challenge: entry.$2,
      ), throwsStateError);
    }
  });

  test('safe challenge failures remain actionable without exposing raw errors', () async {
    const safe = 'CAPTCHA timed out. Please try again.';
    for (final message in [safe, 'arbitrary provider payload']) {
      await expectLater(resolveAuthCaptchaToken(
        enabled: true, siteKey: 'configured-site-key', action: 'google_sign_in',
        challenge: (_, _) async => throw StateError(message),
      ), throwsA(isA<StateError>().having(
        (error) => error.message, 'message',
        message == safe ? safe : 'CAPTCHA could not be completed. Please try again.',
      )));
    }
  });

  test('Google requires the backend verification response before continuing', () async {
    final endpoint = Uri.parse('https://backend.example/v1/authz/captcha/google');
    final accepted = MockClient((request) async {
      expect(request.url, endpoint);
      expect(jsonDecode(request.body), {'token': 'fresh-token'});
      return http.Response('', 204);
    });
    await verifyGoogleCaptchaToken(client: accepted, endpoint: endpoint, token: 'fresh-token');
    for (final status in [200, 403, 429, 503]) {
      final rejected = MockClient((_) async => http.Response('', status));
      await expectLater(
        verifyGoogleCaptchaToken(client: rejected, endpoint: endpoint, token: 'fresh-token'),
        throwsStateError,
      );
    }
  });
}
