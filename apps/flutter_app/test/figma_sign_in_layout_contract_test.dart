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

    expect(source, contains('left: 144,\n            top: 184'));
    expect(source, contains('left: 144,\n            top: 220'));
    expect(source, contains('left: 144,\n            top: 280'));
    expect(source, contains('left: 144,\n            top: 336'));

    expect(source, contains('top: 120,\n            width: 440'));
    expect(source, contains('top: 224,\n            width: 440'));
    expect(source, contains('top: 328,\n            width: 440'));
    expect(source, contains('top: 384,\n            width: 440'));
    expect(source, contains('top: 464,\n            width: 245'));
    expect(source, contains('top: 576,\n            width: 440'));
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

  test('desktop sign-in controls keep the Figma component dimensions', () {
    final source =
        File('lib/features/auth/sign_in_screen.dart').readAsStringSync();

    expect(source, contains('height: 80'));
    expect(source, contains('borderRadius: BorderRadius.circular(16)'));
    expect(source, contains('height: 48'));
    expect(source, contains("label: 'Continue with Google'"));
    expect(source, contains("label: 'Sign in →'"));
    expect(source, contains("'☑ Keep me signed in'"));
    expect(source, contains("'Forgot password?'"));
  });
}
