import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auth_captcha.dart';
import 'powerbi_mode.dart';
import 'powerbi_pairing.dart';
import 'excel_auth_diagnostics.dart';
import '../config/backend_origin.dart';
import '../interop/excel_auth_bridge.dart';
import '../services/diagnostic_telemetry_service.dart';

/// Persist the task pane's independent session, but keep an Office
/// sign-in dialog session in memory only. Its PKCE verifier is still stored
/// by the auth client so Google OAuth can complete after a redirect.
bool shouldPersistSupabaseSession({required bool isExcelAuthDialog}) =>
    !isExcelAuthDialog;

class InsightFlowSupabaseConfig {
  static const url = String.fromEnvironment('INSIGHTFLOW_SUPABASE_URL');
  static const publishableKey = String.fromEnvironment(
    'INSIGHTFLOW_SUPABASE_PUBLISHABLE_KEY',
  );
  static const _stagingAppOrigin = String.fromEnvironment('INSIGHTFLOW_STAGING_APP_ORIGIN');

  static String stagingRedirect(String approvedOrigin, Uri destination) {
    final approved = normalizeInsightFlowBackendOrigin(approvedOrigin, stagingBuild: true);
    if (destination.scheme != 'https' || destination.host.isEmpty ||
        destination.userInfo.isNotEmpty || destination.origin != Uri.parse(approved).origin) {
      throw StateError('Unexpected staging authentication destination.');
    }
    return destination.toString();
  }

  static const _productionWebAuthRedirectUrl =
      'https://insightflow-3e8.pages.dev/';

  /// Resolves authentication callbacks to the host that served the app.
  ///
  /// Both the public website and the Excel task pane are hosted on Cloudflare
  /// Pages. Returning to the initiating origin keeps the Supabase PKCE
  /// verifier in the same browser storage context. Native clients use the
  /// production Cloudflare origin as the web callback fallback.
  static String resolveAuthRedirectUrl({
    required bool isWeb,
    required Uri currentUri,
  }) {
    if (insightFlowStagingBuild) {
      final origin = normalizeInsightFlowBackendOrigin(_stagingAppOrigin, stagingBuild: true);
      if (isWeb) stagingRedirect(origin, currentUri);
      return '$origin/';
    }
    if (isWeb &&
        (currentUri.scheme == 'https' || currentUri.scheme == 'http') &&
        currentUri.origin.isNotEmpty) {
      return '${currentUri.origin}/';
    }

    return _productionWebAuthRedirectUrl;
  }

  static String get authRedirectUrl => resolveAuthRedirectUrl(
        isWeb: kIsWeb,
        currentUri: Uri.base,
      );

  static bool get isConfigured => url.isNotEmpty && publishableKey.isNotEmpty;
}

class InsightFlowSupabaseAuthService {
  static String? _sessionOnlyEmail;
  InsightFlowSupabaseAuthService._();

  static SupabaseClient get client => Supabase.instance.client;
  static bool get isInitialized {
    // In debug builds the SDK asserts on instance access before initialize().
    try {
      return Supabase.instance.isInitialized;
    } on AssertionError {
      return false;
    }
  }

  /// Persists and refreshes this device's session independently.
  ///
  /// Concurrent logins on other devices are controlled by the Supabase Auth
  /// project setting "Single session per user", which must remain disabled
  /// for multi-device use.
  static FlutterAuthClientOptions get authOptions =>
      FlutterAuthClientOptions(
        authFlowType: AuthFlowType.pkce,
        detectSessionInUri: true,
        // A validated top-level request can restore the website session.
        // PowerBiApproval still requires a separate confirmation to share it.
        persistSession: !powerBiReport &&
            (!powerBiConnect || (powerBiPending != null && !freshReportLogin)) &&
            shouldPersistSupabaseSession(isExcelAuthDialog: ExcelAuthBridge.isAuthDialog),
        autoRefreshToken: !powerBiConnect,
      );

  /// Use local scope so signing out on this installation does not revoke
  /// sessions on the user's other devices.
  static const SignOutScope localSignOutScope = SignOutScope.local;
  static const SignOutScope otherSessionsSignOutScope = SignOutScope.others;
  static const SignOutScope globalSignOutScope = SignOutScope.global;

  static Future<bool> initialize() async {
    if (insightFlowStagingBuild) {
      normalizeInsightFlowBackendOrigin(InsightFlowSupabaseConfig.url, stagingBuild: true);
      if (InsightFlowSupabaseConfig.publishableKey.trim().isEmpty) {
        throw StateError('Staging Supabase publishable key is required.');
      }
      // Validate the initiating task pane or web origin before restoring a session.
      InsightFlowSupabaseConfig.authRedirectUrl;
    }
    if (!InsightFlowSupabaseConfig.isConfigured) return false;
    if (!isInitialized) {
      await Supabase.initialize(
        url: InsightFlowSupabaseConfig.url,
        publishableKey: InsightFlowSupabaseConfig.publishableKey,
        authOptions: authOptions,
        debug: false,
      );
    }
    return true;
  }

  static Session? get currentSession =>
      isInitialized ? client.auth.currentSession : null;

  // Explicitly publish completed local/global logout even when the provider
  // misses an event. This stream contains no tokens or persistent state.
  static final _completedSignOuts = StreamController<AuthState>.broadcast();

  /// A recoverable provider-stream error must not permanently unsubscribe the
  /// root authentication gate from later sign-in/sign-out events.
  static Stream<AuthState> get authStateChanges {
    if (!isInitialized) {
      return Stream.value(AuthState(AuthChangeEvent.initialSession, null));
    }
    return watchInsightFlowAuthStates(
      provider: client.auth.onAuthStateChange,
      localEvents: _completedSignOuts.stream,
      readSession: () => currentSession,
      onProviderEvent: (state) {
        if (state.event == AuthChangeEvent.signedIn) {
          InsightFlowDiagnosticTelemetry.record(
            category: 'authentication',
            status: 'success',
            stage: 'supabase_signed_in',
            component: 'supabase_auth',
            operation: 'auth_state_change',
          );
        }
      },
      onProviderError: (error, stackTrace) {
        InsightFlowDiagnosticTelemetry.record(
          category: 'authentication',
          status: 'failed',
          stage: 'auth_state_stream_error',
          component: 'supabase_auth',
          operation: 'auth_state_change',
          code: 'auth_state_stream_error',
        );
        debugPrint('[supabase-auth] auth-state stream error: ${error.runtimeType}');
        debugPrintStack(stackTrace: stackTrace);
      },
    );
  }

  static String? get accessToken => currentSession?.accessToken;
  static User? get currentSupabaseUser => currentSession?.user;

  static bool get isCurrentUserEmailVerified =>
      currentSupabaseUser?.emailConfirmedAt != null;

  /// Fetch the user from Supabase Auth instead of trusting a possibly stale
  /// locally-restored session object. This is used at the authorization
  /// boundary before organization/workspace access is allowed.
  static Future<User?> refreshAuthenticatedUser({
    Duration timeout = const Duration(seconds: 8),
  }) async {
    if (!isInitialized) return null;
    // Use the shared session coordinator. Calling refreshSession() directly
    // here raced Supabase's automatic refresh and rotated the same refresh
    // token concurrently in the Excel dialog and task pane.
    final session = await ensureSession(timeout: timeout);
    if (session == null || session.accessToken.isEmpty) return null;
    final response = await client.auth
        .getUser(session.accessToken)
        .timeout(timeout);
    return response.user ?? currentSupabaseUser;
  }

  static Future<User?> fetchAuthoritativeUser({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    // This is an authoritative check, but it must never freeze AuthGate when
    // the browser/network is temporarily unavailable.
    // getUser() sends the current access token as-is; it does not refresh an
    // expired session. Restore/refresh first so returning after a long idle
    // period does not turn an otherwise refreshable login into a false logout.
    final session = await ensureSession(timeout: timeout);
    if (session == null || session.accessToken.isEmpty) return null;
    final response =
        await client.auth.getUser(session.accessToken).timeout(timeout);
    return response.user;
  }

  static String userFacingAuthError(Object error) {
    if (error is AuthException) {
      final code = error.code?.toLowerCase().trim() ?? '';
      switch (code) {
        case 'invalid_credentials':
        case 'invalid_grant':
          return 'Email or password is incorrect.';
        case 'email_not_confirmed':
          return 'Please verify your email before signing in.';
        case 'user_already_exists':
          return 'An account already exists for this email.';
        case 'weak_password':
          return 'Choose a stronger password and try again.';
        case 'captcha_failed':
          return 'CAPTCHA verification failed. Please try again.';
        case 'over_request_rate_limit':
        case 'too_many_requests':
          return 'Too many attempts. Please try again later.';
        case 'email_address_invalid':
          return 'Enter a valid email address.';
        case 'access_denied':
        case 'user_cancelled':
        case 'user_canceled':
          return 'Google sign-in was cancelled.';
        case 'provider_disabled':
        case 'provider_not_enabled':
          return 'Google sign-in is not enabled for this InsightFlow project.';
      }
      final message = error.message.toLowerCase();
      if (message.contains('network') || message.contains('failed to fetch')) {
        return 'Network connection failed. Check your connection and try again.';
      }
    }
    if (error is StateError) return error.message.toString();
    return 'Authentication could not be completed. Please try again.';
  }

  static bool isEmailVerificationError(Object error) {
    // Supabase documents email_not_confirmed as the server error returned
    // when Confirm Email is enabled and an unverified user attempts password
    // sign-in. Keep the code check authoritative, while also handling older
    // client/server combinations that expose only a human-readable message.
    if (error is AuthException) {
      final code = error.code?.toLowerCase().trim() ?? '';
      final message = error.message.toLowerCase().trim();
      return code == 'email_not_confirmed' ||
          code == 'email_not_verified' ||
          message.contains('email_not_confirmed') ||
          message.contains('email_not_verified') ||
          message.contains('email not confirmed') ||
          message.contains('email not verified') ||
          message.contains('email confirmation') ||
          (message.contains('confirm') && message.contains('email')) ||
          (message.contains('verif') && message.contains('email'));
    }

    // Do not let an SDK wrapper turn a known verification failure into the
    // generic "Authentication could not be completed" message.
    final text = error.toString().toLowerCase();
    return text.contains('email_not_confirmed') ||
        text.contains('email_not_verified') ||
        text.contains('email not confirmed') ||
        text.contains('email not verified') ||
        text.contains('email confirmation');
  }

  static SupabaseAuthUser? get currentUser {
    final user = currentSupabaseUser;
    return user == null ? null : SupabaseAuthUser(
      user.id,
      user.email,
      emailVerified: user.emailConfirmedAt != null,
    );
  }

  static Future<void> setRememberDevice(String identity, bool remember) async {
    final normalized = identity.trim().toLowerCase();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('insightflow.remember.$normalized', remember);
    if (remember) {
      if (_sessionOnlyEmail == normalized) _sessionOnlyEmail = null;
    } else {
      _sessionOnlyEmail = normalized.isEmpty ? null : normalized;
    }
  }

  static Future<bool> rememberDevice(String identity) async {
    final normalized = identity.trim().toLowerCase();
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool('insightflow.remember.$normalized') ?? true;
  }

  static void markSessionOnlyLogin(String identity) {
    final normalized = identity.trim().toLowerCase();
    _sessionOnlyEmail = normalized.isEmpty ? null : normalized;
  }

  static bool allowsCurrentSession(String identity) =>
      _sessionOnlyEmail == identity.trim().toLowerCase();

  static Future<AuthResponse> signInWithPassword({
    required String email,
    required String password,
  }) async {
    final captchaToken = await InsightFlowAuthCaptcha.requestToken('password_sign_in');
    return client.auth.signInWithPassword(
      email: email, password: password, captchaToken: captchaToken,
    );
  }

  static Future<void> sendMagicLink(String email) async {
    final captchaToken = await InsightFlowAuthCaptcha.requestToken('magic_link');
    try {
      await client.auth.signInWithOtp(
        email: email.trim(),
        shouldCreateUser: false,
        captchaToken: captchaToken,
        emailRedirectTo: excelConnection ? excelBrowserUrl :
            powerBiConnect ? powerBiUrl : InsightFlowSupabaseConfig.authRedirectUrl,
      ).timeout(const Duration(seconds: 30));
    } on AuthException catch (error) {
      // Give unknown addresses the same acknowledgement as registered ones.
      if (error.code == 'otp_disabled' || error.code == 'user_not_found' ||
          error.message.toLowerCase().contains('signups not allowed for otp')) {
        return;
      }
      rethrow;
    }
  }

  static Future<void> setPassword(
    String password, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    await client.auth
        .updateUser(UserAttributes(password: password))
        .timeout(timeout);
  }

  static Future<AuthResponse> signUp({
    required String email,
    required String password,
    String? displayName,
  }) async {
    final captchaToken = await InsightFlowAuthCaptcha.requestToken('sign_up');
    return client.auth.signUp(
      email: email,
      password: password,
      captchaToken: captchaToken,
      emailRedirectTo: InsightFlowSupabaseConfig.authRedirectUrl,
      data: displayName == null ? null : {'display_name': displayName},
    );
  }

  static Future<void> resendSignupVerification(String email) async {
    final captchaToken = await InsightFlowAuthCaptcha.requestToken('resend_signup');
    await client.auth.resend(
      type: OtpType.signup,
      email: email.trim(),
      captchaToken: captchaToken,
      emailRedirectTo: InsightFlowSupabaseConfig.authRedirectUrl,
    );
  }

  static Future<void> resetPassword(String email, {String? redirectTo}) async {
    if (insightFlowStagingBuild && redirectTo != null) {
      InsightFlowSupabaseConfig.stagingRedirect(InsightFlowSupabaseConfig.authRedirectUrl, Uri.parse(redirectTo));
    }
    final captchaToken = await InsightFlowAuthCaptcha.requestToken('password_reset');
    await client.auth.resetPasswordForEmail(
      email,
      redirectTo: redirectTo ?? InsightFlowSupabaseConfig.authRedirectUrl,
      captchaToken: captchaToken,
    );
  }

  static Future<bool> signInWithOAuth(
    OAuthProvider provider, {
    String? redirectTo,
    Map<String, String>? queryParams,
  }) async {
    if (insightFlowStagingBuild) {
      redirectTo ??= InsightFlowSupabaseConfig.authRedirectUrl;
      InsightFlowSupabaseConfig.stagingRedirect(InsightFlowSupabaseConfig.authRedirectUrl, Uri.parse(redirectTo));
    }
    if (provider == OAuthProvider.google) {
      await InsightFlowAuthCaptcha.verifyGoogle();
    }
    return client.auth.signInWithOAuth(
      provider,
      redirectTo: redirectTo,
      queryParams: queryParams,
    );
  }

  /// Starts the Supabase-managed Google OAuth flow. The browser callback is
  /// consumed by supabase_flutter using the PKCE options configured above.
  static Future<bool> signInWithGoogle({String? redirectTo}) async {
    ExcelAuthDiagnostics.record('google_oauth_initiated', operation: 'supabase_oauth');
    InsightFlowDiagnosticTelemetry.record(
      category: 'google_oauth',
      status: 'started',
      stage: 'oauth_start_requested',
      component: 'supabase_auth',
      operation: 'google_sign_in',
    );
    try {
      final started = await signInWithOAuth(
        OAuthProvider.google,
        redirectTo: redirectTo ?? InsightFlowSupabaseConfig.authRedirectUrl,
        queryParams: const {'prompt': 'select_account'},
      );
      if (!started) {
        InsightFlowDiagnosticTelemetry.record(
          category: 'google_oauth',
          status: 'failed',
          stage: 'oauth_start_rejected',
          component: 'supabase_auth',
          operation: 'google_sign_in',
          code: 'oauth_start_rejected',
        );
      }
      return started;
    } catch (_) {
      InsightFlowDiagnosticTelemetry.record(
        category: 'google_oauth',
        status: 'failed',
        stage: 'oauth_start_exception',
        component: 'supabase_auth',
        operation: 'google_sign_in',
        code: 'oauth_start_failed',
      );
      rethrow;
    }
  }

  static Future<void> beginPhoneVerification(String phone) async {
    await client.auth.updateUser(
      UserAttributes(phone: phone.trim()),
    );
  }

  static Future<AuthResponse> verifyPhoneChangeOtp({
    required String phone,
    required String token,
  }) async {
    final captchaToken = await InsightFlowAuthCaptcha.requestToken('phone_verify');
    return client.auth.verifyOTP(
      type: OtpType.phoneChange,
      phone: phone.trim(),
      token: token.trim(),
      captchaToken: captchaToken,
    );
  }

  static Future<void> resendPhoneChangeOtp(String phone) async {
    final captchaToken = await InsightFlowAuthCaptcha.requestToken('phone_resend');
    await client.auth.resend(
      type: OtpType.phoneChange,
      phone: phone.trim(),
      captchaToken: captchaToken,
    );
  }

  /// Ends only this installation's Supabase session.
  static Future<void> signOut() => signOutCurrentDevice();

  static Future<void> signOutCurrentDevice() async {
    await client.auth.signOut(scope: localSignOutScope);
    _notifyCompletedSignOut();
  }

  static void _notifyCompletedSignOut() {
    // Never report a successful logout while a Supabase session still exists.
    if (currentSession != null) {
      throw StateError('Sign out could not be completed. Please try again.');
    }
    _sessionOnlyEmail = null;
    _completedSignOuts.add(AuthState(AuthChangeEvent.signedOut, null));
  }

  /// Ends every other Supabase Auth session while keeping this one active.
  ///
  /// Supabase does not emit a signed-out event for the current session when
  /// the `others` scope is used.
  static Future<void> signOutOtherSessions() =>
      client.auth.signOut(scope: otherSessionsSignOutScope);

  /// Revokes all Supabase Auth sessions for the current account.
  static Future<void> signOutEverywhere() async {
    await client.auth.signOut(scope: globalSignOutScope);
    _notifyCompletedSignOut();
  }

  static Future<Session?>? _ensureSessionFuture;

  static Future<Session?> ensureSession({
    Duration timeout = const Duration(seconds: 3),
  }) {
    final active = _ensureSessionFuture;
    if (active != null) {
      return active;
    }

    final future = _ensureSession(timeout);
    _ensureSessionFuture = future;
    return future.whenComplete(() {
      if (identical(_ensureSessionFuture, future)) {
        _ensureSessionFuture = null;
      }
    });
  }

  static Future<Session?> _ensureSession(Duration timeout) async {
    var session = currentSession;
    if (session == null) {
      try {
        await client.auth.onAuthStateChange
            .firstWhere((state) => state.session != null)
            .timeout(timeout);
      } on TimeoutException {
        return null;
      } catch (error, stackTrace) {
        if (_isInvalidSessionError(error)) {
          await _clearInvalidLocalSession();
        }
        debugPrint('[supabase-auth] session restoration error: ${error.runtimeType}');
        debugPrintStack(stackTrace: stackTrace);
        return null;
      }
      session = currentSession;
    }
    if (session == null) return null;

    final expiresAt = session.expiresAt;
    final needsRefresh = expiresAt != null &&
        expiresAt <= DateTime.now().millisecondsSinceEpoch ~/ 1000 + 30;
    if (needsRefresh) {
      try {
        final refreshed = await client.auth
            .refreshSession()
            .timeout(timeout);
        session = refreshed.session ?? currentSession;
      } on TimeoutException {
        debugPrint('[supabase-auth] session refresh timed out');
        return null;
      } catch (error, stackTrace) {
        if (_isInvalidSessionError(error)) {
          await _clearInvalidLocalSession();
        }
        debugPrint('[supabase-auth] session refresh failed: ${error.runtimeType}');
        debugPrintStack(stackTrace: stackTrace);
        return null;
      }
    }
    if (session?.accessToken.isEmpty ?? true) return null;
    return session;
  }

  static bool _isInvalidSessionError(Object error) {
    final text = error is AuthException
        ? '${error.code ?? ''} ${error.message}'
        : error.toString();
    final normalized = text.toLowerCase();
    return normalized.contains('invalid refresh token') ||
        normalized.contains('refresh_token_not_found') ||
        normalized.contains('session not found') ||
        normalized.contains('invalid jwt');
  }

  static Future<void> _clearInvalidLocalSession() async {
    try {
      await client.auth.signOut(scope: localSignOutScope);
    } catch (error) {
      debugPrint('[supabase-auth] invalid local session cleanup failed: ${error.runtimeType}');
    }
  }

  static void logSafeStatus() {
    debugPrint(
      '[supabase-auth] configured: ${InsightFlowSupabaseConfig.isConfigured}',
    );
  }
}

/// Merge provider events with verified local sign-out notifications. Listen
/// before publishing the initial snapshot so changes during subscription are
/// not missed. Provider errors are handled without canceling the subscription.
@visibleForTesting
Stream<AuthState> watchInsightFlowAuthStates({
  required Stream<AuthState> provider,
  required Stream<AuthState> localEvents,
  required Session? Function() readSession,
  void Function(AuthState)? onProviderEvent,
  void Function(Object, StackTrace)? onProviderError,
}) {
  return Stream<AuthState>.multi((controller) {
    final providerSubscription = provider.listen(
      (state) {
        onProviderEvent?.call(state);
        controller.add(state);
      },
      onError: (Object error, StackTrace stackTrace) {
        onProviderError?.call(error, stackTrace);
        final session = readSession();
        controller.add(AuthState(
          session == null ? AuthChangeEvent.signedOut : AuthChangeEvent.initialSession,
          session,
        ));
      },
      cancelOnError: false,
    );
    final localSubscription = localEvents.listen(controller.add);
    controller.onCancel = () async {
      await providerSubscription.cancel();
      await localSubscription.cancel();
    };
    controller.add(AuthState(AuthChangeEvent.initialSession, readSession()));
  });
}

class SupabaseAuthUser {
  const SupabaseAuthUser(
    this.uid,
    this.email, {
    required this.emailVerified,
  });
  final String uid;
  final String? email;
  final bool emailVerified;
}
