import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/auth/supabase_auth_service.dart';
import 'figma_auth_widgets.dart';

class SignUpScreen extends StatefulWidget {
  const SignUpScreen({super.key});

  @override
  State<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends State<SignUpScreen> {
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();

  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  Future<void> _signUp() async {
    if (_loading) return;
    final name = _nameController.text.trim();
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    final confirm = _confirmController.text;

    if (name.isEmpty || email.isEmpty || password.isEmpty || confirm.isEmpty) {
      setState(() => _error = 'Complete all fields to create your account.');
      return;
    }

    if (password.length < 8) {
      setState(() => _error = 'Password must be at least 8 characters.');
      return;
    }

    if (password != confirm) {
      setState(() => _error = 'Passwords do not match.');
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      await InsightFlowSupabaseAuthService.signUp(
        email: email,
        password: password,
        displayName: name,
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = InsightFlowSupabaseAuthService.userFacingAuthError(error);
      });
      return;
    }

    if (mounted) {
      setState(() {
        _loading = false;
        _error =
            'Account created. Check your email for the Supabase confirmation link, then return to InsightFlow and sign in.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return FigmaAuthFormScaffold(
      title: 'Create account',
      eyebrow: 'CREATE YOUR ACCOUNT',
      subtitle: 'Set up your InsightFlow workspace access.',
      children: [
        const FigmaAuthLabel('Full name'),
        FigmaAuthTextField(
          controller: _nameController,
          placeholder: 'Full name',
          textInputAction: TextInputAction.next,
          enabled: !_loading,
        ),
        const SizedBox(height: 12),
        const FigmaAuthLabel('Email'),
        FigmaAuthTextField(
          controller: _emailController,
          placeholder: 'Email',
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          enabled: !_loading,
        ),
        const SizedBox(height: 12),
        const FigmaAuthLabel('Password'),
        FigmaAuthPasswordField(
          controller: _passwordController,
          placeholder: 'Password',
          textInputAction: TextInputAction.next,
          enabled: !_loading,
        ),
        const SizedBox(height: 12),
        const FigmaAuthLabel('Confirm password'),
        FigmaAuthPasswordField(
          controller: _confirmController,
          placeholder: 'Confirm password',
          textInputAction: TextInputAction.done,
          enabled: !_loading,
          onSubmitted: (_) => _signUp(),
        ),
        if (_error != null) ...[
          const SizedBox(height: 10),
          FigmaAuthMessage(text: _error!),
        ],
        const SizedBox(height: 14),
        FigmaAuthButton(
          onTap: _loading ? () {} : _signUp,
          enabled: !_loading,
          width: double.infinity,
          height: 46,
          label: _loading ? 'Please wait…' : 'Create Account',
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_loading)
                const CupertinoActivityIndicator()
              else
                const Icon(CupertinoIcons.arrow_right, size: 17),
              const SizedBox(width: 8),
              Text(
                _loading ? 'Please wait…' : 'Create Account',
                style: TextStyle(
                  color: FigmaAuthColors.background,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text(
              'Already have an account? ',
              style: TextStyle(color: FigmaAuthColors.muted, fontSize: 10),
            ),
            TextButton(
              onPressed: _loading ? null : () => Navigator.of(context).pop(),
              style: TextButton.styleFrom(
                foregroundColor: FigmaAuthColors.violet,
                padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 3),
                minimumSize: const Size(0, 28),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text(
                'Sign in',
                style: TextStyle(
                  color: FigmaAuthColors.violet,
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
