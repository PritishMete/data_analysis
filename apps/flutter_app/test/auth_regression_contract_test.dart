import 'dart:io';

import 'package:test/test.dart';

void main() {
  test(
    'invalid refresh sessions are cleared instead of remaining authenticated',
    () {
      final auth = File(
        'lib/core/auth/supabase_auth_service.dart',
      ).readAsStringSync();
      expect(auth, contains("normalized.contains('invalid refresh token')"));
      expect(auth, contains("normalized.contains('refresh_token_not_found')"));
      expect(auth, contains('await _clearInvalidLocalSession();'));
      expect(auth, contains('signOut(scope: localSignOutScope)'));
    },
  );

  test('logout unwinds pushed management routes after successful sign-out', () {
    final shell = File(
      'lib/features/auth/management_shell.dart',
    ).readAsStringSync();
    final access = File(
      'lib/features/auth/authorization_management_screen.dart',
    ).readAsStringSync();
    expect(
      shell,
      contains('Navigator.of(context).popUntil((route) => route.isFirst)'),
    );
    expect(
      access,
      contains('Navigator.of(context).popUntil((route) => route.isFirst)'),
    );
  });

  test('root AuthGate closes protected routes after verified logout', () {
    final gate = File('lib/features/auth/auth_gate.dart').readAsStringSync();
    final auth = File('lib/core/auth/supabase_auth_service.dart').readAsStringSync();
    expect(gate, contains('snapshot.data?.event == AuthChangeEvent.signedOut'));
    expect(gate, contains('_returnToLoginAfterSignOut();'));
    expect(gate, contains('WidgetsBinding.instance.addPostFrameCallback'));
    expect(gate, contains('Navigator.of(context, rootNavigator: true).popUntil((route) => route.isFirst)'));
    expect(auth, contains('cancelOnError: false'));
    expect(auth, contains('_completedSignOuts.add(AuthState(AuthChangeEvent.signedOut, null))'));
    expect(auth, contains('await client.auth.signOut(scope: localSignOutScope);'));
    expect(auth, contains('await client.auth.signOut(scope: globalSignOutScope);'));
    expect(auth, contains('_notifyCompletedSignOut();'));
  });

  test('Excel clears stale task-pane sessions before opening a new dialog', () {
    final excel = File(
      'lib/features/auth/excel_auth_gate.dart',
    ).readAsStringSync();
    expect(excel, contains('hadPersistedSession'));
    expect(excel, contains('shouldClearPersistedSession = hadPersistedSession'));
    expect(excel, contains('if (shouldClearPersistedSession)'));
    // Stale-session cleanup is awaited with a bounded timeout before opening
    // the Office dialog; do not require the obsolete unbounded call spelling.
    final cleanup = excel.indexOf('if (shouldClearPersistedSession)');
    final signOut = excel.indexOf('await InsightFlowSupabaseAuthService.signOut().timeout(', cleanup);
    expect(cleanup, greaterThanOrEqualTo(0));
    expect(signOut, greaterThan(cleanup));
    expect(excel.substring(signOut, signOut + 120), contains('Duration(seconds: 5)'));
  });

  test('authoritative auth checks use the coordinated session path', () {
    final auth = File(
      'lib/core/auth/supabase_auth_service.dart',
    ).readAsStringSync();
    expect(auth, contains('final session = await ensureSession(timeout: timeout);'));
    expect(auth, contains('.getUser(session.accessToken)'));
  });

  test('access requests recover a missing workspace from authoritative membership', () {
    final access = File(
      'lib/features/auth/managed_dataset_access_workspace.dart',
    ).readAsStringSync();
    expect(access, contains('resolveInsightFlowOnboardingStateFromBackend(session.user.id)'));
    expect(access, contains('Workspace authorization context could not be restored.'));
  });

  test('CAPTCHA uses native recovery without a fallback and preloads only when enabled', () {
    final browser = File('web/auth_captcha.js').readAsStringSync();
    final bridge = File('lib/core/auth/auth_captcha_bridge_web.dart').readAsStringSync();
    final captcha = File('lib/core/auth/auth_captcha.dart').readAsStringSync();
    final signIn = File('lib/features/auth/sign_in_screen.dart').readAsStringSync();
    expect(browser, contains('retry: fallbackEnabled ? "never" : "auto"'));
    expect(browser, contains('"refresh-expired": "auto"'));
    expect(browser, contains('"refresh-timeout": "auto"'));
    expect(browser, isNot(contains('25000')));
    expect(bridge, contains('captcha_provider_event'));
    expect(bridge, contains('captcha_challenge_failed'));
    expect(bridge, contains('_safeCode(code.toDart)'));
    expect(captcha, contains('captcha_server_verification'));
    expect(captcha, contains('if (!enabled || siteKey.trim().isEmpty) return;'));
    expect(signIn, contains('InsightFlowAuthCaptcha.prewarm();'));
  });

  test('signed-out diagnostics start a fresh anonymous session without account mixing', () {
    final telemetry = File('lib/core/services/diagnostic_telemetry_service.dart').readAsStringSync();
    expect(telemetry, contains('if (_claimedSubject != null && currentSubject != _claimedSubject)'));
    expect(telemetry, contains("_pending.removeWhere((event) => event['_recordedSubject'] != currentSubject)"));
    expect(telemetry, contains('_claimedSubject = subject;'));
    expect(telemetry, contains('if (_claimedSubject != null && _currentSubject() != _claimedSubject) return;'));
    final bodyStart = telemetry.indexOf('final body = <String, dynamic>{');
    final bodyEnd = telemetry.indexOf('};', bodyStart);
    expect(bodyStart, greaterThanOrEqualTo(0));
    expect(bodyEnd, greaterThan(bodyStart));
    expect(telemetry.substring(bodyStart, bodyEnd), isNot(contains('_recordedSubject')));
  });

}
