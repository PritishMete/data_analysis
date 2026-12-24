import 'dart:async';

import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../core/auth/authenticated_http.dart';
import '../../core/auth/supabase_auth_service.dart';
import 'figma_auth_widgets.dart';

class EmployeeInvitationPasswordSetupScreen extends StatefulWidget {
  const EmployeeInvitationPasswordSetupScreen({
    super.key,
    required this.invitation,
    required this.onCompleted,
  });

  final Map<String, dynamic> invitation;
  final Future<void> Function() onCompleted;

  @override
  State<EmployeeInvitationPasswordSetupScreen> createState() =>
      _EmployeeInvitationPasswordSetupScreenState();
}

class _EmployeeInvitationPasswordSetupScreenState
    extends State<EmployeeInvitationPasswordSetupScreen> {
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  bool _obscure = true;
  String? _message;
  bool _error = false;

  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _complete() async {
    if (_busy) return;
    final invitationId =
        widget.invitation['invitation_id']?.toString().trim() ?? '';
    if (invitationId.isEmpty) {
      setState(() {
        _error = true;
        _message = 'This invitation is incomplete. Please request a new invitation.';
      });
      return;
    }
    final password = _password.text;
    final confirm = _confirm.text;
    if (!insightFlowPasswordIsValid(password)) {
      setState(() {
        _error = true;
        _message = 'Use at least 8 characters with uppercase, lowercase, a number and a special character.';
      });
      return;
    }
    if (password != confirm) {
      setState(() {
        _error = true;
        _message = 'The passwords do not match.';
      });
      return;
    }

    setState(() {
      _busy = true;
      _error = false;
      _message = null;
    });

    try {
      debugPrint('invitation_lifecycle password_setup_started');
      await InsightFlowSupabaseAuthService.setPassword(
        password,
        timeout: const Duration(seconds: 10),
      );
      debugPrint('invitation_lifecycle password_setup_response status=success');
      final session = await InsightFlowSupabaseAuthService.ensureSession(
        timeout: const Duration(seconds: 5),
      );
      if (session == null || session.accessToken.isEmpty) {
        debugPrint('invitation_lifecycle session_available=false');
        throw StateError('Your authenticated session could not be restored.');
      }
      final authenticatedEmail = InsightFlowSupabaseAuthService.currentUser?.email;
      debugPrint('invitation_lifecycle session_available=true');
      debugPrint('invitation_lifecycle authenticated_email_available=${authenticatedEmail?.trim().isNotEmpty == true}');

      final response = await http
          .post(
            Uri.parse(
              '$insightFlowBackendBaseUrl/v1/authz/invitations/password-setup-complete',
            ),
        headers: {
          ...await supabaseAuthHeaders(),
          'Content-Type': 'application/json',
        },
            body: jsonEncode({
              'invitation_id': widget.invitation['invitation_id']?.toString() ?? '',
            }),
          )
          .timeout(const Duration(seconds: 10));
      debugPrint('invitation_lifecycle password_setup_response status=${response.statusCode}');
      if (response.statusCode != 200) {
        dynamic decoded;
        try {
          decoded = jsonDecode(response.body);
        } catch (_) {}
        throw StateError(
          decoded is Map && decoded['detail'] != null
              ? decoded['detail'].toString()
              : 'Password setup could not be completed.',
        );
      }
            debugPrint('invitation_lifecycle pending_invitation_loaded=true');
      debugPrint('invitation_lifecycle invitation_acceptance_started');
      final acceptResponse = await http
          .post(
            Uri.parse('$insightFlowBackendBaseUrl/v1/authz/invitations/accept'),
            headers: {
              ...await supabaseAuthHeaders(),
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'invitation_id': invitationId}),
          )
          .timeout(const Duration(seconds: 10));
      debugPrint('invitation_lifecycle invitation_acceptance_response status=${acceptResponse.statusCode}');
      dynamic acceptDecoded;
      try {
        acceptDecoded = acceptResponse.body.trim().isEmpty
            ? <String, dynamic>{}
            : jsonDecode(acceptResponse.body);
      } catch (_) {}
      if (acceptResponse.statusCode != 200) {
        throw StateError(
          acceptDecoded is Map && acceptDecoded['detail'] != null
              ? acceptDecoded['detail'].toString()
              : 'Invitation could not be activated. Please try again.',
        );
      }
      debugPrint('invitation_lifecycle onboarding_navigation_started');
      await widget.onCompleted().timeout(const Duration(seconds: 10));
    } catch (error, stackTrace) {
      debugPrint('invitation_lifecycle failure error_class=${error.runtimeType}');
      debugPrintStack(stackTrace: stackTrace);
      // If acceptance committed but its response was lost, refresh AuthGate
      // before showing an error. The invitation list remains available when
      // activation did not complete.
      try {
        await widget.onCompleted().timeout(const Duration(seconds: 10));
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = true;
        _message = error is StateError
            ? error.message.toString()
            : error is TimeoutException
                ? 'The invitation setup took too long. Please retry.'
                : 'Invitation setup could not be completed. Please retry.';
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final organization = widget.invitation['organization_name']?.toString().trim() ?? '';
    final displayOrganization = organization.isEmpty ? 'your organization' : organization;
    final role = widget.invitation['role_id']?.toString() ?? 'data_analyst';

    return FigmaAuthFormScaffold(
      title: 'INVITATION / SECURE ACCOUNT',
      subtitle: 'Create your password to finish joining InsightFlow.',
      children: [
        FigmaAuthMessage(
          text: "You’re joining $displayOrganization. Your Branch Head assigned the role ${role.replaceAll('_', ' ')}; it cannot be changed on this screen. Your email is verified through Supabase Auth.",
          error: false,
        ),
        const SizedBox(height: 14),
        const FigmaAuthLabel('NEW PASSWORD'),
        const SizedBox(height: 6),
        FigmaAuthTextField(
          controller: _password,
          placeholder: 'Create password',
          enabled: !_busy,
          obscureText: _obscure,
        ),
        const SizedBox(height: 8),
        FigmaAuthPasswordRequirements(controller: _password),
        const SizedBox(height: 10),
        const FigmaAuthLabel('CONFIRM PASSWORD'),
        const SizedBox(height: 6),
        FigmaAuthTextField(
          controller: _confirm,
          placeholder: 'Confirm password',
          enabled: !_busy,
          obscureText: _obscure,
        ),
        const SizedBox(height: 6),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: _busy ? null : () => setState(() => _obscure = !_obscure),
            child: Text(_obscure ? 'Show password' : 'Hide password'),
          ),
        ),
        if (_message != null) ...[
          FigmaAuthMessage(text: _message!, error: _error),
          const SizedBox(height: 10),
        ],
        FigmaAuthButton(
          glass: true,
          onTap: _busy ? () {} : _complete,
          enabled: !_busy,
          width: double.infinity,
          height: 46,
          label: _busy ? 'Setting up…' : 'Set password',
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (_busy) const CupertinoActivityIndicator(),
              if (_busy) const SizedBox(width: 8),
              Text(_busy ? 'Setting up…' : 'Set password'),
            ],
          ),
        ),
        const SizedBox(height: 8),
        if (Navigator.of(context).canPop())
          TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
            child: const Text('Back to invitations'),
          ),
        TextButton(
          onPressed: _busy ? null : InsightFlowSupabaseAuthService.signOut,
          child: const Text('Sign out'),
        ),
      ],
    );
  }
}
