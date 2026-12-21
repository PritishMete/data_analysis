import 'dart:async';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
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

/// A browser login never releases a session without a separate user gesture.
class PowerBiApproval extends StatefulWidget {
  const PowerBiApproval({
    super.key,
    required this.request,
    required this.email,
  });
  final String request;
  final String email;
  @override
  State<PowerBiApproval> createState() => _PowerBiApprovalState();
}

class _PowerBiApprovalState extends State<PowerBiApproval> {
  String? _status;
  bool _canSignInAgain = false;
  static const _restart =
      'This connection is no longer available. Choose Continue with browser again in your report or workbook.';

  void _signInAgain() {
    if (!_canSignInAgain) return;
    setState(() {
      _canSignInAgain = false;
      _status = 'Opening sign-in…';
    });
    if (!retryReportLogin(widget.request) && mounted) {
      setState(() => _status = _restart);
    }
  }

  Future<void> _approve() async {
    if (_status != null) return;
    setState(() => _status = 'Connecting…');
    final client = http.Client();
    try {
      final auth = InsightFlowSupabaseAuthService.client.auth;
      final session = auth.currentSession!;
      if (session.user.emailConfirmedAt == null ||
          session.user.email != widget.email) {
        throw StateError('Account changed');
      }
      auth.stopAutoRefresh();
      await PowerBiPairing(
        client,
        insightFlowBackendBaseUrl,
      ).approve(widget.request, session.accessToken, session.refreshToken!);
      if (mounted)
        setState(
          () =>
              _status = 'Approved. You can close this tab and return to your report or workbook.',
        );
    } on ReportApprovalFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _canSignInAgain = failure == ReportApprovalFailure.sessionRejected &&
            !freshReportLogin;
        _status = switch (failure) {
          ReportApprovalFailure.sessionRejected => _canSignInAgain
              ? 'Your saved session could not be verified. Sign in again in this tab, then confirm the matching reference.'
              : _restart,
          ReportApprovalFailure.expired => _restart,
          ReportApprovalFailure.busy =>
            'Too many attempts. Wait a minute, then start again from your report or workbook.',
          ReportApprovalFailure.unavailable =>
            'The connection service is unavailable. Try again from your report or workbook.',
        };
      });
    } catch (_) {
      if (mounted) {
        setState(() => _status =
            'Connection could not be confirmed. Check your report or workbook before trying again.');
      }
    } finally {
      client.close();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Connect InsightFlow',
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 18),
              Text(widget.email),
              const SizedBox(height: 18),
              if (_status != null) ...[
                Text(_status!),
                if (_canSignInAgain) ...[
                  const SizedBox(height: 18),
                  FilledButton(
                    onPressed: _signInAgain,
                    child: const Text('Sign in again'),
                  ),
                ],
              ] else ...[
                const Text(
                  'Connect this account only if you started sign-in in Power BI or Excel and the reference below matches the one shown there.',
                ),
                const SizedBox(height: 18),
                Text(
                  widget.request.split('.')[1].substring(0, 8),
                  style: const TextStyle(fontSize: 26, letterSpacing: 3),
                ),
                const SizedBox(height: 18),
                FilledButton(onPressed: _approve, child: const Text('Connect')),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}
