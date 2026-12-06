import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('auth status screens use the shared Figma workspace visual system', () {
    final source =
        File('lib/features/auth/auth_gate.dart').readAsStringSync();

    for (final token in <String>[
      'Color(0xFF0B0D12)',
      'Color(0xFF151922)',
      'Color(0xFF1C2230)',
      'Color(0xFF2B3344)',
      'Color(0xFFF3F5FA)',
      'Color(0xFFA6B0C3)',
      'Color(0xFFA995FF)',
      'Color(0xFF66DFE8)',
      'Color(0xFF78DEAF)',
    ]) {
      expect(source, contains(token), reason: 'Missing Figma token: $token');
    }

    expect(source, contains("package:google_fonts/google_fonts.dart"));
    expect(source, contains('GoogleFonts.interTextTheme'));
    expect(source, contains('BorderRadius.circular(16)'));
    expect(source, contains('height: 48'));
  });

  test('auth status layout follows the sign-in and Management Cell breakpoints', () {
    final source =
        File('lib/features/auth/auth_gate.dart').readAsStringSync();

    expect(source, contains('static const double _desktopBreakpoint = 1280;'));
    expect(source, contains('static const double _tabletBreakpoint = 768;'));
    expect(source, contains('static const double _panelWidth = 568;'));
    expect(source, contains("ValueKey('auth-status-desktop-viewport')"));
    expect(source, contains("ValueKey('auth-status-desktop-scroll')"));
    expect(source, contains('fit: StackFit.expand'));
    expect(source, contains('return _buildDesktopViewport();'));
    expect(source, isNot(contains('width: _referenceWidth')));
    expect(source, isNot(contains('height: _referenceHeight')));
    expect(source, contains('left: 48, top: 48'));
    expect(source, contains('constraints.maxWidth >= _desktopBreakpoint'));
    expect(source, contains('constraints.maxWidth >= _tabletBreakpoint'));
  });

  test('initializing and workspace lookup states use the new status scaffold', () {
    final source =
        File('lib/features/auth/auth_gate.dart').readAsStringSync();

    expect(source, contains("title: 'AUTH / INITIALIZING'"));
    expect(
      source,
      contains("subtitle: 'CHECKING IDENTITY AND WORKSPACE AUTHORIZATION'"),
    );
    expect(source, contains('loading: true'));

    expect(source, contains("title: 'AUTH / WORKSPACE LOOKUP'"));
    expect(source, contains("subtitle: 'AUTHENTICATED IDENTITY VERIFIED'"));
    expect(source, contains('error: true'));
    expect(source, contains("actionLabel: 'Retry'"));
    expect(source, contains('onAction: _refresh'));
    expect(
      source,
      contains(
        'InsightFlow could not confirm your organization membership. '
        'Your account was not sent to the data workspace. '
        'Retry when the organization service is available.',
      ),
    );
  });

  test('new auth status shell removes the legacy animated glass treatment', () {
    final source =
        File('lib/features/auth/auth_gate.dart').readAsStringSync();

    final start = source.indexOf('class _FigmaAuthStatusScaffold');
    final end = source.indexOf('class _AuthLoading', start);
    expect(start, greaterThanOrEqualTo(0));
    expect(end, greaterThan(start));

    final statusShell = source.substring(start, end);
    expect(statusShell, isNot(contains('AuthGlassScaffold')));
    expect(statusShell, isNot(contains('GlassButton.custom')));
    expect(statusShell, isNot(contains('TechAnimatedBackground')));
    expect(statusShell, contains("child: Scaffold("));
    expect(statusShell, contains('backgroundColor: _background'));
  });

  test('authorization and retry behavior remain unchanged', () {
    final source =
        File('lib/features/auth/auth_gate.dart').readAsStringSync();

    expect(
      source,
      contains('resolveInsightFlowOnboardingStateFromBackend(widget.user.uid)'),
    );
    expect(source, contains('reconcileInsightFlowOnboardingWithRetry('));
    expect(source, contains('if (_loading) return const _AuthLoading();'));
    expect(source, contains('if (_workspaceLookupFailed)'));
    expect(source, contains('onAction: _refresh'));
  });
}
