import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/features/expenses/ledger.dart';
import 'package:liquid_glass_widgets/features/expenses/personal_expenses.dart';

void main() {
  test('Slice opening and transfers do not inflate income or spending', () {
    final sheet = Ledger(
      [
        {'kind': 'income', 'category': 'Slice / Opening', 'paise': 65000},
        {'kind': 'income', 'category': 'Slice / Transfer', 'paise': 15000},
        {'kind': 'expense', 'category': 'Slice / Transfer', 'paise': 500},
        {'kind': 'expense', 'category': 'Slice / Spending', 'paise': 3300},
        {'kind': 'income', 'category': 'Slice / Income', 'paise': 2407},
      ],
      0,
      slicePaise: 78607,
    );
    expect(sheet.income, 2407);
    expect(sheet.spent, 3300);
    expect(sheet.transfersIn, 15000);
    expect(sheet.transfersOut, 500);
    expect(sheet.categories.single.value, 3300);
    expect(rupees(sheet.slicePaise!), '₹786.07');
  });

  test('INR arithmetic, categories and safe CSV', () {
    expect(parsePaise('10.9'), 1090);
    expect(parsePaise('90.05'), 9005);
    expect(parsePaise('0.009'), isNull);
    expect(parsePaise('1e6'), isNull);
    expect(rupees(-123456789), '-₹12,34,567.89');
    final sheet = Ledger([
      for (final n in [112, 99])
        {
          'date': '2026-12-01',
          'kind': 'expense',
          'description': '=1+1',
          'category': 'Food',
          'paise': n,
        },
      {
        'date': '2026-12-02',
        'kind': 'income',
        'description': 'Pay, "net"',
        'category': 'Salary',
        'paise': 9005,
      },
    ], 600);
    expect(sheet.income - sheet.spent, 8794);
    expect(sheet.categories.single.value, 211);
    final text = utf8.decode(sheet.csv());
    expect(text, contains("\"'=1+1\""));
    expect(text, contains('"Pay, ""net"""'));
  });

  testWidgets('Resend updates the counter and clears the previous code', (
    tester,
  ) async {
    final lengths = <Object?>[6, 10, 8, 7];
    final attempts = <Fields>[];
    Future<Fields> server(Fields data) async {
      attempts.add(data);
      return {
        'challenge': 'challenge-${attempts.length}',
        'digits': lengths.removeAt(0),
      };
    }

    await tester.pumpWidget(
      MaterialApp(
        home: PersonalExpensesScreen(owner: 'a', onExit: () {}, call: server),
      ),
    );
    for (final digits in [6, 10, 8, 7]) {
      await tester.tap(
        find.text(digits == 6 ? 'Email me a code' : 'Send a new code'),
      );
      await tester.pumpAndSettle();
      expect(attempts.last, {'action': 'request', 'variable_digits': true});
      if (digits == 7) {
        expect(find.byType(TextField), findsNothing);
        expect(find.textContaining('unsupported'), findsOneWidget);
        break;
      }
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller!.text, isEmpty);
      expect(field.maxLength, digits);
      expect(find.textContaining('$digits-digit code'), findsOneWidget);
      final tooLong = '01234567890'.substring(0, digits + 1);
      await tester.enterText(find.byType(TextField), tooLong);
      await tester.pump();
      expect(field.controller!.text, tooLong);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Unlock sheet'),
            )
            .onPressed,
        isNull,
      );
    }
    expect(attempts, hasLength(4));
  });

  for (final (width, digits) in [
    (360.0, 6),
    (1200.0, 8),
    (360.0, 10),
    (1200.0, 10),
    (360.0, 9),
    (1200.0, 9),
    (360.0, 8),
  ]) {
    testWidgets('Unlock with $digits digits, save, refresh and lock at $width', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 800);
      addTearDown(tester.view.reset);
      final calls = <Fields>[];
      var now = DateTime(2026, 12, 22, 10);
      var allowRenewal = true;
      final entries = <Fields>[];
      final validCode = '0182736459'.substring(0, digits);
      final legacy = digits == 8 && width == 360.0;
      Future<Fields> server(Fields data) async {
        calls.add(data);
        switch (data['action']) {
          case 'request':
            expect(data['variable_digits'], isTrue);
            return {'challenge': 'nonce', if (!legacy) 'digits': digits};
          case 'verify':
            return data['code'] == validCode && data['challenge'] == 'nonce'
                ? {
                    'grant': 'temporary',
                    'seconds': 300,
                    if (!legacy) 'renewable': true,
                  }
                : {'error': 'invalid_code'};
          case 'renew':
            expect(data, {'action': 'renew', 'grant': 'temporary'});
            return allowRenewal ? {'seconds': 300} : {'error': 'locked'};
          case 'lock':
            return {'locked': true};
          case 'add':
            entries.add({...data, 'revision': 1});
        }
        expect(data['grant'], 'temporary');
        return {'entries': entries, 'budget': 0};
      }

      await tester.pumpWidget(
        MaterialApp(
          home: PersonalExpensesScreen(
            owner: 'a',
            onExit: () {},
            call: server,
            now: () => now,
          ),
        ),
      );
      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f);
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      expect(calls, isEmpty);
      await tap(find.text('Email me a code'));
      expect(find.textContaining('$digits-digit code'), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).maxLength,
        digits,
      );
      await tester.enterText(find.byType(TextField), validCode.substring(1));
      await tester.pump();
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Unlock sheet'),
            )
            .onPressed,
        isNull,
      );
      await tester.enterText(find.byType(TextField), '0' * digits);
      await tester.pump();
      await tap(find.text('Unlock sheet'));
      expect(find.textContaining('Incorrect'), findsOneWidget);
      expect(find.text('Add entry'), findsNothing);
      await tester.enterText(find.byType(TextField), validCode);
      await tester.pump();
      await tap(find.text('Unlock sheet'));
      await tap(find.text('Add entry'));
      for (final (i, s) in ['12.50', 'Lunch', 'Food'].indexed) {
        await tester.enterText(find.byType(TextFormField).at(i), s);
      }
      if (!legacy) {
        // Simulate a visible sheet left open for twelve minutes while editing.
        for (var i = 0; i < 4; i++) {
          now = now.add(const Duration(minutes: 3));
          await tester.pump(const Duration(minutes: 3));
          await tester.pump();
        }
        expect(calls.where((c) => c['action'] == 'renew'), hasLength(4));
        expect(calls.where((c) => c['action'] == 'list'), hasLength(1));
        expect(calls.where((c) => c['action'] == 'request'), hasLength(1));
        expect(find.text('Lunch'), findsOneWidget);
      }
      await tap(find.text('Save entry'));
      expect(find.text('Lunch'), findsOneWidget);
      expect(entries.single['paise'], 1250);
      expect(find.text('Transfers in'), findsNothing);
      for (var i = 0; i < 3; i++) {
        entries.add({
          'id': 'transfer-$i',
          'date': entries.first['date'],
          'description': 'Fund transfer',
          'category': 'Slice / Transfer',
          'kind': 'income',
          'paise': 7505,
        });
      }
      await tap(find.byTooltip('Refresh month'));
      expect(find.text('Transfers in'), findsOneWidget);
      expect(find.text('₹225.15'), findsOneWidget);
      expect(find.text('Transfers out'), findsNothing);
      entries.removeWhere((row) => row['category'] == 'Slice / Transfer');
      await tap(find.byTooltip('Refresh month'));
      expect(find.text('Transfers in'), findsNothing);
      if (!legacy && width == 360.0) {
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        now = now.add(const Duration(minutes: 4));
        await tester.pump(const Duration(minutes: 4));
        expect(calls.where((c) => c['action'] == 'renew'), hasLength(4));
        now = now.add(const Duration(minutes: 2));
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();
      } else if (!legacy) {
        allowRenewal = false;
        now = now.add(const Duration(minutes: 3));
        await tester.pump(const Duration(minutes: 3));
        await tester.pumpAndSettle();
      } else {
        await tap(find.byTooltip('Lock now'));
      }
      expect(find.text('Lunch'), findsNothing);
      expect(calls.last['action'], 'lock');
      expect(find.text('Email me a code'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
