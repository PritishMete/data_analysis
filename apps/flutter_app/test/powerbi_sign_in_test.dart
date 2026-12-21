import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:liquid_glass_widgets/features/auth/powerbi_gate.dart';
import 'package:liquid_glass_widgets/features/auth/sign_in_screen.dart';

void main() {
  testWidgets('compact report offers only browser sign-in', (tester) async {
    final fetching = GoogleFonts.config.allowRuntimeFetching;
    GoogleFonts.config.allowRuntimeFetching = false;
    addTearDown(() => GoogleFonts.config.allowRuntimeFetching = fetching);
    await tester.binding.setSurfaceSize(const Size(350, 540));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var launches = 0;
    await tester.pumpWidget(
      MaterialApp(home: PowerBiSignIn(onContinue: () => launches++)),
    );
    expect(find.byType(EditableText), findsNothing);
    expect(find.text('Continue with Google'), findsNothing);
    expect(launches, 0);
    await tester.tap(find.text('Continue with browser'));
    expect(launches, 1);
  });

  test('report routes through the visual before the website form', () {
    final source = File(
      'lib/features/auth/sign_in_screen.dart',
    ).readAsStringSync().replaceAll('\r\n', '\n');
    expect(
      source,
      contains('if (powerBiReport) {\n      return PowerBiSignIn'),
    );
    expect(
      source.indexOf('return PowerBiSignIn'),
      lessThan(source.indexOf('return FigmaAuthScaffold')),
    );
    expect(source, contains('openPowerBiBrowser(request);'));
    expect(source, isNot(contains('openSystemBrowser(')));
    final bridge = File(
      'lib/core/auth/powerbi_mode_web.dart',
    ).readAsStringSync();
    expect(bridge, contains(r"postMessage('insightflow:login:$request'"));
  });

  testWidgets('an existing browser session requires confirmation', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: PowerBiApproval(
          request: 'password.01234567-abcd-4123-8abc-0123456789ab.fixture',
          email: 'test@example.org',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('01234567'), findsOneWidget);
    expect(find.text('Connect'), findsOneWidget);
    expect(find.byType(EditableText), findsNothing);
  });
}
