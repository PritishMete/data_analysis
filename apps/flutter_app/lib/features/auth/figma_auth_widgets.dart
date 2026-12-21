import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../widgets/overlays/glass_dialog.dart' show InsightFlowDialogSurface;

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
    this.wideContent = false, this.centerContent = false,
  });
  final String title;
  final String subtitle;
  final String eyebrow;
  final List<Widget> children;
  final bool wideContent;
  final bool centerContent;

  @override
  Widget build(BuildContext context) => FigmaAuthScaffold(
    eyebrow: eyebrow, title: title, subtitle: subtitle, wideContent: wideContent,
    centerContent: centerContent,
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
      borderRadius: BorderRadius.circular(16),
      borderSide: const BorderSide(color: FigmaAuthColors.line),
    );
    return TextField(
      controller: controller, enabled: enabled, obscureText: obscureText,
      keyboardType: keyboardType, textInputAction: textInputAction,
      onSubmitted: onSubmitted, inputFormatters: inputFormatters,
      cursorColor: FigmaAuthColors.violet,
      style: const TextStyle(color: FigmaAuthColors.text, fontSize: 14),
      decoration: InputDecoration(
        filled: true, fillColor: FigmaAuthColors.panel,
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
    );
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
        child: OutlinedButton(
          onPressed: onTap,
          style: OutlinedButton.styleFrom(
            backgroundColor: FigmaAuthColors.panel,
            foregroundColor: FigmaAuthColors.text,
            disabledForegroundColor: FigmaAuthColors.muted,
            side: const BorderSide(color: FigmaAuthColors.line),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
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
        ),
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
    this.width = double.infinity, this.height = 48, this.primary = true,
  });
  final VoidCallback onTap;
  final bool enabled;
  final String label;
  final Widget child;
  final double width;
  final double height;
  final bool primary;
  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    child: SizedBox(
      width: width, height: height,
      child: FilledButton(
        onPressed: enabled ? onTap : null,
        style: FilledButton.styleFrom(
          backgroundColor: primary ? FigmaAuthColors.primary : FigmaAuthColors.raised,
          foregroundColor: primary ? FigmaAuthColors.background : FigmaAuthColors.text,
          disabledBackgroundColor: FigmaAuthColors.raised,
          disabledForegroundColor: FigmaAuthColors.muted,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        child: child,
      ),
    ),
  );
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
    this.accountCard = false,
    this.wideContent = false,
    this.centerContent = false,
  });

  final String eyebrow;
  final String title;
  final String subtitle;
  final bool signInLayout;
  final bool accountCard;
  final bool wideContent;
  final bool centerContent;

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

  Widget _accountCard() {
    const accent = Color(0xFF3DDC97);
    return InsightFlowDialogSurface(
      key: const ValueKey('auth-account-card'),
      showAmbientGlow: false,
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (signInLayout) ...[
            Text(eyebrow, style: const TextStyle(
              color: Color(0xFFB8A7FF), fontSize: 10,
              fontWeight: FontWeight.w700, letterSpacing: 0.35,
            )),
            const SizedBox(height: 22),
            Text(title, style: const TextStyle(
              color: Colors.white, fontSize: 24, height: 1.2, fontWeight: FontWeight.w700,
            )),
            const SizedBox(height: 12),
            Text(subtitle, style: TextStyle(
              color: Colors.white.withValues(alpha: 0.66), fontSize: 13, height: 1.5,
            )),
          ] else
            Row(children: [
              Container(
                width: 40, height: 40,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: accent.withValues(alpha: 0.35)),
                ),
                child: const Icon(CupertinoIcons.lock_shield_fill, color: accent, size: 19),
              ),
              const SizedBox(width: 12),
              Expanded(child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(
                    color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700,
                    letterSpacing: 0.1,
                  )),
                  const SizedBox(height: 4),
                  Text(subtitle, style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.58), fontSize: 16, height: 1.5,
                  )),
                ],
              )),
            ]),
          const SizedBox(height: 24),
          child,
        ],
      ),
    );
  }

  Widget _buildRightPanel() {
    if (signInLayout || centerContent) {
      return ColoredBox(
        color: FigmaAuthColors.background,
        child: LayoutBuilder(
          builder: (context, constraints) {
            const verticalPadding = 32.0;
            return SingleChildScrollView(
              key: const ValueKey('auth-right-panel-scroll'),
              padding: const EdgeInsets.symmetric(vertical: verticalPadding),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: math.max(0.0, constraints.maxHeight - verticalPadding * 2),
                ),
                child: Center(
                  child: SizedBox(
                    key: const ValueKey('auth-centered-form'),
                    width: formWidth,
                    child: accountCard ? _accountCard() : _formContents(),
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

  Widget _formContents() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(eyebrow, style: const TextStyle(
          color: FigmaAuthColors.violet, fontSize: 11,
          fontWeight: FontWeight.w600, height: 1.45,
        )),
        const SizedBox(height: 24),
        Text(title, style: const TextStyle(
          color: FigmaAuthColors.text, fontSize: 30,
          fontWeight: FontWeight.w600, height: 1.45,
        )),
        const SizedBox(height: 12),
        Text(subtitle, style: const TextStyle(
          color: FigmaAuthColors.muted, fontSize: 15, height: 1.45,
        )),
        const SizedBox(height: 32),
        child,
      ],
    );
  }

  Widget _buildCompact(BuildContext context, {required bool tablet}) {
    return ColoredBox(
      color: FigmaAuthColors.background,
      child: SafeArea(
        child: SingleChildScrollView(
          key: const ValueKey('auth-compact-scroll'),
          padding: EdgeInsets.fromLTRB(
            tablet ? 64 : 24, tablet ? 56 : 28, tablet ? 64 : 24, 40,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: wideContent ? 560 : formWidth),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const _FigmaBrandMark(),
                  const SizedBox(height: 48),
                  if (signInLayout) ...[
                    Text(eyebrow, style: const TextStyle(
                      color: FigmaAuthColors.violet, fontSize: 10,
                      fontWeight: FontWeight.w600,
                    )),
                    const SizedBox(height: 28),
                    Text(title, style: const TextStyle(
                      color: FigmaAuthColors.text, fontSize: 24,
                      fontWeight: FontWeight.w700, height: 1.2,
                    )),
                    const SizedBox(height: 14),
                    Text(subtitle, style: const TextStyle(
                      color: FigmaAuthColors.muted, fontSize: 13, height: 1.45,
                    )),
                    const SizedBox(height: 36),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.topLeft,
                      child: SizedBox(width: formWidth, child: child),
                    ),
                  ] else
                    _formContents(),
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
