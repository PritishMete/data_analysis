import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../lib/core/auth/supabase_auth_service.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'package:liquid_glass_widgets/features/auth/sign_in_screen.dart';
import 'package:liquid_glass_widgets/features/auth/sign_up_screen.dart';
import 'package:liquid_glass_widgets/features/auth/account_management_screen.dart';
import 'package:liquid_glass_widgets/features/auth/figma_auth_widgets.dart';

void main() {
  setUp(() { GoogleFonts.config.allowRuntimeFetching = false; });
  tearDown(() { GoogleFonts.config.allowRuntimeFetching = true; });

  test('auth stream stays subscribed after a provider error and delivers logout', () async {
    final provider = StreamController<AuthState>();
    final local = StreamController<AuthState>.broadcast();
    var errors = 0;
    final iterator = StreamIterator(watchInsightFlowAuthStates(
      provider: provider.stream,
      localEvents: local.stream,
      readSession: () => null,
      onProviderError: (_, _) => errors++,
    ));
    try {
      expect(await iterator.moveNext(), isTrue);
      expect(iterator.current.event, AuthChangeEvent.initialSession);
      provider.addError(StateError('temporary provider error'));
      expect(await iterator.moveNext(), isTrue);
      expect(iterator.current.event, AuthChangeEvent.signedOut);
      expect(errors, 1);

      // The provider subscription must still deliver later events.
      provider.add(AuthState(AuthChangeEvent.tokenRefreshed, null));
      expect(await iterator.moveNext(), isTrue);
      expect(iterator.current.event, AuthChangeEvent.tokenRefreshed);

      // A completed local logout is observed even without a provider event.
      local.add(AuthState(AuthChangeEvent.signedOut, null));
      expect(await iterator.moveNext(), isTrue);
      expect(iterator.current.event, AuthChangeEvent.signedOut);
      expect(iterator.current.session, isNull);
    } finally {
      await iterator.cancel();
      await provider.close();
      await local.close();
    }
  });

  Future<void> pumpAuthApp(
    WidgetTester tester,
    Widget child, {
    Size size = const Size(330, 556),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      LiquidGlassWidgets.wrap(
        theme: GlassThemeData(
          brightness: Brightness.dark,
          dark: const GlassThemeVariant(
            settings: GlassThemeSettings(
              glassColor: Color(0x1FFFFFFF),
              thickness: 20,
              blur: 14,
              refractiveIndex: 0.9,
              saturation: 1.2,
              ambientStrength: 0.4,
              lightIntensity: 0.8,
            ),
            quality: GlassQuality.minimal,
          ),
        ),
        child: CupertinoApp(
          theme: const CupertinoThemeData(brightness: Brightness.dark),
          home: child,
        ),
      ),
    );

    await tester.pump();
  }


  Future<void> pumpFigmaAuth(WidgetTester tester, Widget child, Size size) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: child));
    await tester.pump();
  }

  testWidgets('magic link validates email, skips password and limits resends', (tester) async {
    final requests = <String>[];
    final send = Completer<void>();
    await pumpFigmaAuth(tester, SignInScreen(requestMagicLink: (email) {
      requests.add(email);
      return send.future;
    }), const Size(1440, 1040));
    final button = find.text('Send magic link');
    final email = find.byType(TextField).first;
    for (final input in ['', 'invalid']) {
      await tester.enterText(email, input);
      await tester.tap(button);
      await tester.pump();
      expect(find.textContaining('Enter a valid work email'), findsOneWidget);
      expect(requests, isEmpty);
    }
    await tester.enterText(email, '  member@example.org  ');
    await tester.tap(button);
    await tester.pump();
    expect(find.text('Sending…'), findsOneWidget);
    expect(requests, ['member@example.org']);
    send.complete();
    await tester.pumpAndSettle();
    expect(find.textContaining('If this email is registered'), findsOneWidget);
    await tester.tap(button);
    await tester.pump();
    expect(find.textContaining('Please wait a minute'), findsOneWidget);
    expect(requests, hasLength(1));
  });

  testWidgets('magic link failure offers a safe retry without a password', (tester) async {
    var attempts = 0;
    await pumpFigmaAuth(tester, SignInScreen(requestMagicLink: (_) async {
      if (++attempts == 1) throw StateError('private provider error');
    }), const Size(1440, 1040));
    await tester.enterText(find.byType(TextField).first, 'member@example.org');
    await tester.tap(find.text('Send magic link'));
    await tester.pumpAndSettle();
    expect(find.textContaining('private provider error'), findsNothing);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(find.textContaining('If this email is registered'), findsOneWidget);
  });

  testWidgets('onboarding fields and actions share the flat glass preset', (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await pumpFigmaAuth(tester, FigmaAuthFormScaffold(
      title: 'Profile', subtitle: 'Workspace',
      children: [
        FigmaAuthTextField(controller: controller, placeholder: 'Name'),
        FigmaAuthSelectField(label: 'Country', value: null, placeholder: 'Choose', onTap: () {}),
        FigmaAuthButton(glass: true, label: 'Continue', enabled: true,
          onTap: () {}, child: const Text('Continue')),
      ],
    ), const Size(1280, 720));
    await tester.pump(const Duration(milliseconds: 100));
    final controls = find.byType(AdaptiveGlass);
    expect(controls, findsNWidgets(3));
    expect(tester.widget<AdaptiveGlass>(controls.first).settings.thickness, inExclusiveRange(10, 14.67));
    await tester.pump(const Duration(milliseconds: 200));
    for (final glass in tester.widgetList<AdaptiveGlass>(controls)) {
      expect(glass.settings.thickness, 14.67);
      expect(glass.settings.fresnelStrength, 0.12);
      expect(glass.settings.edgeAbsorption, 0.0);
    }
  });

  testWidgets('glass animates to the flat rim preset on both forms', (tester) async {
    await pumpFigmaAuth(tester, const SignInScreen(), const Size(1440, 1040));
    final controls = find.byType(AdaptiveGlass);
    await tester.pump(const Duration(milliseconds: 100));
    final mid = tester.widget<AdaptiveGlass>(controls.first).settings;
    expect(mid.thickness, inExclusiveRange(10, 14.67));
    expect(mid.fresnelStrength, inExclusiveRange(0.12, 1));
    void checkPreset() {
      expect(controls, findsNWidgets(5));
      for (final glass in tester.widgetList<AdaptiveGlass>(controls)) {
        expect(glass.settings.thickness, 14.67);
        expect(glass.settings.fresnelStrength, 0.12);
        expect(glass.settings.edgeAbsorption, 0.0);
      }
    }
    await tester.pump(const Duration(milliseconds: 300));
    checkPreset();
    await tester.tap(find.text('Create an account'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    checkPreset();
  });

  testWidgets('desktop sign-in and signup share the brand and right form panel', (tester) async {
    await pumpFigmaAuth(tester, const SignInScreen(), const Size(1440, 1040));
    final brand = find.text('Find the signal.\nMove forward.');
    expect(brand, findsOneWidget);
    expect(tester.getTopLeft(brand).dx, lessThan(720));
    expect(tester.getTopLeft(find.text('Your next insight starts here.')).dx, greaterThan(720));
    expect(find.byType(TextField), findsNWidgets(2));
    final form = find.byKey(const ValueKey('auth-centered-form'));
    expect(find.byKey(const ValueKey('auth-account-card')), findsNothing);
    expect(find.descendant(of: form, matching: find.byType(AdaptiveGlass)), findsNWidgets(5));
    expect(tester.getSize(form).width, 440);
    expect(tester.getCenter(form).dx, closeTo(1080, 0.5));
    expect(tester.getCenter(form).dy, closeTo(520, 0.5));
    final create = tester.widget<TextButton>(
      find.ancestor(of: find.text('Create an account'), matching: find.byType(TextButton)),
    );
    expect(create.style!.mouseCursor!.resolve({WidgetState.hovered}), SystemMouseCursors.click);
    await tester.tap(find.text('Create an account'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(brand, findsOneWidget);
    expect(tester.getTopLeft(find.text('Create account')).dx, greaterThan(720));
    expect(find.byType(TextField), findsNWidgets(4));
    expect(find.byKey(const ValueKey('auth-account-card')), findsNothing);
    expect(find.descendant(of: form, matching: find.byType(AdaptiveGlass)), findsNWidgets(5));
    expect(tester.getSize(form).width, 440);
    expect(tester.getCenter(form).dx, closeTo(1080, 0.5));
    expect(tester.getCenter(form).dy, closeTo(520, 0.5));
    final back = tester.widget<TextButton>(
      find.ancestor(of: find.text('Sign in'), matching: find.byType(TextButton)),
    );
    expect(back.style!.mouseCursor!.resolve({WidgetState.hovered}), SystemMouseCursors.click);
    expect(find.byKey(const ValueKey('auth-right-panel-scroll')), findsOneWidget);
    expect(find.byType(SignUpScreen), findsNothing);
    await tester.ensureVisible(find.text('Sign in'));
    await tester.tap(find.text('Sign in'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Sign in →'), findsOneWidget);
    expect(brand, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop sign-in and signup center in the true wider viewport half', (tester) async {
    await pumpFigmaAuth(tester, const SignInScreen(), const Size(1920, 1080));
    final form = find.byKey(const ValueKey('auth-centered-form'));
    expect(tester.getSize(form).width, 440);
    expect(tester.getCenter(form).dx, closeTo(1440, 0.5));
    expect(tester.getCenter(form).dy, closeTo(540, 0.5));
    await tester.tap(find.text('Create an account'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.getCenter(form).dx, closeTo(1440, 0.5));
    expect(tester.getCenter(form).dy, closeTo(540, 0.5));
    expect(tester.takeException(), isNull);
  });

  for (final size in const [Size(1366, 640), Size(1280, 720), Size(1024, 680), Size(390, 740)]) {
    testWidgets('both auth forms fit the viewport at $size', (tester) async {
      await pumpFigmaAuth(tester, const SignInScreen(), size);
      final scroll = find.descendant(
        of: find.byKey(ValueKey(size.width >= 1280 ? 'auth-right-panel-scroll' : 'auth-compact-scroll')),
        matching: find.byType(Scrollable),
      ).first;
      expect(tester.state<ScrollableState>(scroll).position.maxScrollExtent, closeTo(0, 0.01));
      await tester.tap(find.text('Create an account'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Create Account').hitTestable(), findsOneWidget);
      expect(tester.state<ScrollableState>(scroll).position.maxScrollExtent, closeTo(0, 0.01));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('compact signup scrolls and preserves password visibility control', (tester) async {
    await pumpFigmaAuth(tester, const SignUpScreen(), const Size(330, 556));
    expect(find.byKey(const ValueKey('auth-compact-scroll')), findsOneWidget);
    expect(find.text('Create account'), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(4));
    final reveal = find.byTooltip('Show password').first;
    await tester.ensureVisible(reveal);
    await tester.tap(reveal);
    await tester.pump();
    expect(find.byTooltip('Hide password'), findsOneWidget);
    await tester.ensureVisible(find.text('Create Account'));
    await tester.pump();
    expect(find.text('Create Account').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final size in const [Size(1280, 720), Size(1649, 798), Size(1920, 1080)]) {
    testWidgets('registration fills viewport and scrolls independently at $size', (tester) async {
      await pumpFigmaAuth(
        tester,
        FigmaAuthFormScaffold(
          title: 'Register your company', subtitle: 'Set up your workspace',
          wideContent: true,
          children: [
            const SizedBox(height: 1400),
            TextButton(onPressed: () {}, child: const Text('Cancel onboarding')),
          ],
        ),
        size,
      );
      final viewport = find.byKey(const ValueKey('auth-desktop-viewport'));
      final scroll = find.byKey(const ValueKey('auth-right-panel-scroll'));
      expect(tester.getSize(viewport), size);
      expect(tester.getSize(scroll).width, closeTo(size.width / 2, 0.5));
      final brand = find.text('Find the signal.\nMove forward.');
      final before = tester.getTopLeft(brand);
      await tester.ensureVisible(find.text('Cancel onboarding'));
      await tester.pump();
      expect(find.text('Cancel onboarding').hitTestable(), findsOneWidget);
      expect(tester.getTopLeft(brand), before);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('long onboarding form scrolls in its own right panel', (tester) async {
    await pumpFigmaAuth(
      tester,
      FigmaAuthFormScaffold(
        title: 'Register your company', subtitle: 'Set up your workspace',
        wideContent: true,
        children: [
          const SizedBox(height: 1400),
          TextButton(onPressed: () {}, child: const Text('Cancel onboarding')),
        ],
      ),
      const Size(1440, 1040),
    );
    final brand = find.text('Find the signal.\nMove forward.');
    final before = tester.getTopLeft(brand);
    await tester.ensureVisible(find.text('Cancel onboarding'));
    await tester.pump();
    expect(find.text('Cancel onboarding').hitTestable(), findsOneWidget);
    expect(tester.getTopLeft(brand), before);
    expect(tester.takeException(), isNull);
  });

  testWidgets('account management uses shared glass fields', (tester) async {
    await pumpAuthApp(tester, const AccountManagementScreen());

    expect(find.text('ACCOUNT / PROFILE'), findsOneWidget);
    expect(find.byType(GlassTextField), findsAtLeastNWidgets(2));
    expect(find.byType(GlassPasswordField), findsNWidgets(2));
    expect(find.text('Save profile'), findsOneWidget);
    expect(find.text('Change password'), findsOneWidget);
    expect(find.text('Hold to delete account'), findsOneWidget);
    await tester.ensureVisible(find.text('Hold to delete account'));
    await tester.tap(find.text('Hold to delete account'));
    await tester.pump();
    expect(find.text('Delete account?'), findsNothing);
    expect(tester.takeException(), isNull);
  });

}
