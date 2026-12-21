import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;
import 'figma_auth_widgets.dart';
import '../../core/auth/authenticated_http.dart' show insightFlowBackendBaseUrl;
import '../../core/auth/powerbi_pairing.dart';
import '../../core/auth/powerbi_mode.dart';
import '../../core/auth/supabase_auth_service.dart';

class MissingBrowserConnection extends StatelessWidget {
  const MissingBrowserConnection({super.key});

  @override
  Widget build(BuildContext context) => FigmaAuthFormScaffold(
    eyebrow: excelConnection ? 'INSIGHTFLOW FOR EXCEL' : 'BROWSER SIGN-IN',
    title: 'Start a new connection',
    subtitle: excelConnection
        ? 'Return to Excel. Cancel the pending request and choose Continue with browser again.'
        : 'Close this tab and choose Continue with browser again in InsightFlow.',
    centerContent: true,
    children: const [],
  );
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
      finishReportLogin(request);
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
            ? (excelConnection
                  ? 'Return to Excel. It will connect automatically.'
                  : 'Return to your report. It will connect automatically.')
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
            'Connection could not be confirmed. Check your workbook or report before trying again.',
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
    eyebrow: excelConnection ? 'INSIGHTFLOW FOR EXCEL' : 'BROWSER SIGN-IN',
    title: _approved
        ? 'Connection approved'
        : excelConnection
        ? 'Connect Excel'
        : 'Connect InsightFlow',
    subtitle:
        _status ??
        (excelConnection
            ? 'Only connect if you started this request and the reference matches Excel.'
            : 'Only connect if you started this request and the reference matches your report.'),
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
