import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:http/http.dart' as http;

import '../../core/auth/supabase_auth_service.dart';
import '../../core/auth/authenticated_http.dart' show insightFlowBackendBaseUrl;
import '../../core/auth/powerbi_mode.dart' show openSystemBrowser;
import '../../core/auth/powerbi_pairing.dart';
import '../../core/auth/excel_auth_diagnostics.dart';
import '../../core/interop/excel_auth_bridge.dart';
import 'figma_auth_widgets.dart';
import 'sign_in_screen.dart';

/// Shared decision helper so late dialog failures cannot displace an
/// independently verified task-pane session.
Future<bool> isAuthoritativeExcelSessionAvailable(
  Future<bool> Function() verify,
) async {
  try {
    return await verify();
  } catch (_) {
    return false;
  }
}

/// Task-pane gate. It restores the add-in's own Supabase session first, then
/// offers browser sign-in only when the task pane has no valid one.
class ExcelAuthGate extends StatefulWidget {
  const ExcelAuthGate({super.key});

  @override
  State<ExcelAuthGate> createState() => _ExcelAuthGateState();
}

class _ExcelAuthGateState extends State<ExcelAuthGate> {
  bool _checking = true;
  bool _openingDialog = false;
  String? _error;
  Object? _attempt;
  String? _match;

  @override
  void initState() {
    super.initState();
    ExcelAuthBridge.setDiagnosticsEnabled(ExcelAuthDiagnostics.buildSupported);
    ExcelAuthDiagnostics.activateSession(ExcelAuthBridge.diagnosticsActive);
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkSession());
  }

  Future<void> _checkSession() async {
    final hadPersistedSession =
        InsightFlowSupabaseAuthService.currentSession != null;
    var shouldClearPersistedSession = false;
    try {
      final session = await InsightFlowSupabaseAuthService.ensureSession(
        timeout: const Duration(seconds: 5),
      );
      if (session != null) {
        final user =
            await InsightFlowSupabaseAuthService.fetchAuthoritativeUser(
              timeout: const Duration(seconds: 6),
            );
        if (user != null && user.emailConfirmedAt != null) {
          if (mounted) setState(() => _checking = false);
          return;
        }
      }
      shouldClearPersistedSession = hadPersistedSession;
    } catch (_) {
      // A stale local session must not prevent the user from signing in again.
      shouldClearPersistedSession = hadPersistedSession;
    }

    // Clear a rejected task-pane session before opening the Office dialog so
    // its refresh token cannot race the one-time handoff claim.
    if (shouldClearPersistedSession) {
      try {
        await InsightFlowSupabaseAuthService.signOut().timeout(
          const Duration(seconds: 5),
        );
      } catch (_) {
        // The dialog can still attempt a fresh sign-in.
      }
    }

    if (!mounted) return;
    setState(() => _checking = false);
  }

  Future<bool> _hasVerifiedTaskPaneSession() =>
      isAuthoritativeExcelSessionAvailable(() async {
        final user =
            await InsightFlowSupabaseAuthService.fetchAuthoritativeUser(
          timeout: const Duration(seconds: 6),
        );
        return user != null && user.emailConfirmedAt != null;
      });

  Future<void> _openDialog() async {
    if (_openingDialog || !mounted) return;
    final attempt = _attempt = Object();
    bool active() => mounted && identical(_attempt, attempt);
    setState(() {
      _openingDialog = true;
      _match = null;
      _error = null;
    });

    final handoffClient = http.Client();
    try {
      final correlationId =
          'excel-${DateTime.now().microsecondsSinceEpoch.toRadixString(16)}';
      ExcelAuthDiagnostics.start(correlationId);
      ExcelAuthDiagnostics.record('task_pane_dialog_open_started');
      final refreshToken = await PowerBiPairing(handoffClient, insightFlowBackendBaseUrl)
          .followBrowser(
            google: false,
            launch: (request, match) {
              setState(() => _match = match);
              openSystemBrowser(request);
            },
            active: () => active() &&
                InsightFlowSupabaseAuthService.currentSession == null,
          );
      if (!active()) return;
      setState(() => _match = null);
      ExcelAuthDiagnostics.record(
        'task_pane_dialog_message_received',
        result: 'validated',
      );

      // A different auth callback may already have established this pane's
      // own authoritative session while the Office dialog was open. Never
      // overwrite that valid session with a late handoff.
      if (InsightFlowSupabaseAuthService.currentSession != null &&
          await _hasVerifiedTaskPaneSession()) {
        ExcelAuthDiagnostics.record(
          'task_pane_existing_session_preserved',
          result: 'verified',
          sessionAvailable: true,
        );
        return;
      }

      if (!active()) return;
      ExcelAuthDiagnostics.record('task_pane_set_session', result: 'started');
      await InsightFlowSupabaseAuthService.client.auth
          .setSession(refreshToken)
          .timeout(const Duration(seconds: 10));
      ExcelAuthDiagnostics.record('task_pane_set_session', result: 'succeeded');
      if (!await _hasVerifiedTaskPaneSession()) {
        throw StateError('task_pane_session_not_verified');
      }
      ExcelAuthDiagnostics.record(
        'task_pane_session_verified',
        result: 'succeeded',
        sessionAvailable: true,
      );
    } catch (error) {
      if (!active()) return;
      // Treat a late dialog-close/message failure as harmless when this pane
      // already has a valid session. This is deliberately an authoritative
      // getUser check, not a cached-session or UI-state check.
      if (await _hasVerifiedTaskPaneSession()) {
        ExcelAuthDiagnostics.record(
          'task_pane_late_dialog_failure_ignored',
          result: 'existing_session_verified',
          sessionAvailable: true,
          errorCode: _safeErrorCode(error),
        );
        return;
      }
      ExcelAuthDiagnostics.record(
        'task_pane_authentication',
        result: 'failed',
        errorCode: _safeErrorCode(error),
      );
      if (!active()) return;
      setState(() {
        _error = error is TimeoutException
            ? 'The connection timed out. Start again and confirm the new reference.'
            : 'Excel could not connect. Start again and confirm the new reference.';
      });
    } finally {
      handoffClient.close();
      if (active()) setState(() => _openingDialog = false);
    }
  }

  void _cancel() {
    setState(() {
      _attempt = null;
      _openingDialog = false;
      _match = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_checking || _openingDialog) {
      return ExcelAuthStatus(
        title: _checking || _match == null ? 'Connecting to InsightFlow' : 'Continue in your browser',
        detail: _checking ? 'Checking your Excel session…'
            : _match == null ? 'Preparing your connection…'
            : 'Sign in if asked. Choose Connect only if the reference below matches your browser. No typing needed.',
        reference: _match,
        onCancel: _match == null ? null : _cancel,
        busy: true,
        messageIsError: false,
      );
    }

    return ExcelAuthStatus(
      title: 'Your next insight starts here.',
      detail: _error ??
          'Sign in with Google or email in your browser. Excel connects automatically after you confirm.',
      messageIsError: _error != null,
      actionLabel: 'Continue with browser',
      onAction: _openDialog,
    );
  }
}

/// Sign-in page hosted inside Office's separate authentication dialog.
class ExcelAuthDialogGate extends StatefulWidget {
  const ExcelAuthDialogGate({super.key});

  @override
  State<ExcelAuthDialogGate> createState() => _ExcelAuthDialogGateState();
}

class _ExcelAuthDialogGateState extends State<ExcelAuthDialogGate> {
  StreamSubscription<AuthState>? _subscription;
  Future<void>? _handoffContextFuture;
  bool _handoffStarted = false;
  bool _completed = false;
  bool _needsVerification = false;
  String? _error;
  static int _nextCorrelationId = 0;

  String _correlationId() =>
      'excel-${DateTime.now().microsecondsSinceEpoch.toRadixString(16)}-${++_nextCorrelationId}';

  void _logHandoff(
    String correlationId,
    String operation,
    String result, [
    Object? error,
  ]) {
    final code = error is AuthException ? error.code : null;
    debugPrint(
      '[excel-auth-handoff] correlation=$correlationId operation=$operation '
      'result=$result error_code=${code ?? error?.runtimeType ?? 'none'}',
    );
    ExcelAuthDiagnostics.record(
      'dialog_$operation',
      result: result,
      errorCode: code ?? (error == null ? null : error.runtimeType.toString()),
      sessionAvailable: InsightFlowSupabaseAuthService.currentSession != null,
      completed: _completed,
      handoffStarted: _handoffStarted,
    );
  }

  @override
  void initState() {
    super.initState();
    ExcelAuthBridge.setDiagnosticsEnabled(ExcelAuthDiagnostics.buildSupported);
    ExcelAuthDiagnostics.activateSession(ExcelAuthBridge.diagnosticsActive);
    // The parent sends transaction capabilities over the Office dialog
    // channel, never in the callback URL. A new document requests this again
    // after Google OAuth redirects and reloads the dialog.
    _handoffContextFuture = ExcelAuthBridge.prepareDialogHandoff();
    _handoffContextFuture!.catchError((Object _) {});
    _subscription = InsightFlowSupabaseAuthService.authStateChanges.listen(
      (state) {
        ExcelAuthDiagnostics.record(
          'auth_state_event',
          authEvent: state.event.name,
          sessionAvailable: state.session != null,
        );
        _handoffAuthenticatedSession();
      },
      onError: (error, _) {
        ExcelAuthDiagnostics.record(
          'auth_state_stream_error',
          result: 'received',
          errorCode: _safeErrorCode(error),
          completed: _completed,
          handoffStarted: _handoffStarted,
        );
        if (mounted && !_completed) {
          setState(() => _error = 'Sign-in could not be verified. Try again.');
        }
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _handoffAuthenticatedSession();
    });
  }

  void _retrySignIn() {
    setState(() {
      _needsVerification = false;
      _error = null;
      _handoffStarted = false;
    });
    // Re-register after a transient Office channel/context failure. A valid
    // context is returned immediately; a failed wait gets a fresh listener.
    _handoffContextFuture = ExcelAuthBridge.prepareDialogHandoff();
    _handoffContextFuture!.catchError((Object _) {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _handoffAuthenticatedSession();
    });
  }

  Future<void> _handoffAuthenticatedSession() async {
    if (_handoffStarted || _completed || !mounted) {
      ExcelAuthDiagnostics.record(
        'duplicate_auth_callback',
        result: 'ignored',
        completed: _completed,
        handoffStarted: _handoffStarted,
      );
      return;
    }
    final initialSession = InsightFlowSupabaseAuthService.currentSession;
    if (initialSession == null) return;
    if (initialSession.refreshToken == null ||
        initialSession.refreshToken!.isEmpty) {
      return;
    }

    _handoffStarted = true;
    final correlationId = ExcelAuthBridge.correlationId ?? _correlationId();
    ExcelAuthDiagnostics.start(correlationId);
    ExcelAuthDiagnostics.record(
      'session_available',
      sessionAvailable: true,
      handoffStarted: true,
    );
    final auth = InsightFlowSupabaseAuthService.client.auth;
    var autoRefreshStopped = false;
    var handoffCommitted = false;
    try {
      // Stop the dialog's background refresh before the backend rotates the
      // current token. Manual authoritative verification below remains safe.
      auth.stopAutoRefresh();
      autoRefreshStopped = true;
      await _handoffContextFuture;
      _logHandoff(correlationId, 'verify_session', 'started');
      final user =
          await InsightFlowSupabaseAuthService.refreshAuthenticatedUser(
        timeout: const Duration(seconds: 8),
      );
      _logHandoff(
        correlationId,
        'verify_session',
        user == null ? 'missing' : 'succeeded',
      );
      if (!mounted) return;
      if (user == null || user.emailConfirmedAt == null) {
        auth.startAutoRefresh();
        autoRefreshStopped = false;
        setState(() {
          _needsVerification = true;
          _handoffStarted = false;
        });
        return;
      }

      // Read the current pair only after the authoritative user check. The
      // backend rotates this refresh token once and stores the replacement;
      // the task pane receives only the claimed replacement token.
      final session = InsightFlowSupabaseAuthService.currentSession;
      final accessToken = session?.accessToken;
      final refreshToken = session?.refreshToken;
      if (accessToken == null ||
          accessToken.isEmpty ||
          refreshToken == null ||
          refreshToken.isEmpty) {
        throw StateError('excel_session_unavailable');
      }

      await ExcelAuthBridge.completeDialog(
        accessToken,
        refreshToken,
        insightFlowBackendBaseUrl,
      );
      handoffCommitted = true;
      autoRefreshStopped = false;

      // The backend has consumed and rotated the dialog refresh token.
      // Mark the UI complete before notifying the parent. The dialog's auth
      // client is memory-only and must never refresh/reuse the submitted token.
      if (mounted) {
        setState(() {
          _completed = true;
          _error = null;
        });
      }
      // Wait until the completion state has been rendered before the
      // parent receives a message that may close this Office dialog.
      if (mounted) {
        await WidgetsBinding.instance.endOfFrame;
      }
      ExcelAuthDiagnostics.record(
        'dialog_completed',
        result: 'backend_handoff_committed',
        completed: true,
        handoffStarted: true,
      );
      // The dialog auth client uses persistSession:false, so the rotated
      // token is not in shared browser storage. Do not call signOut(local):
      // Supabase would revoke the session family whose replacement token the
      // task pane is about to claim.
      // UI completion and non-persistence are committed before this
      // non-sensitive Office message can cause the parent to close.
      final notificationSent = ExcelAuthBridge.notifyDialogComplete();
      ExcelAuthDiagnostics.record(
        'completion_notice_sent',
        result: notificationSent ? 'sent' : 'unavailable_parent_can_claim_on_close',
        completed: true,
      );
      _logHandoff(correlationId, 'complete_dialog', 'succeeded');
    } catch (error) {
      if (autoRefreshStopped && !handoffCommitted) {
        auth.startAutoRefresh();
      }
      _logHandoff(correlationId, 'handoff', 'failed', error);
      if (!mounted || _completed) return;
      setState(() {
        _error = 'InsightFlow could not verify this sign-in. Please try again.';
        _handoffStarted = false;
      });
      ExcelAuthDiagnostics.record(
        'dialog_handoff_error',
        result: 'displayed',
        errorCode: _safeErrorCode(error),
        completed: _completed,
        handoffStarted: _handoffStarted,
      );
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_completed) {
      return const ExcelAuthStatus(
        title: 'You’re signed in',
        detail:
            'Return to Excel. Your InsightFlow workspace will open automatically.',
        busy: true,
        messageIsError: false,
      );
    }
    if (_needsVerification || _error != null) {
      return ExcelAuthStatus(
        title: _needsVerification
            ? 'Verify your email first'
            : 'Sign-in could not finish',
        detail:
            _error ??
            'Confirm your InsightFlow email address, then return here and sign in again.',
        messageIsError: _error != null,
        actionLabel: 'Back to sign in',
        onAction: _retrySignIn,
      );
    }
    return const SignInScreen();
  }
}
String _safeErrorCode(Object error) {
  if (error is AuthException) return error.code ?? error.runtimeType.toString();
  if (error is StateError) return 'state_error';
  if (error is TimeoutException) return 'timeout';
  return error.runtimeType.toString();
}

class ExcelAuthStatus extends StatelessWidget {
  const ExcelAuthStatus({
    super.key,
    this.reference,
    this.onCancel,
    required this.title,
    required this.detail,
    this.busy = false,
    this.messageIsError = true,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String? reference;
  final VoidCallback? onCancel;
  final String detail;
  final bool busy;
  final bool messageIsError;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return FigmaAuthFormScaffold(
      eyebrow: 'INSIGHTFLOW FOR EXCEL',
      centerContent: true,
      title: title,
      subtitle: messageIsError ? 'Sign in to your InsightFlow workspace.' : detail,
      children: [
        if (messageIsError) FigmaAuthMessage(text: detail),
        if (reference != null) ConnectionReference(reference!),
        if (busy) ...[
          const SizedBox(height: 16),
          const LinearProgressIndicator(color: FigmaAuthColors.primary, backgroundColor: FigmaAuthColors.raised),
        ],
        if (onCancel != null)
          TextButton(onPressed: onCancel, child: const Text('Cancel', style: TextStyle(color: FigmaAuthColors.muted))),
        if (actionLabel != null && onAction != null) ...[
          if (messageIsError) const SizedBox(height: 20),
          FigmaAuthButton(
            onTap: onAction!, enabled: true, label: actionLabel!,
            child: Text(actionLabel!),
          ),
        ],
        if (ExcelAuthDiagnostics.isEnabled) ...[
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: () => ExcelAuthDiagnostics.copyDiagnosticsToClipboard(),
            child: const Text('Copy diagnostic report'),
          ),
        ],
      ],
    );
  }
}
