import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../app_colors.dart';
import '../../core/auth/supabase_auth_service.dart';
import 'auth_glass_widgets.dart';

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

  Widget _submitButton({
    required String label,
    required bool busy,
    required VoidCallback onTap,
    required IconData icon,
  }) {
    return GlassButton.custom(
      onTap: busy ? () {} : onTap,
      enabled: !busy,
      width: double.infinity,
      height: 46,
      shape: const LiquidRoundedSuperellipse(borderRadius: 14),
      label: busy ? 'Please wait' : label,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (busy)
            const CupertinoActivityIndicator()
          else
            Icon(icon, size: 17, color: TechColors.borderActive),
          const SizedBox(width: 9),
          Text(
            busy ? 'Please wait…' : label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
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
          style: const TextStyle(color: TechColors.textMuted, fontSize: 16, height: 1.5),
        ),
        TextButton(
          onPressed: _loading || _transitioning
              ? null
              : () => _switchMode(createAccount),
          style: TextButton.styleFrom(
            foregroundColor: TechColors.borderActive,
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
            minimumSize: const Size(0, 32),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          child: Text(
            action,
            style: const TextStyle(
              color: TechColors.borderActive,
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
    required VoidCallback onSubmitted,
  }) {
    return Container(
      height: 80,
      padding: const EdgeInsets.fromLTRB(16, 11, 16, 10),
      decoration: BoxDecoration(
        color: const Color(0xFF151922),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF343B4B)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 1),
          Text(
            label,
            style: const TextStyle(
              color: Color(0xFF8F96A5),
              fontSize: 10,
              height: 1.2,
              fontWeight: FontWeight.w400,
            ),
          ),
          const SizedBox(height: 4),
          Expanded(
            child: TextField(
              controller: controller,
              enabled: !_loading && !_transitioning,
              obscureText: obscureText,
              keyboardType: keyboardType,
              textInputAction: textInputAction,
              cursorColor: const Color(0xFF78DEAF),
              style: const TextStyle(
                color: Color(0xFFF4F5F7),
                fontSize: 12,
                height: 1.35,
                fontWeight: FontWeight.w400,
              ),
              decoration: InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                hintText: hint,
                hintStyle: const TextStyle(
                  color: Color(0xFFF4F5F7),
                  fontSize: 12,
                  height: 1.35,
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
        ? const Color(0xFF78DEAF)
        : const Color(0xFF343B4B);
    return SizedBox(
      height: 48,
      width: double.infinity,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: busy ? null : onTap,
          child: Ink(
            decoration: BoxDecoration(
              color: background,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: border),
            ),
            child: Center(
              child: busy
                  ? CupertinoActivityIndicator(
                      color: primary
                          ? const Color(0xFF0B0D12)
                          : const Color(0xFFF7F8FA),
                    )
                  : Text(
                      label,
                      style: TextStyle(
                        color: primary
                            ? const Color(0xFFFFFFFF)
                            : const Color(0xFFF7F8FA),
                        fontSize: 12,
                        height: 1.2,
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
    return Row(
      children: [
        Semantics(
          label: 'Keep me signed in',
          checked: _rememberDevice,
          child: GestureDetector(
            onTap: _loading || _transitioning
                ? null
                : () => setState(() => _rememberDevice = !_rememberDevice),
            child: Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                color: _rememberDevice
                    ? const Color(0xFFE9ECF1)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(2),
                border: Border.all(
                  color: _rememberDevice
                      ? const Color(0xFFE9ECF1)
                      : const Color(0xFF737B8B),
                ),
              ),
              child: _rememberDevice
                  ? const Icon(
                      CupertinoIcons.check_mark,
                      size: 8,
                      color: Color(0xFF0B0D12),
                    )
                  : null,
            ),
          ),
        ),
        const SizedBox(width: 5),
        const Text(
          'Keep me signed in',
          style: TextStyle(
            color: Color(0xFF9EA4B0),
            fontSize: 10,
            height: 1.2,
            fontWeight: FontWeight.w400,
          ),
        ),
        const Spacer(),
        TextButton(
          onPressed: _loading || _transitioning ? null : _resetPassword,
          style: TextButton.styleFrom(
            foregroundColor: const Color(0xFFB8A7FF),
            padding: EdgeInsets.zero,
            minimumSize: const Size(0, 20),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          child: const Text(
            'Forgot password?',
            style: TextStyle(
              color: Color(0xFFB8A7FF),
              fontSize: 10,
              height: 1.2,
              fontWeight: FontWeight.w400,
            ),
          ),
        ),
      ],
    );
  }

  Widget _signInForm(GlassQuality quality) {
    return Column(
      key: const ValueKey<String>('sign-in-form'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _figmaActionButton(
          label: 'Continue with Google',
          busy: _loading,
          onTap: _signInWithGoogle,
        ),
        const SizedBox(height: 24),
        Row(
          children: [
            const Expanded(child: Divider(color: Color(0xFF303643), height: 1)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Text(
                'or continue with email',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.58),
                  fontSize: 10,
                  height: 1.2,
                ),
              ),
            ),
            const Expanded(child: Divider(color: Color(0xFF303643), height: 1)),
          ],
        ),
        const SizedBox(height: 24),
        _figmaAuthField(
          controller: _emailController,
          label: 'Work email',
          hint: 'alex@acme.com',
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          onSubmitted: () => FocusScope.of(context).nextFocus(),
        ),
        const SizedBox(height: 24),
        _figmaAuthField(
          controller: _passwordController,
          label: 'Password',
          hint: '••••••••••••',
          obscureText: true,
          textInputAction: TextInputAction.done,
          onSubmitted: _signIn,
        ),
        const SizedBox(height: 24),
        SizedBox(height: 20, child: _figmaRememberControl()),
        if (_error != null) ...[
          const SizedBox(height: 12),
          AuthGlassMessage(text: _error!, error: _messageIsError),
        ],
        if (_emailVerificationRequired) ...[
          const SizedBox(height: 8),
          TextButton(
            onPressed: _loading ? null : _resendVerificationEmail,
            child: const Text('Send verification email again'),
          ),
        ],
        const SizedBox(height: 28),
        _figmaActionButton(
          label: 'Sign in  →',
          busy: _loading,
          onTap: _signIn,
          primary: true,
        ),
        const SizedBox(height: 28),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text(
              'New to InsightFlow? ',
              style: TextStyle(
                color: Color(0xFF9EA4B0),
                fontSize: 10,
                height: 1.2,
              ),
            ),
            TextButton(
              onPressed: _loading || _transitioning
                  ? null
                  : () => _switchMode(true),
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: const Size(0, 20),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text(
                'Create an account',
                style: TextStyle(
                  color: Color(0xFFF2F3F5),
                  fontSize: 10,
                  height: 1.2,
                  fontWeight: FontWeight.w400,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 92),
        Text(
          'By continuing, you agree to our Terms and Privacy Policy.',
          textAlign: TextAlign.left,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.48),
            fontSize: 10,
            height: 1.3,
          ),
        ),
      ],
    );
  }

  Widget _signUpForm(GlassQuality quality) {
    return Column(
      key: const ValueKey<String>('sign-up-form'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const AuthGlassFieldLabel('Full name'),
        GlassTextField(
          controller: _nameController,
          placeholder: 'Full name',
          textInputAction: TextInputAction.next,
          enabled: !_loading && !_transitioning,
          settings: kAuthFieldGlass,
          useOwnLayer: true,
          shape: kAuthFieldShape,
          onSubmitted: (_) => FocusScope.of(context).nextFocus(),
        ),
        const SizedBox(height: 12),
        const AuthGlassFieldLabel('Email'),
        GlassTextField(
          controller: _emailController,
          placeholder: 'Email',
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          enabled: !_loading && !_transitioning,
          settings: kAuthFieldGlass,
          useOwnLayer: true,
          shape: kAuthFieldShape,
          onSubmitted: (_) => FocusScope.of(context).nextFocus(),
        ),
        const SizedBox(height: 12),
        const AuthGlassFieldLabel('Password'),
        GlassPasswordField(
          controller: _passwordController,
          placeholder: 'Password',
          textInputAction: TextInputAction.next,
          enabled: !_loading && !_transitioning,
          quality: quality,
          settings: kAuthFieldGlass,
          useOwnLayer: true,
          shape: kAuthFieldShape,
          onSubmitted: (_) => FocusScope.of(context).nextFocus(),
        ),
        const SizedBox(height: 12),
        const AuthGlassFieldLabel('Confirm password'),
        GlassPasswordField(
          controller: _confirmController,
          placeholder: 'Confirm password',
          textInputAction: TextInputAction.done,
          enabled: !_loading && !_transitioning,
          quality: quality,
          settings: kAuthFieldGlass,
          useOwnLayer: true,
          shape: kAuthFieldShape,
          onSubmitted: (_) => _signUp(),
        ),
        if (_error != null) ...[
          const SizedBox(height: 10),
          AuthGlassMessage(text: _error!, error: _messageIsError),
        ],
        const SizedBox(height: 14),
        _submitButton(
          label: 'Create Account',
          busy: _loading,
          onTap: _signUp,
          icon: CupertinoIcons.person_add,
        ),
        const SizedBox(height: 10),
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
    final quality =
        GlassThemeData.of(context).qualityFor(context) ?? GlassQuality.standard;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    if (!_showCreateAccount) {
      return _FigmaSignInScaffold(
        child: _signInForm(quality),
      );
    }

    return AuthGlassScaffold(
      title: 'Create account',
      subtitle: 'Set up your InsightFlow workspace access.',
      brandedLayout: true,
      animateCardMorph: !reduceMotion,
      cardTransitioning: _transitioning && !reduceMotion,
      children: [
        AnimatedSwitcher(
          duration:
              reduceMotion ? Duration.zero : const Duration(milliseconds: 260),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          child: _signUpForm(quality),
        ),
      ],
    );
  }
}


class _FigmaSignInScaffold extends StatelessWidget {
  const _FigmaSignInScaffold({required this.child});

  static const double referenceWidth = 1440;
  static const double referenceHeight = 1040;
  static const double leftPanelWidth = 720;
  static const double rightPanelWidth = 720;
  static const double desktopBreakpoint = 1100;
  static const double formWidth = 440;
  static const double rightFormLeftInset = 144;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0B0D12),
      body: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < desktopBreakpoint) {
            return _buildCompact(context);
          }

          final minHeight = constraints.maxHeight < referenceHeight
              ? referenceHeight
              : constraints.maxHeight;
          return SingleChildScrollView(
            physics: const ClampingScrollPhysics(),
            child: SizedBox(
              width: constraints.maxWidth,
              height: minHeight,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: _buildLeftPanel()),
                  Container(width: 1, color: const Color(0xFF1D222D)),
                  Expanded(child: _buildRightPanel()),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildLeftPanel() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final panelWidth = constraints.maxWidth;
        final horizontalScale = panelWidth / leftPanelWidth;
        final x = horizontalScale.clamp(0.82, 1.28);
        return Stack(
          fit: StackFit.expand,
          children: [
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color(0xFF22173A),
                    Color(0xFF121728),
                    Color(0xFF091318),
                  ],
                  stops: [0.0, 0.52, 1.0],
                ),
              ),
            ),
            Positioned(
              left: 64 * x,
              top: 64,
              child: const _FigmaBrandMark(),
            ),
            Positioned(
              left: 64 * x,
              top: 220,
              child: const Text(
                'LESS GUESSWORK. MORE MOMENTUM.',
                style: TextStyle(
                  color: Color(0xFF63D7F2),
                  fontSize: 10,
                  height: 1.2,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.15,
                ),
              ),
            ),
            Positioned(
              left: 64 * x,
              top: 268,
              child: const Text(
                'Find the signal.\nMove forward.',
                style: TextStyle(
                  color: Color(0xFFF7F7FA),
                  fontSize: 42,
                  height: 1.19,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.9,
                ),
              ),
            ),
            Positioned(
              left: 64 * x,
              top: 452,
              child: const SizedBox(
                width: 548,
                child: Text(
                  'Your AI-powered workspace for turning complex data into\nclear, confident decisions.',
                  style: TextStyle(
                    color: Color(0xFFB0B4C1),
                    fontSize: 16,
                    height: 1.5,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ),
            ),
            Positioned(
              left: 64 * x,
              top: 592,
              child: SizedBox(
                width: 592 * x,
                height: 256,
                child: const _FigmaInsightCard(),
              ),
            ),
            Positioned(
              left: 64 * x,
              top: 960,
              child: const Text(
                'Built for curious minds. Designed for real decisions.',
                style: TextStyle(
                  color: Color(0xFF838997),
                  fontSize: 10,
                  height: 1.2,
                  fontWeight: FontWeight.w400,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildRightPanel() {
    return Container(
      color: const Color(0xFF0B0D12),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final available = constraints.maxWidth;
          final left = available >= rightPanelWidth
              ? rightFormLeftInset
              : ((available - formWidth) / 2).clamp(32.0, rightFormLeftInset);
          return Stack(
            children: [
              Positioned(
                left: left,
                top: 188,
                width: formWidth,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'WELCOME BACK',
                      style: TextStyle(
                        color: Color(0xFFB8A7FF),
                        fontSize: 10,
                        height: 1.2,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.2,
                      ),
                    ),
                    const SizedBox(height: 28),
                    const Text(
                      'Your next insight starts here.',
                      style: TextStyle(
                        color: Color(0xFFF7F8FA),
                        fontSize: 24,
                        height: 1.2,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.25,
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Sign in to your InsightFlow workspace.',
                      style: TextStyle(
                        color: Color(0xFFA3A8B4),
                        fontSize: 13,
                        height: 1.45,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                    const SizedBox(height: 36),
                    child,
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildCompact(BuildContext context) {
    return Container(
      color: const Color(0xFF0B0D12),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 40),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: formWidth),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const _FigmaBrandMark(),
                  const SizedBox(height: 64),
                  const Text(
                    'WELCOME BACK',
                    style: TextStyle(
                      color: Color(0xFFB8A7FF),
                      fontSize: 10,
                      height: 1.2,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 28),
                  const Text(
                    'Your next insight starts here.',
                    style: TextStyle(
                      color: Color(0xFFF7F8FA),
                      fontSize: 24,
                      height: 1.2,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Sign in to your InsightFlow workspace.',
                    style: TextStyle(
                      color: Color(0xFFA3A8B4),
                      fontSize: 13,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 36),
                  child,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FigmaBrandMark extends StatelessWidget {
  const _FigmaBrandMark();

  @override
  Widget build(BuildContext context) {
    return const Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '◇',
          style: TextStyle(
            color: Color(0xFFF4F5F8),
            fontSize: 24,
            height: 1.0,
            fontWeight: FontWeight.w400,
          ),
        ),
        SizedBox(width: 8),
        Text(
          'InsightFlow',
          style: TextStyle(
            color: Color(0xFFF7F8FA),
            fontSize: 20,
            height: 1.0,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.2,
          ),
        ),
      ],
    );
  }
}

class _FigmaInsightCard extends StatelessWidget {
  const _FigmaInsightCard();

  @override
  Widget build(BuildContext context) {
    const heights = <double>[20, 24, 22, 30, 40, 36, 44, 52, 48, 56];
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 22, 24, 24),
      decoration: BoxDecoration(
        color: const Color(0xFF151922),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF354252)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '✦ YOUR NEXT INSIGHT',
            style: TextStyle(
              color: Color(0xFFB8A7FF),
              fontSize: 9,
              height: 1.2,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 26),
          const Text(
            'Revenue is up 12.8%. Here’s why.',
            style: TextStyle(
              color: Color(0xFFF7F8FA),
              fontSize: 18,
              height: 1.2,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'Enterprise accounts are driving your strongest quarter yet.',
            style: TextStyle(
              color: Color(0xFFA8AEB9),
              fontSize: 12,
              height: 1.35,
              fontWeight: FontWeight.w400,
            ),
          ),
          const Spacer(),
          SizedBox(
            height: 56,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var index = 0; index < heights.length; index++) ...[
                  Container(
                    width: 32,
                    height: heights[index],
                    decoration: BoxDecoration(
                      color: index == heights.length - 1
                          ? const Color(0xFF5DD9EA)
                          : const Color(0xFF78DEAF),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  if (index != heights.length - 1) const SizedBox(width: 22),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
