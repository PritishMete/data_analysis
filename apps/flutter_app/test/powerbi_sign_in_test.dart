import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:liquid_glass_widgets/core/auth/powerbi_pairing.dart';
import 'package:liquid_glass_widgets/features/auth/excel_auth_gate.dart';
import 'package:liquid_glass_widgets/features/auth/figma_auth_widgets.dart';
import 'package:liquid_glass_widgets/features/auth/powerbi_gate.dart';
import 'package:liquid_glass_widgets/features/auth/sign_in_screen.dart';

class FakeApproval extends BrowserApprovalService {
  ReportApprovalFailure? checkError, approvalError;
  int checks = 0, approvals = 0, recoveries = 0;
  bool canRecover = true;
  @override
  Future<void> verify(String email) async {
    checks++;
    if (checkError != null) throw checkError!;
  }

  @override
  Future<void> approve(String request, String email) async {
    approvals++;
    if (approvalError != null) throw approvalError!;
  }

  @override
  bool recover(String request) {
    recoveries++;
    return canRecover;
  }
}

Widget page(FakeApproval service) => MaterialApp(
  home: PowerBiApproval(
    request: 'password.01234567-abcd-4123-8abc-0123456789ab.fixture',
    email: 'test@example.org',
    service: service,
  ),
);

void main() {
  setUp(() {
    final fetching = GoogleFonts.config.allowRuntimeFetching;
    GoogleFonts.config.allowRuntimeFetching = false;
    addTearDown(() => GoogleFonts.config.allowRuntimeFetching = fetching);
  });
  testWidgets('compact report offers only browser sign-in', (tester) async {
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

  testWidgets('a missing browser request cannot offer a manual code', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: MissingBrowserConnection()),
    );
    await tester.pumpAndSettle();
    expect(find.text('Start a new connection'), findsOneWidget);
    expect(find.byType(EditableText), findsNothing);
    expect(find.byType(FilledButton), findsNothing);
    final gate = File('lib/features/auth/auth_gate.dart').readAsStringSync();
    expect(
      gate.indexOf('return const MissingBrowserConnection()'),
      inInclusiveRange(0, gate.indexOf('return StreamBuilder<AuthState>')),
    );
    expect(gate, isNot(contains('PowerBiGate(')));
    final auth = File('lib/features/auth/powerbi_gate.dart').readAsStringSync();
    expect(auth, isNot(contains('.issue(')));
    expect(auth, isNot(contains('.redeem(')));
    final mode = File('lib/core/auth/powerbi_mode_web.dart').readAsStringSync();
    expect(mode, contains('?excel=connect#report='));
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
    final service = FakeApproval();
    await tester.pumpWidget(page(service));
    await tester.pumpAndSettle();
    expect(service.checks, 1);
    expect(service.approvals, 0);
    expect(find.byType(FigmaAuthScaffold), findsOneWidget);
    expect(find.text('01234567'), findsOneWidget);
    expect(find.text('Connect'), findsOneWidget);
    expect(find.byType(EditableText), findsNothing);
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();
    expect(service.approvals, 1);
    expect(find.text('Connection approved'), findsOneWidget);
  });

  for (final before in [true, false]) {
    testWidgets('rejected session reopens sign-in once, preflight = $before', (
      tester,
    ) async {
      final service = FakeApproval();
      if (before) {
        service.checkError = ReportApprovalFailure.sessionRejected;
      } else {
        service.approvalError = ReportApprovalFailure.sessionRejected;
      }
      await tester.pumpWidget(page(service));
      await tester.pump();
      if (!before) {
        await tester.tap(find.text('Connect'));
        await tester.pump();
      }
      expect(service.approvals, before ? 0 : 1);
      expect(service.recoveries, 1);
      expect(find.text('Connect'), findsNothing);
      expect(find.textContaining('Sign in again'), findsOneWidget);
    });
  }

  testWidgets(
    'a rejected fresh session stops with a restart action in the host',
    (tester) async {
      final service = FakeApproval()
        ..checkError = ReportApprovalFailure.sessionRejected
        ..canRecover = false;
      await tester.pumpWidget(page(service));
      await tester.pumpAndSettle();
      expect(service.approvals, 0);
      expect(find.textContaining('Start again'), findsOneWidget);
    },
  );

  testWidgets('transient failures retry only the account check', (
    tester,
  ) async {
    final service = FakeApproval()
      ..checkError = ReportApprovalFailure.unavailable;
    await tester.pumpWidget(page(service));
    await tester.pumpAndSettle();
    service.checkError = null;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(service.checks, 2);
    expect(service.recoveries, 0);
    expect(service.approvals, 0);
    expect(find.text('Connect'), findsOneWidget);
  });

  for (final error in [
    ReportApprovalFailure.busy,
    ReportApprovalFailure.expired,
  ]) {
    testWidgets('$error never starts another login', (tester) async {
      final service = FakeApproval()..approvalError = error;
      await tester.pumpWidget(page(service));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Connect'));
      await tester.pumpAndSettle();
      expect(service.recoveries, 0);
      expect(find.textContaining('Start again'), findsOneWidget);
    });
  }

  testWidgets(
    'Excel uses the website shell and shows a cancellable reference',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(326, 568));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var cancelled = false;
      await tester.pumpWidget(
        MaterialApp(
          home: ExcelAuthStatus(
            title: 'Continue in your browser',
            detail: 'Choose Connect only if the reference matches.',
            busy: true,
            messageIsError: false,
            reference: '01234567',
            onCancel: () => cancelled = true,
          ),
        ),
      );
      expect(find.byType(FigmaAuthScaffold), findsOneWidget);
      expect(find.byType(EditableText), findsNothing);
      expect(find.text('01234567'), findsOneWidget);
      await tester.ensureVisible(find.text('Cancel'));
      await tester.tap(find.text('Cancel'));
      expect(cancelled, isTrue);
      expect(tester.takeException(), isNull);
    },
  );
}
