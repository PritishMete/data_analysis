import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('sign-in desktop layout is pinned to Figma frame 2:3 geometry', () {
    final source =
        File('lib/features/auth/figma_auth_widgets.dart').readAsStringSync() +
        File('lib/features/auth/sign_in_screen.dart').readAsStringSync();

    expect(source, contains('static const double referenceWidth = 1440;'));
    expect(source, contains('static const double referenceHeight = 1040;'));
    expect(source, contains('static const double leftPanelWidth = 720;'));
    expect(source, contains('static const double rightPanelWidth = 720;'));
    expect(source, contains('static const double desktopBreakpoint = 1280;'));
    expect(source, contains('tablet: constraints.maxWidth >= 768'));

    expect(source, contains('left: 64,\n              top: 56'));
    expect(source, contains('left: 64,\n              top: 216'));
    expect(source, contains('left: 64,\n              top: 256'));
    expect(source, contains('left: 64,\n              top: 448'));
    expect(source, contains('left: 64,\n              top: 592'));
    expect(source, contains('left: 64,\n              top: 952'));

    // The forms intentionally center within the right half rather than use
    // the old absolute origin. Existing reference dimensions and left brand
    // coordinates remain pinned.
    expect(source, contains("ValueKey('auth-centered-form')"));
    expect(source, contains('width: formWidth'));
    expect(source, contains('minHeight: math.max(0.0, constraints.maxHeight - verticalPadding * 2)'));
    expect(source, contains('static const double formWidth = 440;'));
    expect(source, contains('if (signInLayout || centerContent)'));
    expect(source, contains('centerContent: true'));
    expect(source, contains('FigmaAuthModeSwitch('));
    expect(source, contains('enabledMouseCursor: SystemMouseCursors.click'));
  });

  test('sign-in uses the Figma dark tokens and no outer glass card', () {
    final source =
        File('lib/features/auth/figma_auth_widgets.dart').readAsStringSync() +
        File('lib/features/auth/sign_in_screen.dart').readAsStringSync();

    expect(source, contains('Color(0xFF0B0D12)'));
    expect(source, contains('Color(0xFF151922)'));
    expect(source, contains('Color(0xFF1C2230)'));
    expect(source, contains('Color(0xFF2B3344)'));
    expect(source, contains('Color(0xFFF3F5FA)'));
    expect(source, contains('Color(0xFFA6B0C3)'));
    expect(source, contains('Color(0xFFA995FF)'));
    expect(source, contains('Color(0xFF66DFE8)'));
    expect(source, contains('Color(0xFF78DEAF)'));
    expect(source, contains('GoogleFonts.interTextTheme'));

    final signIn = File('lib/features/auth/sign_in_screen.dart').readAsStringSync();
    expect(signIn, contains('FigmaAuthScaffold(signInLayout: true'));
    expect(signIn, contains('FigmaAuthFormScaffold('));
    expect(signIn, isNot(contains('InsightFlowDialogSurface')));
    expect(signIn, isNot(contains('AuthGlassScaffold')));
    expect(source, contains('auth-right-panel-scroll'));
    expect(source, contains('auth-compact-scroll'));
  });

  test('auth field labels are pure white while hints remain muted', () {
    final shared = File('lib/features/auth/figma_auth_widgets.dart').readAsStringSync();
    final signIn = File('lib/features/auth/sign_in_screen.dart').readAsStringSync();
    expect(shared, contains('static const fieldLabel = Color(0xFFFFFFFF);'));
    expect(shared, contains('child: Text(text.toUpperCase(), style: const TextStyle(\n      color: FigmaAuthColors.fieldLabel,'));
    expect(signIn, contains('label,\n              style: const TextStyle(\n                color: FigmaAuthColors.fieldLabel,'));
    expect(shared, contains('hintStyle: const TextStyle(color: FigmaAuthColors.muted, fontSize: 14)'));
  });

  test('desktop sign-in controls keep the Figma component dimensions', () {
    final source =
        File('lib/features/auth/sign_in_screen.dart').readAsStringSync();

    expect(source, contains('height: 80'));
    expect(source, contains('borderRadius: BorderRadius.circular(16)'));
    expect(source, contains('height: 48'));
    expect(source, contains("label: 'Continue with Google'"));
    expect(source, contains("label: 'Sign in →'"));
    expect(source, contains('Checkbox('));
    expect(source, contains('value: _rememberDevice'));
    expect(source, contains('onChanged: disabled'));
    expect(source, contains("'Keep me signed in'"));
    expect(source, contains("'Forgot your password?'"));
    expect(source, contains('fontSize: 15'));
    expect(source, contains('WrapAlignment.spaceBetween'));
    expect(source, contains('hintStyle: const TextStyle(\n                  color: Color(0xFFA6B0C3),'));
    expect(source, isNot(contains("'☑ Keep me signed in'")));
  });
}
