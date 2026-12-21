import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'package:http/http.dart' as http;
import '../../core/auth/authenticated_http.dart' show insightFlowBackendBaseUrl;
import '../../core/auth/powerbi_pairing.dart';
import '../../core/auth/powerbi_mode.dart';
import '../../core/auth/auth_captcha.dart';
import '../../core/auth/captcha_timeout.dart';
import '../../core/auth/supabase_auth_service.dart';
import '../../liquid_glass_widgets.dart' show AdaptiveGlass, LiquidGlassSettings,
    LiquidRoundedRectangle, LiquidRoundedSuperellipse;
import 'figma_auth_widgets.dart';

class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key, this.requestMagicLink});

  final Future<void> Function(String email)? requestMagicLink;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();

  http.Client? _reportAttempt;
  String? _match;
  String? _browserRequest;
  bool _loading = false;
  bool _sendingLink = false;
  DateTime? _lastLinkRequest;
  bool _rememberDevice = true;
  bool _emailVerificationRequired = false;
  bool _messageIsError = true;
  bool _showCreateAccount = false;
  bool _showNewPassword = false;
  bool _showConfirmation = false;
  bool _transitioning = false;
  int _transitionSequence = 0;
  String? _error;
  VoidCallback? _retrySignIn;

  @override
  void initState() {
    super.initState();
    if (powerBiReport) return;
    InsightFlowAuthCaptcha.prewarm();
    if (powerBiStartGoogle) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _signInWithGoogle();
      });
    }
  }

  @override
  void dispose() {
    _reportAttempt?.close();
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
    // same in-place mode change and form behavior.
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    await Future<void>.delayed(
      reduceMotion ? Duration.zero : const Duration(milliseconds: 480),
    );
    if (!mounted || sequence != _transitionSequence) return;
    setState(() => _transitioning = false);
  }

  Future<void> _sendMagicLink() async {
    if (_loading || _transitioning || _showCreateAccount) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final email = _emailController.text.trim();
    final previous = _lastLinkRequest;
    setState(() {
      _retrySignIn = null;
      _emailVerificationRequired = false;
      _messageIsError = true;
      if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
        _error = 'Enter a valid work email to receive a magic link.';
      } else if (previous != null &&
          DateTime.now().difference(previous) < const Duration(minutes: 1)) {
        _error = 'Please wait a minute before requesting another link.';
      } else {
        _error = null;
        _sendingLink = true;
        _loading = true;
      }
    });
    if (!_sendingLink) return;

    try {
      final request = widget.requestMagicLink ??
          InsightFlowSupabaseAuthService.sendMagicLink;
      await request(email);
      if (!mounted) return;
      _lastLinkRequest = DateTime.now();
      _messageIsError = false;
      _error = 'If this email is registered, check your inbox or spam for a '
          'one-time sign-in link. Open it in this browser.';
    } catch (error) {
      if (!mounted) return;
      _error = error is CaptchaTimeout
          ? 'Verification timed out. Please try again.'
          : 'Could not send a magic link. Please try again in a minute.';
      _retrySignIn = _sendMagicLink;
    } finally {
      if (mounted) {
        setState(() {
          _sendingLink = false;
          _loading = false;
        });
      }
    }
  }

  Future<void> _signIn() async {
    _retrySignIn = null;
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
      _retrySignIn = error is CaptchaTimeout ? _signIn : null;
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

  Future<void> _openBrowser() async {
    if (!powerBiReport || _loading) return;
    final client = http.Client();
    _passwordController.clear();
    setState(() {
      _reportAttempt = client;
      _loading = true;
      _error = null;
      _match = null;
    });
    bool active() => mounted && identical(_reportAttempt, client) &&
        InsightFlowSupabaseAuthService.currentSession == null;
    try {
      final refresh = await PowerBiPairing(client, insightFlowBackendBaseUrl)
          .followBrowser(google: false, active: active, launch: (request, match) {
        setState(() {
          _match = match;
          _browserRequest = request;
        });
        // The visual owns Power BI's launchUrl API. Popups are sandboxed.
        openPowerBiBrowser(request);
      });
      if (active()) {
        await InsightFlowSupabaseAuthService.client.auth.setSession(refresh);
      }
    } catch (_) {
      if (active()) {
        setState(() {
          _messageIsError = true;
          _error = 'Sign-in did not finish. Try again and allow Power BI to open your browser.';
        });
      }
    } finally {
      client.close();
      if (mounted && identical(_reportAttempt, client)) _cancelBrowser();
    }
  }

  void _cancelBrowser() {
    _reportAttempt?.close();
    setState(() {
      _reportAttempt = null;
      _browserRequest = null;
      _match = null;
      _loading = false;
    });
  }

  Future<void> _signInWithGoogle() async {
    if (_loading || _showCreateAccount || _transitioning) return;
    FocusManager.instance.primaryFocus?.unfocus();
    _retrySignIn = null;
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
      _retrySignIn = error is CaptchaTimeout ? _signInWithGoogle : null;
      setState(() {
        _loading = false;
        _error = InsightFlowSupabaseAuthService.userFacingAuthError(error);
      });
    }
  }

  Future<void> _signUp() async {
    _retrySignIn = null;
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
    _retrySignIn = null;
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
    _retrySignIn = null;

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
  }) => FigmaAuthModeSwitch(
    prompt: prompt,
    action: action,
    onPressed: _loading || _transitioning ? null : () => _switchMode(createAccount),
  );

  // RTL demo: grouped-section corners for two-line fields and the
  // search bar's half-height radius for single-line actions.
  Widget _authSurface({
    required Widget child,
    bool field = false,
    bool primary = false,
  }) {
    final radius = BorderRadius.circular(field ? 12 : 24);
    const target = LiquidGlassSettings(
      blur: 4,
      thickness: 14.67,
      fresnelStrength: 0.12,
      edgeAbsorption: 0.0,
      glassColor: Color.fromRGBO(255, 255, 255, 0.08),
      lightAngle: 0.75 * math.pi,
      lightIntensity: 0.7,
      saturation: 1.2,
      glowIntensity: 0,
      shadowElevation: 0,
    );
    final start = target.copyWith(thickness: 10, fresnelStrength: 1);
    return TweenAnimationBuilder<double>(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      tween: Tween(begin: 0.0, end: 1.0),
      builder: (context, t, content) => AdaptiveGlass(
        shape: field
            ? const LiquidRoundedSuperellipse(borderRadius: 12)
            : const LiquidRoundedRectangle(borderRadius: 24),
        allowElevation: false,
        settings: t == 1 ? target : LiquidGlassSettings.lerp(start, target, t),
        child: content!,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(color: primary ? const Color(0xAAC2FFE2) : const Color(0x55FFFFFF)),
          gradient: primary
              ? const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xF59AF3CC), Color(0xCC60DCA6)],
                )
              : null,
        ),
        child: child,
      ),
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
    return _authSurface(field: true, child: SizedBox(
      height: 80,
      child: Stack(
        children: [
          Positioned(
            left: 15,
            top: 7,
            child: Text(
              label,
              style: const TextStyle(
                color: FigmaAuthColors.fieldLabel,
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
                  color: Color(0xFFA6B0C3),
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
    ));
  }

  Widget _figmaActionButton({
    required String label,
    required bool busy,
    required VoidCallback onTap,
    bool primary = false,
  }) {
    return _authSurface(primary: primary, child: SizedBox(
      height: 48,
      width: double.infinity,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: busy ? null : onTap,
          child: Center(
            child: busy && !_sendingLink
                ? CupertinoActivityIndicator(
                    color: primary
                        ? const Color(0xFF0B0D12)
                        : const Color(0xFFF3F5FA),
                  )
                : Text(
                    label,
                    style: TextStyle(
                      color: primary ? FigmaAuthColors.background : FigmaAuthColors.text,
                      fontSize: 14,
                      height: 1.45,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
          ),
        ),
      ),
    ));
  }

  Widget _figmaRememberControl() {
    final disabled = _loading || _transitioning;
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 4,
      children: [
        InkWell(
          onTap: disabled
              ? null
              : () => setState(() => _rememberDevice = !_rememberDevice),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Checkbox(
                value: _rememberDevice,
                onChanged: disabled
                    ? null
                    : (value) => setState(() => _rememberDevice = value ?? false),
                activeColor: const Color(0xFF78DEAF),
                checkColor: const Color(0xFF0B0D12),
                side: const BorderSide(color: Color(0xFFA6B0C3), width: 1.5),
              ),
              const Text(
                'Keep me signed in',
                style: TextStyle(
                  color: Color(0xFFA6B0C3),
                  fontSize: 15,
                  height: 1.45,
                ),
              ),
            ],
          ),
        ),
        TextButton(
          onPressed: disabled ? null : _resetPassword,
          style: TextButton.styleFrom(
            foregroundColor: const Color(0xFFA995FF),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            textStyle: const TextStyle(fontSize: 13, height: 1.45),
          ),
          child: const Text('Forgot your password?'),
        ),
      ],
    );
  }

  Widget _signInForm() {
    return SizedBox(
      key: const ValueKey<String>('sign-in-form'),
      width: 440,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _figmaActionButton(
            label: 'Continue with Google',
            busy: _loading,
            onTap: _signInWithGoogle,
          ),
          const SizedBox(height: 24),
          const Text(
            'or continue with email',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: FigmaAuthColors.muted, fontSize: 12,
              height: 1.45, fontWeight: FontWeight.w400,
            ),
          ),
          const SizedBox(height: 30.6),
          _figmaAuthField(
            controller: _emailController,
            label: 'Work email', hint: 'alex@acme.com',
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            onSubmitted: () => FocusScope.of(context).nextFocus(),
          ),
          const SizedBox(height: 24),
          _figmaAuthField(
            controller: _passwordController,
            label: 'Password', hint: '••••••••••••',
            obscureText: true, textInputAction: TextInputAction.done,
            onSubmitted: _signIn,
          ),
          const SizedBox(height: 24),
          _figmaRememberControl(),
          if (_error != null) ...[
            const SizedBox(height: 12),
            FigmaAuthMessage(text: _error!, error: _messageIsError),
          ],
          if (_error != null && _retrySignIn != null)
            TextButton(onPressed: _loading ? null : _retrySignIn, child: const Text('Try again')),
          if (_emailVerificationRequired)
            TextButton(
              onPressed: _loading ? null : _resendVerificationEmail,
              child: const Text('Send verification email again'),
            ),
          const SizedBox(height: 20),
          _figmaActionButton(
            label: 'Sign in →', busy: _loading, onTap: _signIn, primary: true,
          ),
          const SizedBox(height: 12),
          Tooltip(
            message: 'Sign in by email without a password',
            child: _authSurface(child: OutlinedButton.icon(
              onPressed: _loading || _transitioning ? null : _sendMagicLink,
              icon: _sendingLink
                  ? const CupertinoActivityIndicator()
                  : const Icon(Icons.mail_outline_rounded, size: 19),
              label: Text(_sendingLink ? 'Sending…' : 'Send magic link'),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFFE0E6F6),
                disabledForegroundColor: FigmaAuthColors.muted,
                minimumSize: const Size(0, 48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(24),
                ),
                side: BorderSide.none,
              ),
            )),
          ),
          const SizedBox(height: 20),
          _modeSwitch(
            prompt: 'New to InsightFlow? ',
            action: 'Create an account',
            createAccount: true,
          ),
          const SizedBox(height: 33),
          const Text(
            'By continuing, you agree to our Terms and Privacy Policy.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: FigmaAuthColors.muted, fontSize: 12,
              height: 1.45, fontWeight: FontWeight.w400,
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
    if (_reportAttempt != null) {
      return Scaffold(body: Center(child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(_match == null ? 'Preparing sign-in…' : 'Continue in your browser',
              style: const TextStyle(fontSize: 21)),
          const SizedBox(height: 16),
          if (_match != null) ...[
            const Text('Choose Connect in your browser only if the reference matches. You don’t need to type it.'),
            const SizedBox(height: 12),
            Text(_match!, style: const TextStyle(fontSize: 26, letterSpacing: 3)),
            TextButton(
              onPressed: () => openPowerBiBrowser(_browserRequest!),
              child: const Text('Open browser again'),
            ),
          ],
          const SizedBox(height: 16),
          const LinearProgressIndicator(),
          TextButton(onPressed: _cancelBrowser, child: const Text('Cancel')),
        ]),
      )));
    }
    if (powerBiReport) {
      return PowerBiSignIn(onContinue: _openBrowser, error: _error);
    }
    if (!_showCreateAccount) {
      return FigmaAuthScaffold(signInLayout: true, fitAuthHeight: true, child: _signInForm());
    }
    return FigmaAuthFormScaffold(
      title: 'Create account',
      subtitle: 'Set up your InsightFlow workspace access.',
      eyebrow: 'CREATE YOUR ACCOUNT',
      fitAuthHeight: true,
      centerContent: true,
      children: [_signUpForm()],
    );
  }
}

class PowerBiSignIn extends StatelessWidget {
  const PowerBiSignIn({super.key, required this.onContinue, this.error});

  final VoidCallback onContinue;
  final String? error;

  @override
  Widget build(BuildContext context) => FigmaAuthFormScaffold(
    eyebrow: 'POWER BI',
    title: 'Sign in to InsightFlow',
    subtitle: 'Use your browser to sign in with Google or email. This report connects automatically after you confirm.',
    centerContent: true,
    children: [
      if (error != null) ...[
        FigmaAuthMessage(text: error!, error: true),
        const SizedBox(height: 12),
      ],
      FilledButton.icon(
        onPressed: onContinue,
        icon: const Icon(Icons.open_in_new_rounded),
        label: const Text('Continue with browser'),
        style: FilledButton.styleFrom(
          backgroundColor: FigmaAuthColors.primary,
          foregroundColor: FigmaAuthColors.background,
          minimumSize: const Size(0, 48),
        ),
      ),
    ],
  );
}
