import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/features/expenses/ledger.dart';
import 'package:liquid_glass_widgets/features/expenses/personal_expenses.dart';

void main() {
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

  for (final (width, digits) in [(360.0, 9), (1200.0, 9), (360.0, 8)]) {
    testWidgets(
      'Unlock with $digits digits, save, refresh and lock at $width',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 800);
        addTearDown(tester.view.reset);
        final calls = <Fields>[];
        final entries = <Fields>[];
        final validCode = digits == 9 ? '018273645' : '02034569';
        Future<Fields> server(Fields data) async {
          calls.add(data);
          switch (data['action']) {
            case 'request':
              return {'challenge': 'nonce', if (digits == 9) 'digits': 9};
            case 'verify':
              return data['code'] == validCode && data['challenge'] == 'nonce'
                  ? {'grant': 'temporary', 'seconds': 300}
                  : {'error': 'invalid_code'};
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
        await tap(find.text('Save entry'));
        expect(find.text('Lunch'), findsOneWidget);
        expect(entries.single['paise'], 1250);
        await tap(find.byTooltip('Refresh month'));
        await tap(find.byTooltip('Lock now'));
        expect(find.text('Lunch'), findsNothing);
        expect(calls.last['action'], 'lock');
        expect(find.text('Email me a code'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
