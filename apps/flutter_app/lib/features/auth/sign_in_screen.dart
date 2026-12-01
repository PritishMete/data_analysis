import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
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
      padding: const EdgeInsets.fromLTRB(15, 7, 15, 8),
      decoration: BoxDecoration(
        color: const Color(0xFF151922),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF2B3344)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: Color(0xFFA6B0C3),
              fontSize: 12,
              height: 1.45,
              fontWeight: FontWeight.w400,
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: TextField(
              controller: controller,
              enabled: !_loading && !_transitioning,
              obscureText: obscureText,
              keyboardType: keyboardType,
              textInputAction: textInputAction,
              cursorColor: const Color(0xFF78DEAF),
              style: const TextStyle(
                color: Color(0xFFF3F5FA),
                fontSize: 14,
                height: 1.45,
                fontWeight: FontWeight.w400,
              ),
              decoration: InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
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
                        color: primary
                            ? const Color(0xFFFFFFFF)
                            : const Color(0xFFF3F5FA),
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
                borderRadius: BorderRadius.circular(4),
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
            color: Color(0xFFA6B0C3),
            fontSize: 13,
            height: 1.45,
            fontWeight: FontWeight.w400,
          ),
        ),
        const Spacer(),
        TextButton(
          onPressed: _loading || _transitioning ? null : _resetPassword,
          style: TextButton.styleFrom(
            foregroundColor: const Color(0xFFA995FF),
            padding: EdgeInsets.zero,
            minimumSize: const Size(0, 20),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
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
      ],
    );
  }

  Widget _signInForm(GlassQuality quality) {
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
              child: AuthGlassMessage(text: _error!, error: _messageIsError),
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
  static const double desktopBreakpoint = 1280;
  static const double formWidth = 440;
  static const double rightFormLeftInset = 144;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final baseTheme = Theme.of(context);
    return Theme(
      data: baseTheme.copyWith(
        textTheme: GoogleFonts.interTextTheme(baseTheme.textTheme),
        primaryTextTheme: GoogleFonts.interTextTheme(baseTheme.primaryTextTheme),
      ),
      child: Scaffold(
        backgroundColor: const Color(0xFF0B0D12),
        body: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < desktopBreakpoint) {
            return _buildCompact(
              context,
              tablet: constraints.maxWidth >= 768,
            );
          }

          return Center(
            child: FittedBox(
              fit: BoxFit.contain,
              alignment: Alignment.topCenter,
              child: SizedBox(
                width: referenceWidth,
                height: referenceHeight,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(width: leftPanelWidth, child: _buildLeftPanel()),
                    SizedBox(width: rightPanelWidth, child: _buildRightPanel()),
                  ],
                ),
              ),
            ),
          );
        },
      ),
      ),
    );
  }

  Widget _buildLeftPanel() {
    return LayoutBuilder(
      builder: (context, constraints) {
        return Stack(
          fit: StackFit.expand,
          children: [
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment(-0.33, -1),
                  end: Alignment(0.33, 1),
                  colors: [
                    Color(0xFF21173B),
                    Color(0xFF0A141A),
                  ],
                  stops: [0.0, 0.83333],
                ),
              ),
            ),
            Positioned(
              left: 64,
              top: 56,
              child: const _FigmaBrandMark(),
            ),
            Positioned(
              left: 64,
              top: 216,
              child: const Text(
                'LESS GUESSWORK. MORE MOMENTUM.',
                style: TextStyle(
                  color: Color(0xFF66DFE8),
                  fontSize: 11,
                  height: 1.45,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.15,
                ),
              ),
            ),
            Positioned(
              left: 64,
              top: 256,
              child: const Text(
                'Find the signal.\nMove forward.',
                style: TextStyle(
                  color: Color(0xFFF3F5FA),
                  fontSize: 56,
                  height: 1.45,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Positioned(
              left: 64,
              top: 448,
              child: const SizedBox(
                width: 560,
                child: Text(
                  'Your AI-powered workspace for turning complex data into clear, confident decisions.',
                  style: TextStyle(
                    color: Color(0xFFA6B0C3),
                    fontSize: 20,
                    height: 1.45,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ),
            ),
            Positioned(
              left: 64,
              top: 592,
              child: SizedBox(
                width: 592,
                height: 256,
                child: const _FigmaInsightCard(),
              ),
            ),
            Positioned(
              left: 64,
              top: 952,
              child: const Text(
                'Built for curious minds. Designed for real decisions.',
                style: TextStyle(
                  color: Color(0xFFA6B0C3),
                  fontSize: 12,
                  height: 1.45,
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
      child: Stack(
        children: [
          const Positioned(
            left: 144,
            top: 184,
            width: 91,
            child: Text(
              'WELCOME BACK',
              style: TextStyle(
                color: Color(0xFFA995FF),
                fontSize: 11,
                height: 1.45,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const Positioned(
            left: 144,
            top: 220,
            width: 480,
            child: Text(
              'Your next insight starts here.',
              style: TextStyle(
                color: Color(0xFFF3F5FA),
                fontSize: 30,
                height: 1.45,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const Positioned(
            left: 144,
            top: 280,
            width: 273,
            child: Text(
              'Sign in to your InsightFlow workspace.',
              style: TextStyle(
                color: Color(0xFFA6B0C3),
                fontSize: 15,
                height: 1.45,
                fontWeight: FontWeight.w400,
              ),
            ),
          ),
          Positioned(
            left: 144,
            top: 336,
            width: 440,
            child: child,
          ),
        ],
      ),
    );
  }

  Widget _buildCompact(BuildContext context, {required bool tablet}) {
    return Container(
      color: const Color(0xFF0B0D12),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            tablet ? 64 : 24,
            tablet ? 56 : 28,
            tablet ? 64 : 24,
            40,
          ),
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
                      color: Color(0xFFA995FF),
                      fontSize: 10,
                      height: 1.2,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 28),
                  const Text(
                    'Your next insight starts here.',
                    style: TextStyle(
                      color: Color(0xFFF3F5FA),
                      fontSize: 24,
                      height: 1.2,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Sign in to your InsightFlow workspace.',
                    style: TextStyle(
                      color: Color(0xFFA6B0C3),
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
          '◈',
          style: TextStyle(
            color: Color(0xFFF3F5FA),
            fontSize: 24,
            height: 1.45,
            fontWeight: FontWeight.w600,
          ),
        ),
        SizedBox(width: 8),
        Text(
          'InsightFlow',
          style: TextStyle(
            color: Color(0xFFF3F5FA),
            fontSize: 24,
            height: 1.45,
            fontWeight: FontWeight.w600,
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
    const bars = <({double left, double top, double height, Color color})>[
      (left: 24, top: 206.4, height: 19.6, color: Color(0xFF78DEAF)),
      (left: 78, top: 202.48, height: 23.52, color: Color(0xFF78DEAF)),
      (left: 132, top: 204.72, height: 21.28, color: Color(0xFF78DEAF)),
      (left: 186, top: 198, height: 28, color: Color(0xFF78DEAF)),
      (left: 240, top: 190.16, height: 35.84, color: Color(0xFF78DEAF)),
      (left: 294, top: 194.08, height: 31.92, color: Color(0xFF78DEAF)),
      (left: 348, top: 185.68, height: 40.32, color: Color(0xFF78DEAF)),
      (left: 402, top: 178.4, height: 47.6, color: Color(0xFF78DEAF)),
      (left: 456, top: 181.2, height: 44.8, color: Color(0xFF78DEAF)),
      (left: 510, top: 170, height: 56, color: Color(0xFF66DFE8)),
    ];

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF151922),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF2B3344)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          const Positioned(
            left: 24,
            top: 24,
            width: 124,
            child: Text(
              '✦ YOUR NEXT INSIGHT',
              style: TextStyle(
                color: Color(0xFFA995FF),
                fontSize: 11,
                height: 1.45,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const Positioned(
            left: 24,
            top: 64,
            width: 381,
            child: Text(
              'Revenue is up 12.8%. Here’s why.',
              style: TextStyle(
                color: Color(0xFFF3F5FA),
                fontSize: 24,
                height: 1.45,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const Positioned(
            left: 24,
            top: 112,
            width: 520,
            child: Text(
              'Enterprise accounts are driving your strongest quarter yet.',
              style: TextStyle(
                color: Color(0xFFA6B0C3),
                fontSize: 15,
                height: 1.45,
                fontWeight: FontWeight.w400,
              ),
            ),
          ),
          for (final bar in bars)
            Positioned(
              left: bar.left,
              top: bar.top,
              width: 36,
              height: bar.height,
              child: Container(
                decoration: BoxDecoration(
                  color: bar.color,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: const Color(0xFF2B3344)),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
