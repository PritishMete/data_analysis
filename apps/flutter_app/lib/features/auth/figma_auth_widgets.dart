import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../theme/flat_glass_settings.dart';
import '../../liquid_glass_widgets.dart' show AdaptiveGlass, LiquidGlassSettings,
    LiquidRoundedRectangle, LiquidRoundedSuperellipse;

/// Shared glass for authentication and onboarding fields and actions.
class AuthGlassControl extends StatelessWidget {
  const AuthGlassControl({
    super.key,
    required this.child,
    this.field = false,
    this.primary = false,
  });

  final Widget child;
  final bool field;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(field ? 12 : 24);
    const target = flatGlassSettings;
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
}

abstract final class FigmaAuthColors {
  static const background = Color(0xFF0B0D12);
  static const panel = Color(0xFF151922);
  static const raised = Color(0xFF1C2230);
  static const line = Color(0xFF2B3344);
  static const text = Color(0xFFF3F5FA);
  static const muted = Color(0xFFA6B0C3);
  static const fieldLabel = Color(0xFFFFFFFF);
  static const violet = Color(0xFFA995FF);
  static const cyan = Color(0xFF66DFE8);
  static const primary = Color(0xFF78DEAF);
  static const danger = Color(0xFFFF7A90);
}

/// Identical interactive links in both authentication modes.
class FigmaAuthModeSwitch extends StatelessWidget {
  const FigmaAuthModeSwitch({
    super.key,
    required this.prompt,
    required this.action,
    required this.onPressed,
  });

  final String prompt;
  final String action;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.center,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      Text(prompt, style: const TextStyle(
        color: FigmaAuthColors.muted, fontSize: 13, height: 1.45,
      )),
      TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          foregroundColor: FigmaAuthColors.violet,
          enabledMouseCursor: SystemMouseCursors.click,
          disabledMouseCursor: SystemMouseCursors.basic,
          minimumSize: const Size(0, 32),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, height: 1.45),
        ),
        child: Text(action),
      ),
    ],
  );
}

/// Flat, card-free authentication form on the same shell as sign-in.
class FigmaAuthFormScaffold extends StatelessWidget {
  const FigmaAuthFormScaffold({
    super.key, required this.title, required this.subtitle,
    required this.children, this.eyebrow = 'GET STARTED',
    this.wideContent = false, this.centerContent = false, this.fitAuthHeight = false,
  });
  final String title;
  final String subtitle;
  final String eyebrow;
  final List<Widget> children;
  final bool wideContent;
  final bool centerContent;
  final bool fitAuthHeight;

  @override
  Widget build(BuildContext context) => FigmaAuthScaffold(
    eyebrow: eyebrow, title: title, subtitle: subtitle, wideContent: wideContent,
    centerContent: centerContent, fitAuthHeight: fitAuthHeight,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
}

class FigmaAuthLabel extends StatelessWidget {
  const FigmaAuthLabel(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(text.toUpperCase(), style: const TextStyle(
      color: FigmaAuthColors.fieldLabel, fontSize: 12,
      fontWeight: FontWeight.w500, height: 1.3,
    )),
  );
}

class FigmaAuthTextField extends StatelessWidget {
  const FigmaAuthTextField({
    super.key, required this.controller, required this.placeholder,
    this.enabled = true, this.obscureText = false, this.keyboardType,
    this.textInputAction, this.onSubmitted, this.inputFormatters,
    this.suffixIcon,
  });
  final TextEditingController controller;
  final String placeholder;
  final bool enabled;
  final bool obscureText;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;
  final List<TextInputFormatter>? inputFormatters;
  final Widget? suffixIcon;

  @override
  Widget build(BuildContext context) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: Colors.transparent),
    );
    return AuthGlassControl(field: true, child: TextField(
      controller: controller, enabled: enabled, obscureText: obscureText,
      keyboardType: keyboardType, textInputAction: textInputAction,
      onSubmitted: onSubmitted, inputFormatters: inputFormatters,
      cursorColor: FigmaAuthColors.violet,
      style: const TextStyle(color: FigmaAuthColors.text, fontSize: 14),
      decoration: InputDecoration(
        filled: false,
        hintText: placeholder,
        hintStyle: const TextStyle(color: FigmaAuthColors.muted, fontSize: 14),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
        border: border, enabledBorder: border, disabledBorder: border,
        focusedBorder: border.copyWith(
          borderSide: const BorderSide(color: FigmaAuthColors.violet),
        ),
        suffixIcon: suffixIcon,
      ),
    ));
  }
}

class FigmaAuthPasswordField extends StatefulWidget {
  const FigmaAuthPasswordField({
    super.key, required this.controller, required this.placeholder,
    this.enabled = true, this.textInputAction, this.onSubmitted,
  });
  final TextEditingController controller;
  final String placeholder;
  final bool enabled;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;
  @override
  State<FigmaAuthPasswordField> createState() => _FigmaAuthPasswordFieldState();
}

class _FigmaAuthPasswordFieldState extends State<FigmaAuthPasswordField> {
  bool _obscure = true;
  @override
  Widget build(BuildContext context) => FigmaAuthTextField(
    controller: widget.controller, placeholder: widget.placeholder,
    enabled: widget.enabled, textInputAction: widget.textInputAction,
    onSubmitted: widget.onSubmitted, obscureText: _obscure,
    suffixIcon: IconButton(
      tooltip: _obscure ? 'Show password' : 'Hide password',
      color: FigmaAuthColors.muted,
      onPressed: widget.enabled ? () => setState(() => _obscure = !_obscure) : null,
      icon: Icon(_obscure ? Icons.visibility_off_outlined : Icons.visibility_outlined),
    ),
  );
}

/// Password policy shared by every website password-creation and change flow.
List<(String, bool)> _passwordChecks(String value) => [
  ('At least 8 characters', value.characters.length >= 8),
  ('One uppercase letter', RegExp(r'[A-Z]').hasMatch(value)),
  ('One lowercase letter', RegExp(r'[a-z]').hasMatch(value)),
  ('One number', RegExp(r'[0-9]').hasMatch(value)),
  ('One special character', RegExp(r'[\p{P}\p{S}]', unicode: true).hasMatch(value)),
];

bool insightFlowPasswordIsValid(String password) =>
    _passwordChecks(password).every((rule) => rule.$2);

class FigmaAuthPasswordRequirements extends StatelessWidget {
  const FigmaAuthPasswordRequirements({super.key, required this.controller});
  final TextEditingController controller;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller,
    builder: (context, _) {
      final checks = _passwordChecks(controller.text);
      final passed = checks.where((item) => item.$2).length;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    minHeight: 5,
                    semanticsLabel: 'Password requirements, $passed of ${checks.length} met',
                    value: passed / checks.length,
                    backgroundColor: FigmaAuthColors.line,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      passed == checks.length
                          ? FigmaAuthColors.primary
                          : FigmaAuthColors.violet,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 9),
              Text('$passed/5', style: const TextStyle(
                color: FigmaAuthColors.muted, fontSize: 11,
              )),
            ],
          ),
          const SizedBox(height: 9),
          ...checks.map((item) => Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: Row(
              children: [
                Icon(
                  item.$2 ? Icons.check_circle : Icons.circle_outlined,
                  size: 14,
                  color: item.$2 ? FigmaAuthColors.primary : FigmaAuthColors.muted,
                ),
                const SizedBox(width: 8),
                Flexible(child: Text(item.$1,
                  semanticsLabel: "${item.$1}, ${item.$2 ? 'met' : 'unmet'}",
                  style: TextStyle(
                  color: item.$2 ? FigmaAuthColors.text : FigmaAuthColors.muted,
                  fontSize: 12,
                ))),
              ],
            ),
          )),
        ],
      );
    },
  );
}

class FigmaAuthSelectField extends StatelessWidget {
  const FigmaAuthSelectField({
    super.key, required this.label, required this.value,
    required this.placeholder, required this.onTap,
  });
  final String label;
  final String? value;
  final String placeholder;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      FigmaAuthLabel(label),
      SizedBox(
        height: 46,
        child: AuthGlassControl(field: true, child: OutlinedButton(
          onPressed: onTap,
          style: OutlinedButton.styleFrom(
            backgroundColor: Colors.transparent,
            foregroundColor: FigmaAuthColors.text,
            disabledForegroundColor: FigmaAuthColors.muted,
            side: BorderSide.none,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            padding: const EdgeInsets.symmetric(horizontal: 12),
          ),
          child: Row(
            children: [
              Expanded(child: Text(
                value?.isNotEmpty == true ? value! : placeholder,
                maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  color: value?.isNotEmpty == true
                      ? FigmaAuthColors.text
                      : FigmaAuthColors.muted,
                ),
              )),
              const Icon(Icons.keyboard_arrow_down, size: 18),
            ],
          ),
        )),
      ),
    ],
  );
}

class FigmaAuthSurface extends StatelessWidget {
  const FigmaAuthSurface({super.key, required this.child, this.padding = const EdgeInsets.all(16)});
  final Widget child;
  final EdgeInsetsGeometry padding;
  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: BoxDecoration(
      color: FigmaAuthColors.panel,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: FigmaAuthColors.line),
    ),
    child: child,
  );
}

class ConnectionReference extends StatelessWidget {
  const ConnectionReference(this.value, {super.key});
  final String value;

  @override
  Widget build(BuildContext context) => FigmaAuthSurface(
    child: Column(children: [
      const Text('Connection reference', style: TextStyle(
        fontSize: 13, color: FigmaAuthColors.muted,
      )),
      const SizedBox(height: 6),
      FittedBox(fit: BoxFit.scaleDown, child: Text(value, style: const TextStyle(
        color: FigmaAuthColors.text, fontSize: 24, letterSpacing: 3,
        fontWeight: FontWeight.w600,
      ))),
    ]),
  );
}

class FigmaAuthMessage extends StatelessWidget {
  const FigmaAuthMessage({super.key, required this.text, this.error = true});
  final String text;
  final bool error;
  @override
  Widget build(BuildContext context) => FigmaAuthSurface(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(error ? Icons.info_outline : Icons.check_circle_outline,
          size: 18, color: error ? FigmaAuthColors.danger : FigmaAuthColors.primary),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: const TextStyle(
          color: FigmaAuthColors.text, fontSize: 13, height: 1.45,
        ))),
      ],
    ),
  );
}

class FigmaAuthButton extends StatelessWidget {
  const FigmaAuthButton({
    super.key, required this.onTap, required this.enabled,
    required this.label, required this.child,
    this.width = double.infinity, this.height = 48, this.primary = true, this.glass = false,
  });
  final VoidCallback onTap;
  final bool enabled;
  final String label;
  final Widget child;
  final double width;
  final double height;
  final bool primary;
  final bool glass;
  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    child: SizedBox(
      width: width, height: height,
      child: _button(),
    ),
  );

  Widget _button() {
    final button = FilledButton(
        onPressed: enabled ? onTap : null,
        style: FilledButton.styleFrom(
          backgroundColor: glass ? Colors.transparent : primary ? FigmaAuthColors.primary : FigmaAuthColors.raised,
          foregroundColor: primary ? FigmaAuthColors.background : FigmaAuthColors.text,
          disabledBackgroundColor: glass ? Colors.transparent : FigmaAuthColors.raised,
          disabledForegroundColor: FigmaAuthColors.muted,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(glass ? 24 : 16)),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        child: child,
      );
    return glass ? AuthGlassControl(primary: primary && enabled, child: button) : button;
  }
}

/// Shared desktop reference: the sign-in brand panel never changes with the form.
class FigmaAuthScaffold extends StatelessWidget {
  const FigmaAuthScaffold({
    super.key,
    required this.child,
    this.eyebrow = 'WELCOME BACK',
    this.title = 'Your next insight starts here.',
    this.subtitle = 'Sign in to your InsightFlow workspace.',
    this.signInLayout = false,
    this.wideContent = false,
    this.centerContent = false, this.fitAuthHeight = false,
  });

  final String eyebrow;
  final String title;
  final String subtitle;
  final bool signInLayout;
  final bool wideContent;
  final bool centerContent;
  final bool fitAuthHeight;

  static const double referenceWidth = 1440;
  static const double referenceHeight = 1040;
  static const double leftPanelWidth = 720;
  static const double rightPanelWidth = 720;
  static const double desktopBreakpoint = 1280;
  static const double formWidth = 440;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final baseTheme = Theme.of(context);
    return Theme(
      data: GoogleFonts.config.allowRuntimeFetching
          ? baseTheme.copyWith(
              textTheme: GoogleFonts.interTextTheme(baseTheme.textTheme),
              primaryTextTheme: GoogleFonts.interTextTheme(baseTheme.primaryTextTheme),
            )
          : baseTheme,
      child: Scaffold(
        backgroundColor: const Color(0xFF0B0D12),
        body: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < desktopBreakpoint) {
            return _buildCompact(
              context,
              tablet: constraints.maxWidth >= 768,
              height: constraints.maxHeight,
            );
          }

          // Both centered auth and long onboarding forms occupy the actual
          // viewport. Only the decorative artwork uses reference dimensions.
          return Row(
            key: const ValueKey('auth-desktop-viewport'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: _buildLeftPanel()),
              Expanded(child: _buildRightPanel()),
            ],
          );
        },
      ),
      ),
    );
  }

  Widget _buildLeftPanel() {
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: const Color(0xFF2B3344)),
        gradient: LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          transform: GradientRotation(19.09349200048561 * math.pi / 180),
          colors: const [Color(0xFF21173B), Color(0xFF0A141A)],
          stops: const [0.0, 0.83333],
        ),
      ),
      child: Center(
        child: FittedBox(
          fit: BoxFit.contain,
          child: SizedBox(
            width: leftPanelWidth,
            height: referenceHeight,
            child: Stack(
              fit: StackFit.expand,
              children: [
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
            ),
          ),
        ),
      ),
    );
  }

  // Keep enlarged text and keyboard-constrained layouts scrollable.
  Widget _fitForm(BuildContext context, double height, Widget form) {
    if (!fitAuthHeight || MediaQuery.textScalerOf(context).scale(14) > 15 ||
        MediaQuery.viewInsetsOf(context).bottom > 0) {
      return form;
    }
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: math.max(480.0, height)),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: SizedBox(width: formWidth, child: form),
      ),
    );
  }

  Widget _buildRightPanel() {
    if (signInLayout || centerContent) {
      return ColoredBox(
        color: FigmaAuthColors.background,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final verticalPadding = fitAuthHeight ? 12.0 : 32.0;
            return SingleChildScrollView(
              key: const ValueKey('auth-right-panel-scroll'),
              padding: EdgeInsets.symmetric(vertical: verticalPadding),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: math.max(0.0, constraints.maxHeight - verticalPadding * 2),
                ),
                child: Center(
                  child: SizedBox(
                    key: const ValueKey('auth-centered-form'),
                    width: formWidth,
                    child: _fitForm(context, constraints.maxHeight - verticalPadding * 2, _formContents(tight: fitAuthHeight && constraints.maxHeight < 850)),
                  ),
                ),
              ),
            );
          },
        ),
      );
    }
    // Long onboarding forms retain their independent scroll layout.
    return ColoredBox(
      color: FigmaAuthColors.background,
      child: SingleChildScrollView(
        key: const ValueKey('auth-right-panel-scroll'),
        padding: EdgeInsets.fromLTRB(
          wideContent ? 80 : 140, 96, wideContent ? 80 : 140, 64,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: wideContent ? 560 : formWidth),
            child: _formContents(),
          ),
        ),
      ),
    );
  }

  Widget _formContents({bool tight = false}) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(eyebrow, style: const TextStyle(
          color: FigmaAuthColors.violet, fontSize: 11,
          fontWeight: FontWeight.w600, height: 1.45,
        )),
        SizedBox(height: tight ? 12 : 24),
        Text(title, style: const TextStyle(
          color: FigmaAuthColors.text, fontSize: 30,
          fontWeight: FontWeight.w600, height: 1.45,
        )),
        SizedBox(height: tight ? 6 : 12),
        Text(subtitle, style: const TextStyle(
          color: FigmaAuthColors.muted, fontSize: 15, height: 1.45,
        )),
        SizedBox(height: tight ? 16 : 32),
        child,
      ],
    );
  }

  Widget _buildCompact(BuildContext context, {required bool tablet, required double height}) {
    return ColoredBox(
      color: FigmaAuthColors.background,
      child: SafeArea(
        child: SingleChildScrollView(
          key: const ValueKey('auth-compact-scroll'),
          padding: EdgeInsets.fromLTRB(
            tablet ? 64 : 24, fitAuthHeight ? 12 : (tablet ? 56 : 28),
            tablet ? 64 : 24, fitAuthHeight ? 12 : 40,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: wideContent ? 560 : formWidth),
              child: _fitForm(context, height - MediaQuery.paddingOf(context).vertical - 24, Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const _FigmaBrandMark(),
                  SizedBox(height: fitAuthHeight ? 16 : 48),
                  if (signInLayout) ...[
                    Text(eyebrow, style: const TextStyle(
                      color: FigmaAuthColors.violet, fontSize: 10,
                      fontWeight: FontWeight.w600,
                    )),
                    SizedBox(height: fitAuthHeight ? 14 : 28),
                    Text(title, style: const TextStyle(
                      color: FigmaAuthColors.text, fontSize: 24,
                      fontWeight: FontWeight.w700, height: 1.2,
                    )),
                    SizedBox(height: fitAuthHeight ? 7 : 14),
                    Text(subtitle, style: const TextStyle(
                      color: FigmaAuthColors.muted, fontSize: 13, height: 1.45,
                    )),
                    SizedBox(height: fitAuthHeight ? 18 : 36),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.topLeft,
                      child: SizedBox(width: formWidth, child: child),
                    ),
                  ] else
                    _formContents(tight: fitAuthHeight),
                ],
              )),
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
    return const SizedBox(
      width: 167,
      height: 35,
      child: Text(
        '◈ InsightFlow',
        style: TextStyle(
          color: Color(0xFFF3F5FA),
          fontSize: 24,
          height: 1.45,
          fontWeight: FontWeight.w600,
        ),
      ),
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
