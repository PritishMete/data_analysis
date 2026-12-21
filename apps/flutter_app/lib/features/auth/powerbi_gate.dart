import 'dart:async';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;
import 'figma_auth_widgets.dart';
import '../../core/auth/authenticated_http.dart' show insightFlowBackendBaseUrl;
import '../../core/auth/powerbi_pairing.dart';
import '../../core/auth/powerbi_mode.dart';
import '../../core/auth/supabase_auth_service.dart';

class PowerBiGate extends StatefulWidget {
  const PowerBiGate({super.key, this.email});
  final String? email;
  @override
  State<PowerBiGate> createState() => _PowerBiGateState();
}

class _PowerBiGateState extends State<PowerBiGate> {
  final _input = TextEditingController();
  final _client = http.Client();
  Timer? _expiry;
  String? _code, _error;
  bool _busy = false;
  bool get _browser => widget.email != null;

  @override
  void dispose() {
    _expiry?.cancel();
    _input.dispose();
    _client.close();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final pairing = PowerBiPairing(_client, insightFlowBackendBaseUrl);
    final auth = InsightFlowSupabaseAuthService.client.auth;
    try {
      if (_browser) {
        final session = auth.currentSession!;
        if (session.user.emailConfirmedAt == null ||
            session.user.email != widget.email) {
          throw StateError('Sign in again');
        }
        auth.stopAutoRefresh();
        final start = Stopwatch()..start();
        final code = await pairing.issue(
          session.accessToken,
          session.refreshToken!,
        );
        if (!mounted) return;
        setState(() => _code = code);
        _expiry = Timer(const Duration(minutes: 3) - start.elapsed, () {
          if (mounted) {
            setState(() {
              _code = null;
              _error = 'Code expired. Reload this page to sign in again.';
            });
          }
        });
      } else {
        final token = await pairing.redeem(_input.text);
        if (!mounted || auth.currentSession != null) return;
        _input.clear();
        await auth.setSession(token);
        // AuthGate observes the session and performs normal workspace authorization.
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = _browser
              ? 'Could not create a code. Reload this page and sign in again.'
              : 'Could not connect. Check your connection and use a fresh code from InsightFlow.';
          if (!_browser) _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xff0d0f14),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(22),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 390),
              child: DefaultTextStyle(
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 15,
                  height: 1.5,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'InsightFlow AI',
                      style: TextStyle(
                        color: Color(0xff78dfb8),
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Connect Power BI',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 18),
                    if (_browser) ...[
                      Text('Signed in as ${widget.email}'),
                      const SizedBox(height: 12),
                      const Text(
                        'Only enter the code in your trusted InsightFlow report. Anyone with the code can sign in as you. Never share it.',
                      ),
                      if (_code != null) ...[
                        const SizedBox(height: 16),
                        SelectableText(
                          _code!,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 19,
                            fontFamily: 'monospace',
                          ),
                        ),
                        const Text(
                          'Use once within 3 minutes. Close this tab after connecting.',
                        ),
                      ],
                    ] else ...[
                      const Text(
                        '1. Open this address in your browser and sign in with your password or magic link.',
                      ),
                      const SizedBox(height: 10),
                      const SelectableText(
                        powerBiUrl,
                        style: TextStyle(color: Color(0xff78dfb8)),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        '2. Generate your own one-time code and enter it here.',
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _input,
                        enabled: !_busy,
                        autocorrect: false,
                        enableSuggestions: false,
                        obscureText: true,
                        style: const TextStyle(color: Colors.white),
                        decoration: const InputDecoration(
                          hintText: 'One-time code',
                          hintStyle: TextStyle(color: Colors.white54),
                          border: OutlineInputBorder(),
                        ),
                        onSubmitted: (_) => _submit(),
                      ),
                    ],
                    const SizedBox(height: 18),
                    if (_error != null)
                      Text(
                        _error!,
                        style: const TextStyle(color: Colors.orangeAccent),
                      ),
                    if (!_busy || (_code == null && _error == null))
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xff78dfb8),
                          foregroundColor: Colors.black,
                        ),
                        onPressed: _busy ? null : _submit,
                        child: Text(
                          _busy
                              ? 'Connecting…'
                              : _browser
                              ? 'Generate one-time code'
                              : 'Connect',
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A saved account label is not evidence that the session is still valid.
/// Verification never submits the handoff. Only Connect can do that.
class BrowserApprovalService {
  const BrowserApprovalService();

  Future<void> verify(String email) async {
    final auth = InsightFlowSupabaseAuthService.client.auth;
    final session = auth.currentSession;
    if (session == null || session.isExpired || session.refreshToken == null) {
      throw ReportApprovalFailure.sessionRejected;
    }
    try {
      final user =
          (await auth
                  .getUser(session.accessToken)
                  .timeout(const Duration(seconds: 8)))
              .user;
      if (user == null ||
          user.id != session.user.id ||
          user.email != email ||
          user.emailConfirmedAt == null) {
        throw ReportApprovalFailure.sessionRejected;
      }
    } on AuthException catch (error) {
      if (error.statusCode == '401' ||
          error.code == 'session_not_found' ||
          error.code == 'bad_jwt' ||
          error.code == 'user_not_found') {
        throw ReportApprovalFailure.sessionRejected;
      }
      if (error.statusCode == '429') throw ReportApprovalFailure.busy;
      throw ReportApprovalFailure.unavailable;
    }
  }

  bool recover(String request) =>
      !freshReportLogin && retryReportLogin(request);

  Future<void> approve(String request, String email) async {
    final auth = InsightFlowSupabaseAuthService.client.auth;
    final session = auth.currentSession;
    if (session == null ||
        session.isExpired ||
        session.user.emailConfirmedAt == null ||
        session.user.email != email ||
        session.refreshToken == null) {
      throw ReportApprovalFailure.sessionRejected;
    }
    final client = http.Client();
    try {
      auth.stopAutoRefresh();
      await PowerBiPairing(
        client,
        insightFlowBackendBaseUrl,
      ).approve(request, session.accessToken, session.refreshToken!);
    } finally {
      client.close();
    }
  }
}

class PowerBiApproval extends StatefulWidget {
  const PowerBiApproval({
    super.key,
    required this.request,
    required this.email,
    this.service = const BrowserApprovalService(),
  });
  final String request;
  final String email;
  final BrowserApprovalService service;
  @override
  State<PowerBiApproval> createState() => _PowerBiApprovalState();
}

class _PowerBiApprovalState extends State<PowerBiApproval> {
  String? _status = 'Checking your browser session…';
  bool _error = false;
  bool _retryCheck = false;
  bool _approved = false;
  static const _restart =
      'Start again from your workbook or report using Continue with browser.';

  @override
  void initState() {
    super.initState();
    _run(approve: false);
  }

  Future<void> _run({required bool approve}) async {
    if (approve && _status != null) return;
    setState(() {
      _status = approve ? 'Connecting…' : 'Checking your browser session…';
      _error = false;
      _retryCheck = false;
    });
    try {
      if (approve) {
        await widget.service.approve(widget.request, widget.email);
      } else {
        await widget.service.verify(widget.email);
      }
      if (!mounted) return;
      setState(() {
        _approved = approve;
        _status = approve
            ? 'Return to Excel or Power BI. It will connect automatically.'
            : null;
      });
    } catch (error) {
      if (!mounted) return;
      if (error == ReportApprovalFailure.sessionRejected &&
          widget.service.recover(widget.request)) {
        setState(() => _status = 'Sign in again in this tab to continue.');
        return;
      }
      setState(() {
        _error = true;
        _status = switch (error) {
          ReportApprovalFailure.sessionRejected =>
            'Your session could not be verified. $_restart',
          ReportApprovalFailure.expired => 'This connection expired. $_restart',
          ReportApprovalFailure.busy =>
            'Too many attempts. Wait a minute. $_restart',
          _ when !approve =>
            'Could not check your account. Check your connection and try again.',
          _ =>
            'Connection could not be confirmed. Check Excel or Power BI before trying again.',
        };
        _retryCheck =
            !approve &&
            (error == ReportApprovalFailure.unavailable ||
                error is! ReportApprovalFailure);
      });
    }
  }

  @override
  Widget build(BuildContext context) => FigmaAuthFormScaffold(
    eyebrow: 'BROWSER SIGN-IN',
    title: _approved ? 'Connection approved' : 'Connect InsightFlow',
    subtitle:
        _status ??
        'Only connect if you started this request and the reference matches Excel or Power BI.',
    centerContent: true,
    children: [
      if (_status == null) ...[
        Text(
          widget.email,
          style: const TextStyle(color: FigmaAuthColors.text, fontSize: 16),
        ),
        const SizedBox(height: 16),
        ConnectionReference(widget.request.split('.')[1].substring(0, 8)),
        const SizedBox(height: 20),
        FigmaAuthButton(
          label: 'Connect',
          enabled: true,
          onTap: () => _run(approve: true),
          child: const Text('Connect'),
        ),
      ] else if (_retryCheck)
        FigmaAuthButton(
          label: 'Try again',
          enabled: true,
          onTap: () => _run(approve: false),
          child: const Text('Try again'),
        )
      else if (!_error && !_approved)
        const LinearProgressIndicator(
          color: FigmaAuthColors.primary,
          backgroundColor: FigmaAuthColors.raised,
        ),
    ],
  );
}
