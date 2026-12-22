import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/auth/authenticated_http.dart';
import '../../core/auth/supabase_auth_service.dart';
import '../../core/auth/oauth_callback_cleanup.dart';
import '../../core/auth/oauth_callback_cleanup_logic.dart' show insightFlowRedirectError;
import '../../core/interop/office_host.dart';
import '../expenses/personal_expenses.dart';
import '../expenses/expense_link_stub.dart'
    if (dart.library.js_interop) '../expenses/expense_link_web.dart';
import '../../core/navigation/refresh_navigation.dart';
import '../../core/interop/excel_auth_bridge.dart';
import 'management_shell.dart';
import 'managed_dataset_access_workspace.dart';
import '../dashboard/data_screen.dart';
import 'figma_auth_widgets.dart';
import 'company_registration_screen.dart';
import 'organization_onboarding_screen.dart';
import 'employee_profile_onboarding_screen.dart';
import 'sign_in_screen.dart';
import 'excel_auth_gate.dart';
import '../../core/auth/powerbi_mode.dart';
import 'powerbi_gate.dart';

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  late Stream<AuthState> _authStates =
      InsightFlowSupabaseAuthService.authStateChanges;

  void _onOnboardingCancelled() {
    if (!mounted || InsightFlowSupabaseAuthService.currentSession != null) return;
    cleanOAuthCallbackUrl();
    Navigator.of(context, rootNavigator: true).popUntil((route) => route.isFirst);
    // A fresh subscription re-reads the cleared session even if the previous
    // provider stream had ended after an OAuth callback error.
    setState(() {
      _authStates = InsightFlowSupabaseAuthService.authStateChanges;
    });
  }

  bool _logoutNavigationScheduled = false;
  final _expenseLink = kIsWeb && !isRunningInsideOffice && expenseLinkPending();
  bool _expensesClosed = false;
  bool _redirectErrorDismissed = false;

  void _returnToLoginAfterSignOut() {
    if (_logoutNavigationScheduled) return;
    _logoutNavigationScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _logoutNavigationScheduled = false;
      if (!mounted || InsightFlowSupabaseAuthService.currentSession != null) return;
      RefreshNavigation.clear();
      cleanOAuthCallbackUrl();
      // Close any pushed analysis, management, account or dialog routes.
      // The root AuthGate remains the only authority for the login screen.
      Navigator.of(context, rootNavigator: true).popUntil((route) => route.isFirst);
    });
  }

  static String? _redirectErrorMessage() => insightFlowRedirectError(Uri.base);

  @override
  Widget build(BuildContext context) {
    if (powerBiConnect && powerBiPending == null) {
      return const MissingBrowserConnection();
    }
    final redirectError = _redirectErrorDismissed ? null : _redirectErrorMessage();
    if (redirectError != null) {
      return _SupabaseRedirectErrorScreen(
        message: redirectError,
        onContinue: () {
          cleanOAuthCallbackUrl();
          setState(() {
            _redirectErrorDismissed = true;
            _authStates = InsightFlowSupabaseAuthService.authStateChanges;
          });
        },
      );
    }
    if (ExcelAuthBridge.isAuthDialog) {
      return const ExcelAuthDialogGate();
    }
    return StreamBuilder<AuthState>(
      stream: _authStates,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const _AuthLoading();
        }
        if (snapshot.hasError) {
          return isRunningInsideOffice
              ? const ExcelAuthGate()
              : const _AuthError();
        }
        if (snapshot.data?.event == AuthChangeEvent.signedOut &&
            InsightFlowSupabaseAuthService.currentSession == null) {
          _returnToLoginAfterSignOut();
        }
        final user = InsightFlowSupabaseAuthService.currentUser;
        if (user == null) {
          RefreshNavigation.unbind();
          return isRunningInsideOffice
              ? const ExcelAuthGate()
              : const SignInScreen();
        }
        if (!user.emailVerified) {
          RefreshNavigation.unbind();
          return const _SupabaseEmailVerificationScreen();
        }
        if (powerBiPending != null) return PowerBiApproval(key: ValueKey(user.uid), request: powerBiPending!, email: InsightFlowSupabaseAuthService.currentSession?.user.email ?? '');
        if (_expenseLink && !_expensesClosed) {
          clearExpenseLink();
          return PersonalExpensesScreen(
            key: ValueKey(user.uid),
            owner: user.uid,
            onExit: () => setState(() => _expensesClosed = true),
          );
        }
        return _AuthenticatedGate(key: ValueKey(user.uid), user: user, onOnboardingCancelled: _onOnboardingCancelled);
      },
    );
  }
}

class _SupabaseRedirectErrorScreen extends StatelessWidget {
  const _SupabaseRedirectErrorScreen({required this.message, required this.onContinue});

  final String message;
  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    return _FigmaAuthStatusScaffold(
      title: 'EMAIL / CONFIRMATION LINK',
      subtitle: 'SUPABASE AUTH',
      message:
          '$message\n\nUse Sign in to return to InsightFlow. Email confirmation is checked again before workspace access.',
      error: true,
      actionLabel: 'CONTINUE TO SIGN IN',
      onAction: onContinue,
    );
  }
}

class _SupabaseEmailVerificationScreen extends StatefulWidget {
  const _SupabaseEmailVerificationScreen();

  @override
  State<_SupabaseEmailVerificationScreen> createState() =>
      _SupabaseEmailVerificationScreenState();
}

class _SupabaseEmailVerificationScreenState
    extends State<_SupabaseEmailVerificationScreen> {
  bool _busy = false;
  String? _message;
  bool _error = false;

  Future<void> _resend() async {
    final email = InsightFlowSupabaseAuthService.currentUser?.email;
    if (email == null || email.isEmpty) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await InsightFlowSupabaseAuthService.resendSignupVerification(email);
      if (!mounted) return;
      setState(() {
        _message = 'Verification email sent. Check your inbox and spam folder.';
        _error = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _message = 'Could not send the verification email. Please try again.';
        _error = true;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _checkVerification() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      // Refresh the persisted Supabase session so the local User and JWT
      // carry the newly confirmed email state. getUser() alone can return an
      // authoritative user without updating the session watched by AuthGate.
      final authoritativeUser =
          await InsightFlowSupabaseAuthService.refreshAuthenticatedUser();
      final verified = authoritativeUser?.emailConfirmedAt != null;
      if (!mounted) return;
      setState(() {
        _message = verified
            ? 'Email verified. Refreshing your InsightFlow session…'
            : 'Your email is still unverified. Open the latest verification email and try again.';
        _error = !verified;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _message = 'Your email is still unverified. Please verify it first.';
        _error = true;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signOut() async {
    await InsightFlowSupabaseAuthService.signOut();
  }

  @override
  Widget build(BuildContext context) {
    final email = InsightFlowSupabaseAuthService.currentUser?.email ?? '';
    return FigmaAuthFormScaffold(
      title: 'EMAIL / VERIFICATION REQUIRED',
      subtitle: email,
      children: [
        FigmaAuthMessage(
          text: _message ?? 'Your account is created, but your email address is not verified yet. Verify your email before continuing.',
          error: _error,
        ),
        const SizedBox(height: 14),
        FigmaAuthButton(
          glass: true,
          onTap: _busy ? () {} : _checkVerification,
          enabled: !_busy,
          width: double.infinity,
          height: 44,
          label: 'Check verification',
          child: const Text(
            'Check verification',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(height: 8),
        FigmaAuthButton(
          glass: true,
          onTap: _busy ? () {} : _resend,
          enabled: !_busy,
          width: double.infinity,
          height: 44,
          label: 'Resend verification email',
          primary: false,
          child: const Text(
            'Resend verification email',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: _busy ? null : _signOut,
          child: const Text('Sign out'),
        ),
      ],
    );
  }
}

class _AuthenticatedGate extends StatefulWidget {
  const _AuthenticatedGate({
    super.key, required this.user, required this.onOnboardingCancelled,
  });

  final SupabaseAuthUser user;
  final VoidCallback onOnboardingCancelled;

  @override
  State<_AuthenticatedGate> createState() => _AuthenticatedGateState();
}

class _AuthenticatedGateState extends State<_AuthenticatedGate> {
  bool _loading = true;
  bool _excelAnalysisAuthorized = false;
  bool _verificationRequired = false;
  bool _workspaceLookupFailed = false;
  String? _workspaceLookupFailureCode;
  InsightFlowOnboardingState _onboardingState =
      InsightFlowOnboardingState.initializing;
  List<Map<String, dynamic>> _pendingInvitations = const [];
  String? _authoritativeWorkspaceId;
  List<String> _authoritativeRoleIds = const [];

  @override
  void initState() {
    super.initState();
    cleanOAuthCallbackUrl();
    _refresh();
  }

  Future<void> _refresh({bool showLoading = true}) async {
    if (!mounted) return;

    if (showLoading) {
      setState(() {
        _loading = true;
        _verificationRequired = false;
        _workspaceLookupFailed = false;
        _workspaceLookupFailureCode = null;
      });
    }

    try {
      SupabaseAuthUser? currentUser =
          InsightFlowSupabaseAuthService.currentUser;
      try {
        final authoritativeUser =
            await InsightFlowSupabaseAuthService.fetchAuthoritativeUser();
        if (authoritativeUser == null) {
          if (mounted) {
            setState(() {
              _loading = false;
              _workspaceLookupFailed = true;
            });
          }
          return;
        }
        currentUser = InsightFlowSupabaseAuthService.currentUser;
        final email = authoritativeUser.email;
        if (email != null &&
            email.isNotEmpty &&
            !await InsightFlowSupabaseAuthService.rememberDevice(email) &&
            !InsightFlowSupabaseAuthService.allowsCurrentSession(email)) {
          await InsightFlowSupabaseAuthService.signOut();
          return;
        }
        if (authoritativeUser.emailConfirmedAt == null) {
          if (mounted) {
            setState(() {
              _verificationRequired = true;
              _loading = false;
            });
          }
          return;
        }
      } on TimeoutException {
        // Continue to the authoritative /v1/authz/me lookup. A temporary
        // profile/identity timeout must never be interpreted as "no company".
      }

      if (currentUser == null ||
          InsightFlowSupabaseAuthService.currentUser == null) {
        return;
      }

      // A cached workspace is intentionally NOT sufficient to render the
      // authenticated application. Browser refresh/session restoration can
      // briefly contain stale continuity data. The backend authorization
      // response is the authoritative source for membership/company state.
      final resolved = await reconcileInsightFlowOnboardingWithRetry(
        resolve: () =>
            resolveInsightFlowOnboardingStateFromBackend(widget.user.uid),
      );

      if (!mounted) return;

      if (InsightFlowSupabaseAuthService.currentUser == null) {
        return;
      }

      if (resolved == null) {
        setState(() {
          _loading = false;
          _workspaceLookupFailed = true;
          _workspaceLookupFailureCode = 'authorization_resolution_unavailable';
        });
        return;
      }

      bool canRunAnalysis = false;
      final role = resolveInsightFlowLandingRole(resolved.roleIds);
      if (isRunningInsideOffice &&
          resolved.state == InsightFlowOnboardingState.activeMember &&
          role != null && role != 'external_viewer') {
        final response = await http.get(
          Uri.parse('$insightFlowBackendBaseUrl/v1/authz/management/overview'),
          headers: await authHeaders(),
        ).timeout(const Duration(seconds: 10));
        if (response.statusCode == 200) {
          final overview = jsonDecode(response.body);
          final policy = overview is Map ? overview['ui_policy'] : null;
          final capabilities = policy is Map ? policy['capabilities'] : null;
          canRunAnalysis = capabilities is List && capabilities.contains('analysis.run');
        } else if (response.statusCode != 403) {
          throw StateError('Workspace capability lookup failed');
        }
        if (!mounted || InsightFlowSupabaseAuthService.currentUser?.uid != widget.user.uid) return;
      }
      if (resolved.failureCode != null) {
        debugPrint(
          '[authz] workspace_lookup_failure code=${resolved.failureCode}',
        );
      }

      setState(() {
        _loading = false;
        _verificationRequired = false;
        _workspaceLookupFailed = false;
        _workspaceLookupFailureCode = resolved.failureCode;
        _excelAnalysisAuthorized = canRunAnalysis;
        _onboardingState = resolved.state;
        _pendingInvitations = resolved.pendingInvitations;
        _authoritativeWorkspaceId = resolved.workspaceId;
        _authoritativeRoleIds = List<String>.unmodifiable(resolved.roleIds);
      });
    } on AuthException catch (error) {
      final message = error.message.toLowerCase();
      final invalidSession =
          message.contains('user not found') ||
          message.contains('user does not exist') ||
          message.contains('does not exist') ||
          message.contains('invalid jwt') ||
          message.contains('session not found') ||
          message.contains('session does not exist');
      if (invalidSession) {
        await InsightFlowSupabaseAuthService.signOut();
        return;
      }
      if (mounted) {
        setState(() {
          _loading = false;
          _workspaceLookupFailed = true;
          _workspaceLookupFailureCode = 'auth_exception';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _workspaceLookupFailed = true;
          _workspaceLookupFailureCode = 'unexpected_auth_gate_failure';
        });
      }
    }
  }

  Widget _memberWorkspace({required Widget child}) => Scaffold(
    backgroundColor: const Color(0xFF0B0D12),
    appBar: AppBar(
      title: const Text('My datasets'),
      actions: [
        const ExpensesButton(),
        IconButton(tooltip: 'Sign out', icon: const Icon(Icons.logout),
          onPressed: InsightFlowSupabaseAuthService.signOut),
      ],
    ),
    body: SafeArea(child: SingleChildScrollView(
      padding: const EdgeInsets.all(16), child: child,
    )),
  );

  @override
  void didUpdateWidget(covariant _AuthenticatedGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.user.uid != widget.user.uid) {
      _refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading ||
        _onboardingState != InsightFlowOnboardingState.activeMember ||
        _workspaceLookupFailed || _verificationRequired) {
      RefreshNavigation.unbind();
    }
    if (_loading) return const _AuthLoading();
    if (_verificationRequired) {
      return const _SupabaseEmailVerificationScreen();
    }
    if (_workspaceLookupFailed) {
      final failureCode = _workspaceLookupFailureCode;
      return _FigmaAuthStatusScaffold(
        title: 'AUTH / WORKSPACE LOOKUP',
        subtitle: 'AUTHENTICATED IDENTITY VERIFIED',
        message: failureCode == null
            ? 'InsightFlow could not confirm your organization membership. Your account was not sent to the data workspace. Retry when the organization service is available.'
            : 'InsightFlow could not confirm your organization membership. Retry when the organization service is available. Diagnostic code: $failureCode',
        error: true,
        actionLabel: 'Retry',
        onAction: _refresh,
            allowSignOut: true,
      );
    }

    final Widget authenticatedChild;
    switch (_onboardingState) {
      case InsightFlowOnboardingState.initializing:
        // Registration is never the default/fallback state. It is reachable
        // only after the authoritative backend lookup explicitly returns
        // noMembership.
        return const _AuthLoading();
      case InsightFlowOnboardingState.profileIncomplete:
        authenticatedChild = EmployeeProfileOnboardingScreen(
          workspaceId: _authoritativeWorkspaceId ?? '',
          onCompleted: () async => _refresh(showLoading: false),
        );
        break;
      case InsightFlowOnboardingState.activeMember:
        // The backend /v1/authz/me response supplies role IDs. Never infer a
        // role from a display name or cached preference.
        final landingRole = resolveInsightFlowLandingRole(
          _authoritativeRoleIds,
        );
        if (landingRole == null) {
          RefreshNavigation.unbind();
          authenticatedChild = _FigmaAuthStatusScaffold(
            title: 'AUTH / ROLE VERIFICATION',
            subtitle: 'NO UNAMBIGUOUS ACTIVE ROLE',
            message:
                'InsightFlow could not verify one authorized role for this active membership. Access is blocked until the organization administrator resolves the assignment.',
            error: true,
            actionLabel: 'RETRY AUTHORIZATION',
            onAction: _refresh,
            allowSignOut: true,
          );
        } else {
          if (kIsWeb && !isRunningInsideOffice) {
            RefreshNavigation.bind(widget.user.uid, _authoritativeWorkspaceId ?? '', landingRole);
          } else {
            RefreshNavigation.unbind();
          }
          switch (landingRole) {
            case 'organization_owner':
            case 'branch_head':
            case 'manager':
            case 'team_lead':
              authenticatedChild = isRunningInsideOffice
                  ? DataScreen(initialView: 'AI_ANALYTICS', analysisAuthorized: _excelAnalysisAuthorized)
                  : const ManagementShell();
              break;
            case 'employee':
              authenticatedChild = isRunningInsideOffice
                  ? DataScreen(initialView: 'AI_ANALYTICS', analysisAuthorized: _excelAnalysisAuthorized)
                  : _memberWorkspace(
                      child: const ManagedDatasetAccessWorkspace(memberView: true),
                    );
              break;
            case 'external_viewer':
              authenticatedChild = _memberWorkspace(
                child: const ManagedDatasetAccessWorkspace(
                  readOnly: true,
                ),
              );
              break;
            default:
              authenticatedChild = const _AuthError();
          }
        }
        break;
      case InsightFlowOnboardingState.pendingInvitation:
        // Keep invitation selection in one place. Users with multiple
        // invitations must explicitly choose the organization before password
        // setup or acceptance can begin.
        authenticatedChild = OrganizationOnboardingScreen(
          state: {'pending_invitations': _pendingInvitations},
          onCompleted: () async {
            await _refresh(showLoading: false);
          },
        );
        break;
      case InsightFlowOnboardingState.noMembership:
        authenticatedChild = CompanyRegistrationScreen(
          onCompleted: () => _refresh(showLoading: false),
          onCancelled: widget.onOnboardingCancelled,
        );
        break;
      case InsightFlowOnboardingState.transientFailure:
        final failureCode = _workspaceLookupFailureCode;
        return _FigmaAuthStatusScaffold(
          title: 'AUTH / WORKSPACE LOOKUP',
          subtitle: 'ORGANIZATION AUTHORIZATION TEMPORARILY UNAVAILABLE',
          message: failureCode == null
              ? 'InsightFlow could not confirm your organization membership. Your account was not sent to company registration. Retry when the organization service is available.'
              : 'InsightFlow could not confirm your organization membership. Your account was not sent to company registration. Retry when the organization service is available. Diagnostic code: $failureCode',
          error: true,
          actionLabel: 'Retry',
          onAction: _refresh,
            allowSignOut: true,
        );
      case InsightFlowOnboardingState.authoritativeDenial:
        return _FigmaAuthStatusScaffold(
          title: 'AUTH / ACCESS DENIED',
          subtitle: 'ORGANIZATION AUTHORIZATION REJECTED',
          message:
              'Your InsightFlow identity is still signed in, but organization access was denied. Cached workspace data cannot restore access. Retry later or contact your organization administrator. You can sign out manually below.',
          error: true,
          actionLabel: 'Sign out',
          onAction: InsightFlowSupabaseAuthService.signOut,
        );
    }
    // ManagementShell provides its own InsightFlow header branding.
    // Onboarding forms now own the same brand panel as sign-in.
    return authenticatedChild;
  }
}

class _FigmaAuthStatusScaffold extends StatelessWidget {
  const _FigmaAuthStatusScaffold({
    required this.title,
    required this.subtitle,
    this.message,
    this.loading = false,
    this.error = false,
    this.actionLabel,
    this.onAction,
    this.allowSignOut = false,
  });

  static const double _desktopBreakpoint = 1280;
  static const double _tabletBreakpoint = 768;
  static const double _panelWidth = 568;

  static const Color _background = Color(0xFF0B0D12);
  static const Color _panel = Color(0xFF151922);
  static const Color _raised = Color(0xFF1C2230);
  static const Color _line = Color(0xFF2B3344);
  static const Color _text = Color(0xFFF3F5FA);
  static const Color _muted = Color(0xFFA6B0C3);
  static const Color _violet = Color(0xFFA995FF);
  static const Color _cyan = Color(0xFF66DFE8);
  static const Color _primary = Color(0xFF78DEAF);
  static const Color _danger = Color(0xFFFF7A90);

  final String title;
  final String subtitle;
  final String? message;
  final bool loading;
  final bool error;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool allowSignOut;

  @override
  Widget build(BuildContext context) {
    final baseTheme = Theme.of(context);
    return Theme(
      data: baseTheme.copyWith(
        textTheme: GoogleFonts.interTextTheme(baseTheme.textTheme),
        primaryTextTheme: GoogleFonts.interTextTheme(
          baseTheme.primaryTextTheme,
        ),
      ),
      child: Scaffold(
        backgroundColor: _background,
        body: LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth >= _desktopBreakpoint) {
              return _buildDesktopViewport();
            }
            return _buildCompact(
              tablet: constraints.maxWidth >= _tabletBreakpoint,
            );
          },
        ),
      ),
    );
  }

  Widget _buildDesktopViewport() {
    return ColoredBox(
      key: const ValueKey('auth-status-desktop-viewport'),
      color: _background,
      child: SafeArea(
        child: Stack(
          fit: StackFit.expand,
          children: [
            const Positioned(left: 48, top: 48, child: _FigmaAuthStatusBrand()),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 96, horizontal: 48),
              child: Center(
                child: SingleChildScrollView(
                  key: const ValueKey('auth-status-desktop-scroll'),
                  child: _buildPanel(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCompact({required bool tablet}) {
    return ColoredBox(
      color: _background,
      child: SafeArea(
        child: Stack(
          children: [
            Positioned(
              left: tablet ? 32 : 20,
              top: tablet ? 28 : 20,
              child: const _FigmaAuthStatusBrand(),
            ),
            Center(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  tablet ? 32 : 16,
                  96,
                  tablet ? 32 : 16,
                  32,
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: _panelWidth),
                  child: _buildPanel(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPanel() {
    return Container(
      width: _panelWidth,
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: _panel,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _line),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: _raised,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: _line),
                ),
                child: Icon(
                  error
                      ? Icons.error_outline_rounded
                      : Icons.lock_outline_rounded,
                  size: 22,
                  color: error ? _danger : _primary,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: _text,
                        fontSize: 22,
                        height: 1.25,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        color: _muted,
                        fontSize: 13,
                        height: 1.45,
                        fontWeight: FontWeight.w400,
                        letterSpacing: 0.1,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          const Divider(height: 1, thickness: 1, color: _line),
          if (loading) ...[
            const SizedBox(height: 28),
            Row(
              children: [
                const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: _violet,
                  ),
                ),
                const SizedBox(width: 14),
                const Expanded(
                  child: Text(
                    'Securing your workspace and permissions…',
                    style: TextStyle(
                      color: _text,
                      fontSize: 14,
                      height: 1.45,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const Padding(
              padding: EdgeInsets.only(left: 36),
              child: Text(
                'Your data workspace opens only after organization access is verified.',
                style: TextStyle(
                  color: _muted,
                  fontSize: 12,
                  height: 1.45,
                  fontWeight: FontWeight.w400,
                ),
              ),
            ),
          ],
          if (message != null) ...[
            const SizedBox(height: 24),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: _raised,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: _line),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    error
                        ? Icons.info_outline_rounded
                        : Icons.check_circle_outline_rounded,
                    size: 18,
                    color: error ? _danger : _cyan,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      message!,
                      style: const TextStyle(
                        color: _text,
                        fontSize: 13,
                        height: 1.55,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (allowSignOut)
            TextButton.icon(
              onPressed: InsightFlowSupabaseAuthService.signOut,
              icon: const Icon(Icons.logout),
              label: const Text('Sign out'),
            ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 20),
            SizedBox(
              height: 48,
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: onAction,
                  borderRadius: BorderRadius.circular(16),
                  child: Ink(
                    decoration: BoxDecoration(
                      color: _primary,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: _line),
                    ),
                    child: Center(
                      child: Text(
                        actionLabel!,
                        style: const TextStyle(
                          color: _text,
                          fontSize: 14,
                          height: 1.45,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _FigmaAuthStatusBrand extends StatelessWidget {
  const _FigmaAuthStatusBrand();

  @override
  Widget build(BuildContext context) {
    return const SizedBox(
      height: 40,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: _FigmaAuthStatusScaffold._raised,
              borderRadius: BorderRadius.all(Radius.circular(12)),
              border: Border.fromBorderSide(
                BorderSide(color: _FigmaAuthStatusScaffold._line),
              ),
            ),
            child: SizedBox(
              width: 40,
              height: 40,
              child: Icon(
                Icons.auto_awesome_rounded,
                size: 18,
                color: _FigmaAuthStatusScaffold._violet,
              ),
            ),
          ),
          SizedBox(width: 12),
          Text(
            'InsightFlow',
            style: TextStyle(
              color: _FigmaAuthStatusScaffold._text,
              fontSize: 18,
              height: 1.2,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.2,
            ),
          ),
        ],
      ),
    );
  }
}

class _AuthLoading extends StatelessWidget {
  const _AuthLoading();

  @override
  Widget build(BuildContext context) {
    return const _FigmaAuthStatusScaffold(
      title: 'AUTH / INITIALIZING',
      subtitle: 'CHECKING IDENTITY AND WORKSPACE AUTHORIZATION',
      loading: true,
    );
  }
}

class _AuthError extends StatelessWidget {
  const _AuthError();

  @override
  Widget build(BuildContext context) {
    return const _FigmaAuthStatusScaffold(
      title: 'AUTH / ERROR',
      subtitle: 'AUTHENTICATION CHANNEL UNAVAILABLE',
      message:
          'Authentication could not be initialized. Please reload the add-in.',
      error: true,
    );
  }
}
