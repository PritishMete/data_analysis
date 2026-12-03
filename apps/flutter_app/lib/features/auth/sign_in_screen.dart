import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/auth/supabase_auth_service.dart';
import 'figma_auth_widgets.dart';

class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key});

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();

  bool _loading = false;
  bool _rememberDevice = true;
  bool _emailVerificationRequired = false;
  bool _messageIsError = true;
  bool _showCreateAccount = false;
  bool _showNewPassword = false;
  bool _showConfirmation = false;
  bool _transitioning = false;
  int _transitionSequence = 0;
  String? _error;

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  Future<void> _switchMode(bool createAccount) async {
    if (_loading || _showCreateAccount == createAccount) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final sequence = ++_transitionSequence;
    setState(() {
      _transitioning = true;
      _showCreateAccount = createAccount;
      _showNewPassword = false;
      _showConfirmation = false;
      _emailVerificationRequired = false;
      _error = null;
      _messageIsError = true;
    });

    // Respect the platform's reduced-motion preference while keeping the
    // same single-card state change and form behavior.
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    // Keep the transient blur and translucent wash only for the card morph.
    await Future<void>.delayed(
      reduceMotion ? Duration.zero : const Duration(milliseconds: 480),
    );
    if (!mounted || sequence != _transitionSequence) return;
    setState(() => _transitioning = false);
  }

  Future<void> _signIn() async {
    if (_loading || _showCreateAccount) return;
    final email = _emailController.text.trim();
    final password = _passwordController.text;

    if (email.isEmpty || password.isEmpty) {
      setState(() {
        _error = 'Enter your email and password.';
        _messageIsError = true;
      });
      return;
    }

    setState(() {
      _loading = true;
      _emailVerificationRequired = false;
      _messageIsError = true;
      _error = null;
    });

    try {
      await InsightFlowSupabaseAuthService.signInWithPassword(
        email: email,
        password: password,
      );
      try {
        await InsightFlowSupabaseAuthService.setRememberDevice(
          email,
          _rememberDevice,
        );
      } catch (_) {
        // A local preference failure must not turn a successful login into
        // an authentication failure. Session-only mode is still enforced in
        // memory for this running application instance.
      }
      if (!_rememberDevice) {
        InsightFlowSupabaseAuthService.markSessionOnlyLogin(email);
      }
    } catch (error) {
      if (!mounted) return;
      final unverified =
          InsightFlowSupabaseAuthService.isEmailVerificationError(error);
      setState(() {
        _loading = false;
        _emailVerificationRequired = unverified;
        _messageIsError = !unverified;
        _error = unverified
            ? 'Email not verified. Please verify your email first. Check your inbox and spam/junk folder for the verification email.'
            : InsightFlowSupabaseAuthService.userFacingAuthError(error);
      });
      return;
    }

    if (mounted) setState(() => _loading = false);
  }

  Future<void> _signInWithGoogle() async {
    if (_loading || _showCreateAccount || _transitioning) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _loading = true;
      _emailVerificationRequired = false;
      _messageIsError = true;
      _error = null;
    });

    try {
      final started = await InsightFlowSupabaseAuthService.signInWithGoogle();
      if (!started && mounted) {
        setState(() {
          _loading = false;
          _error = 'Google sign-in could not start. Please try again.';
        });
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = InsightFlowSupabaseAuthService.userFacingAuthError(error);
      });
    }
  }

  Future<void> _signUp() async {
    if (_loading || !_showCreateAccount) return;
    final name = _nameController.text.trim();
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    final confirm = _confirmController.text;

    if (name.isEmpty || email.isEmpty || password.isEmpty || confirm.isEmpty) {
      setState(() {
        _error = 'Complete all fields to create your account.';
        _messageIsError = true;
      });
      return;
    }
    if (password.length < 8) {
      setState(() {
        _error = 'Password must be at least 8 characters.';
        _messageIsError = true;
      });
      return;
    }
    if (password != confirm) {
      setState(() {
        _error = 'Passwords do not match.';
        _messageIsError = true;
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
      _messageIsError = false;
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
        _messageIsError = true;
        _error = InsightFlowSupabaseAuthService.userFacingAuthError(error);
      });
      return;
    }

    if (mounted) {
      setState(() {
        _loading = false;
        _messageIsError = false;
        _error =
            'Account created. Check your email for the Supabase confirmation link, then return to InsightFlow and sign in.';
      });
    }
  }

  Future<void> _resetPassword() async {
    if (_loading || _transitioning) return;
    final email = _emailController.text.trim();

    if (email.isEmpty) {
      setState(() {
        _error = 'Enter your email first to reset your password.';
        _messageIsError = true;
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
      _messageIsError = false;
    });
    try {
      await InsightFlowSupabaseAuthService.resetPassword(email);
      if (!mounted) return;
      setState(() {
        _error = 'Password reset email sent. Check your inbox.';
        _messageIsError = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = InsightFlowSupabaseAuthService.userFacingAuthError(error);
        _messageIsError = true;
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _resendVerificationEmail() async {
    final email = _emailController.text.trim();
    if (email.isEmpty) return;

    setState(() => _loading = true);
    try {
      await InsightFlowSupabaseAuthService.resendSignupVerification(email);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _emailVerificationRequired = true;
        _messageIsError = false;
        _error =
            'Verification email sent again. Check your inbox and spam/junk folder.';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _messageIsError = true;
        _error = InsightFlowSupabaseAuthService.userFacingAuthError(error);
      });
    }
  }

  Widget _modeSwitch({
    required String prompt,
    required String action,
    required bool createAccount,
  }) {
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          prompt,
          style: const TextStyle(color: FigmaAuthColors.muted, fontSize: 16, height: 1.5),
        ),
        TextButton(
          onPressed: _loading || _transitioning
              ? null
              : () => _switchMode(createAccount),
          style: TextButton.styleFrom(
            foregroundColor: FigmaAuthColors.violet,
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
            minimumSize: const Size(0, 32),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          child: Text(
            action,
            style: const TextStyle(
              color: FigmaAuthColors.violet,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }

  Widget _figmaAuthField({
    required TextEditingController controller,
    required String label,
    required String hint,
    required TextInputAction textInputAction,
    TextInputType? keyboardType,
    bool obscureText = false,
    Widget? suffixIcon,
    required VoidCallback onSubmitted,
  }) {
    return Container(
      height: 80,
      decoration: BoxDecoration(
        color: const Color(0xFF151922),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF2B3344)),
      ),
      child: Stack(
        children: [
          Positioned(
            left: 15,
            top: 7,
            child: Text(
              label,
              style: const TextStyle(
                color: Color(0xFFA6B0C3),
                fontSize: 12,
                height: 1.45,
                fontWeight: FontWeight.w400,
              ),
            ),
          ),
          Positioned(
            left: 15,
            top: 34,
            right: 15,
            height: 32,
            child: TextField(
              controller: controller,
              enabled: !_loading && !_transitioning,
              obscureText: obscureText,
              keyboardType: keyboardType,
              textInputAction: textInputAction,
              cursorColor: const Color(0xFFA995FF),
              style: const TextStyle(
                color: Color(0xFFF3F5FA),
                fontSize: 14,
                height: 1.45,
                fontWeight: FontWeight.w400,
              ),
              decoration: InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                suffixIcon: suffixIcon,
                suffixIconConstraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                hintText: hint,
                hintStyle: const TextStyle(
                  color: Color(0xFFF3F5FA),
                  fontSize: 14,
                  height: 1.45,
                  fontWeight: FontWeight.w400,
                ),
              ),
              onSubmitted: (_) => onSubmitted(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _figmaActionButton({
    required String label,
    required bool busy,
    required VoidCallback onTap,
    bool primary = false,
  }) {
    final background = primary
        ? const Color(0xFF78DEAF)
        : const Color(0xFF1C2230);
    final border = primary
        ? const Color(0xFF2B3344)
        : const Color(0xFF2B3344);
    return SizedBox(
      height: 48,
      width: double.infinity,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: busy ? null : onTap,
          child: Ink(
            decoration: BoxDecoration(
              color: background,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: border),
            ),
            child: Center(
              child: busy
                  ? CupertinoActivityIndicator(
                      color: primary
                          ? const Color(0xFF0B0D12)
                          : const Color(0xFFF3F5FA),
                    )
                  : Text(
                      label,
                      style: TextStyle(
                        color: const Color(0xFFF3F5FA),
                        fontSize: 14,
                        height: 1.45,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _figmaRememberControl() {
    return SizedBox(
      width: 440,
      height: 19,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            top: 0,
            child: GestureDetector(
              onTap: _loading || _transitioning
                  ? null
                  : () => setState(() => _rememberDevice = !_rememberDevice),
              child: Text(
                _rememberDevice
                    ? '☑ Keep me signed in'
                    : '☐ Keep me signed in',
                style: const TextStyle(
                  color: Color(0xFFA6B0C3),
                  fontSize: 13,
                  height: 1.45,
                  fontWeight: FontWeight.w400,
                ),
              ),
            ),
          ),
          Positioned(
            left: 312,
            top: 0,
            width: 110,
            child: GestureDetector(
              onTap: _loading || _transitioning ? null : _resetPassword,
              child: const Text(
                'Forgot password?',
                style: TextStyle(
                  color: Color(0xFFA995FF),
                  fontSize: 13,
                  height: 1.45,
                  fontWeight: FontWeight.w400,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _signInForm() {
    return SizedBox(
      key: const ValueKey<String>('sign-in-form'),
      width: 440,
      height: 593,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            top: 0,
            width: 440,
            child: _figmaActionButton(
              label: 'Continue with Google',
              busy: _loading,
              onTap: _signInWithGoogle,
            ),
          ),
          const Positioned(
            left: 136,
            top: 72,
            width: 125,
            child: Text(
              'or continue with email',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Color(0xFFA6B0C3),
                fontSize: 12,
                height: 1.45,
                fontWeight: FontWeight.w400,
              ),
            ),
          ),
          Positioned(
            left: 0,
            top: 120,
            width: 440,
            child: _figmaAuthField(
              controller: _emailController,
              label: 'Work email',
              hint: 'alex@acme.com',
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              onSubmitted: () => FocusScope.of(context).nextFocus(),
            ),
          ),
          Positioned(
            left: 0,
            top: 224,
            width: 440,
            child: _figmaAuthField(
              controller: _passwordController,
              label: 'Password',
              hint: '••••••••••••',
              obscureText: true,
              textInputAction: TextInputAction.done,
              onSubmitted: _signIn,
            ),
          ),
          Positioned(
            left: 0,
            top: 328,
            width: 440,
            height: 19,
            child: _figmaRememberControl(),
          ),
          if (_error != null)
            Positioned(
              left: 0,
              top: 351,
              width: 440,
              child: FigmaAuthMessage(text: _error!, error: _messageIsError),
            ),
          if (_emailVerificationRequired)
            Positioned(
              left: 0,
              top: 351,
              width: 440,
              child: TextButton(
                onPressed: _loading ? null : _resendVerificationEmail,
                child: const Text('Send verification email again'),
              ),
            ),
          Positioned(
            left: 0,
            top: 384,
            width: 440,
            child: _figmaActionButton(
              label: 'Sign in →',
              busy: _loading,
              onTap: _signIn,
              primary: true,
            ),
          ),
          Positioned(
            left: 72,
            top: 464,
            width: 245,
            height: 19,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'New to InsightFlow?  ',
                  style: TextStyle(
                    color: Color(0xFFA6B0C3),
                    fontSize: 13,
                    height: 1.45,
                    fontWeight: FontWeight.w400,
                  ),
                ),
                GestureDetector(
                  onTap: _loading || _transitioning
                      ? null
                      : () => _switchMode(true),
                  child: const Text(
                    'Create an account',
                    style: TextStyle(
                      color: Color(0xFFF3F5FA),
                      fontSize: 13,
                      height: 1.45,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ),
              ],
              ),
            ),
          ),
          const Positioned(
            left: 0,
            top: 576,
            width: 440,
            child: Text(
              'By continuing, you agree to our Terms and Privacy Policy.',
              style: TextStyle(
                color: Color(0xFFA6B0C3),
                fontSize: 12,
                height: 1.45,
                fontWeight: FontWeight.w400,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _passwordVisibility({required bool visible, required VoidCallback toggle}) {
    return IconButton(
      tooltip: visible ? 'Hide password' : 'Show password',
      onPressed: _loading || _transitioning ? null : toggle,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
      icon: Icon(visible ? Icons.visibility_outlined : Icons.visibility_off_outlined,
          size: 18, color: FigmaAuthColors.muted),
    );
  }

  Widget _signUpForm() {
    return Column(
      key: const ValueKey<String>('sign-up-form'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _figmaAuthField(
          controller: _nameController, label: 'Full name', hint: 'Full name',
          textInputAction: TextInputAction.next,
          onSubmitted: () => FocusScope.of(context).nextFocus(),
        ),
        const SizedBox(height: 16),
        _figmaAuthField(
          controller: _emailController, label: 'Work email', hint: 'alex@acme.com',
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          onSubmitted: () => FocusScope.of(context).nextFocus(),
        ),
        const SizedBox(height: 16),
        _figmaAuthField(
          controller: _passwordController, label: 'Password', hint: 'At least 8 characters',
          obscureText: !_showNewPassword, textInputAction: TextInputAction.next,
          suffixIcon: _passwordVisibility(
            visible: _showNewPassword,
            toggle: () => setState(() => _showNewPassword = !_showNewPassword),
          ),
          onSubmitted: () => FocusScope.of(context).nextFocus(),
        ),
        const SizedBox(height: 16),
        _figmaAuthField(
          controller: _confirmController, label: 'Confirm password', hint: 'Confirm password',
          obscureText: !_showConfirmation, textInputAction: TextInputAction.done,
          suffixIcon: _passwordVisibility(
            visible: _showConfirmation,
            toggle: () => setState(() => _showConfirmation = !_showConfirmation),
          ),
          onSubmitted: _signUp,
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          FigmaAuthMessage(text: _error!, error: _messageIsError),
        ],
        const SizedBox(height: 24),
        _figmaActionButton(
          label: 'Create Account', busy: _loading, onTap: _signUp, primary: true,
        ),
        const SizedBox(height: 16),
        _modeSwitch(
          prompt: 'Already have an account? ',
          action: 'Sign in',
          createAccount: false,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_showCreateAccount) {
      return FigmaAuthScaffold(signInLayout: true, child: _signInForm());
    }
    return FigmaAuthFormScaffold(
      title: 'Create account',
      subtitle: 'Set up your InsightFlow workspace access.',
      eyebrow: 'CREATE YOUR ACCOUNT',
      children: [_signUpForm()],
    );
  }
}
