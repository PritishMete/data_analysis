import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/features/expenses/ledger.dart';
import 'package:liquid_glass_widgets/features/expenses/personal_expenses.dart';

void main() {
  test('Imported statement keeps pre-signup dates and transaction order', () {
    final rows = <Fields>[
      for (final i in [2, 0, 1])
        {
          'id': '11111111-1111-8111-8111-11111111111$i',
          'ledger': 'Slice',
          'date': '2026-01-01',
          'paise': [10000, 2500, 10][i],
          'kind': i == 1 ? 'expense' : 'income',
        },
    ];
    final sheet = Ledger.forMonth(
      rows,
      0,
      month: DateTime(2026, 1),
      firstDate: DateTime(2026, 1, 13),
    );
    expect(sheet.statement.map((e) => e['balance']), [10000, 7500, 7510]);
  });

  testWidgets('Only owned topics are listed and new topics can be empty', (
    tester,
  ) async {
    final topics = <String, String>{};
    Future<Fields> server(Fields data) async {
      if (data['action'] == 'request') {
        return {'testing': true, 'grant': 'test', 'seconds': 3600};
      }
      if (data['action'] == 'create_topic') {
        expect(data['ledger'], 'Travel Expense');
        expect(data['grant'], 'test');
        expect(data.containsKey('owner_id'), isFalse);
        topics['Travel Expense'] = '/travel';
      }
      return {
        'entries': <Fields>[],
        'budget': 0,
        'topics': {...topics},
        if (data['action'] == 'create_topic')
          'selected_topic': 'Travel Expense',
      };
    }

    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(
      MaterialApp(
        home: PersonalExpensesScreen(
          owner: 'test',
          accountCreatedAt: '2026-12-01',
          onExit: () {},
          call: server,
          now: () => DateTime(2026, 12, 20),
        ),
      ),
    );
    await tap(find.text('Open sheet'));
    for (final label in ['Slice', 'Personal', 'Bank', 'Picnic']) {
      expect(find.text(label, skipOffstage: false), findsNothing);
    }
    await tap(find.text('New topic'));
    await tester.enterText(find.byType(TextField), 'Travel Expense');
    await tap(find.text('Create topic'));
    expect(find.text('Travel Expense'), findsOneWidget);
    expect(find.text('/travel'), findsOneWidget);
    expect(find.text('Add entry'), findsOneWidget);
    await tap(find.byTooltip('Lock now'));
    expect(find.text('Travel Expense', skipOffstage: false), findsNothing);
    expect(find.text('/travel', skipOffstage: false), findsNothing);
  });

  testWidgets('A ledger filters the CSV and new entries follow the selection', (
    tester,
  ) async {
    final rows = <Fields>[
      for (final name in ['Bank', 'Picnic'])
        {
          'ledger': name,
          'date': '2026-12-09',
          'kind': 'expense',
          'description': 'Ticket for $name',
          'category': 'Travel',
          'paise': 500,
          'revision': 1,
          'id': name,
        },
    ];
    final bank = Ledger(rows, 0).forLedger('Bank');
    expect(bank.spent, 500);
    expect(utf8.decode(bank.csv()), contains('Ticket for Bank'));
    expect(utf8.decode(bank.csv()), isNot(contains('Picnic')));
    Future<Fields> server(Fields data) async {
      if (data['action'] == 'request') {
        return {'testing': true, 'grant': 'test', 'seconds': 3600};
      }
      if (data['action'] == 'add') rows.add({...data, 'revision': 1});
      return {
        'budget': 0,
        'entries': rows,
        'balances': {'Bank': -500, 'Picnic': -500},
      };
    }

    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    tester.view.physicalSize = const Size(1100, 1350);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: PersonalExpensesScreen(
          owner: 'test',
          accountCreatedAt: '2026-12-01',
          onExit: () {},
          call: server,
          now: () => DateTime(2026, 12, 20),
        ),
      ),
    );
    await tap(find.text('Open sheet'));
    expect(find.text('Ticket for Picnic'), findsOneWidget);
    await tap(find.text('All ledgers'));
    await tap(find.text('Bank').last);
    expect(find.text('Ticket for Bank'), findsOneWidget);
    expect(find.text('Ticket for Picnic'), findsNothing);
    await tap(find.text('Add entry'));
    for (final (i, value) in ['5', 'Bus', 'Travel', '9'].indexed) {
      await tester.enterText(find.byType(TextFormField).at(i), value);
    }
    await tap(find.text('Save entry'));
    expect(rows.last['description'], 'Bus');
    expect(rows.last['ledger'], 'Bank');
    await tap(find.byTooltip('Lock now'));
  });

  test('First month only includes entries from signup in totals and CSV', () {
    Fields row(String day) => {
      'date': day,
      'kind': 'expense',
      'description': 'Tea',
      'category': 'Food',
      'paise': 500,
    };
    final sheet = Ledger.forMonth(
      [row('2026-12-11'), row('2026-12-12'), row('2027-01-01')],
      10000,
      month: DateTime(2026, 12),
      firstDate: DateTime(2026, 12, 12),
      slicePaise: 15600,
    );
    expect(sheet.rows.single['date'], '2026-12-12');
    expect(sheet.spent, 500);
    expect(sheet.categories.single.value, 500);
    expect(sheet.budget, 10000);
    expect(sheet.slicePaise, 15600);
    final csv = utf8.decode(sheet.csv());
    expect(csv, contains('2026-12-12'));
    expect(csv, isNot(contains('2026-12-11')));
    expect(csv, isNot(contains('2027-01-01')));
  });

  testWidgets('Unknown signup date does not expose an unrestricted calendar', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PersonalExpensesScreen(
          owner: 'a',
          accountCreatedAt: '',
          onExit: () {},
        ),
      ),
    );
    expect(find.textContaining('creation date is unavailable'), findsOneWidget);
    expect(find.text('Open sheet'), findsNothing);
    expect(find.byTooltip('Previous month'), findsNothing);
  });

  testWidgets('January navigation stops on the local December signup day', (
    tester,
  ) async {
    final calls = <Fields>[];
    final saved = <Fields>[];
    Future<Fields> server(Fields data) async {
      calls.add(data);
      switch (data['action']) {
        case 'request':
          return {'challenge': 'test', 'digits': 6};
        case 'verify':
          return {'grant': 'test', 'seconds': 300};
        case 'add':
          saved.add({...data, 'revision': 1});
      }
      return {'budget': 0, 'entries': saved};
    }

    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    final signup = DateTime(2026, 12, 19, 0, 5);
    await tester.pumpWidget(
      MaterialApp(
        home: PersonalExpensesScreen(
          owner: 'a',
          accountCreatedAt: signup.toUtc().toIso8601String(),
          onExit: () {},
          call: server,
          now: () => DateTime(2027, 1, 4),
        ),
      ),
    );
    await tap(find.text('Open sheet'));
    await tester.enterText(find.byType(TextField), '123456');
    await tester.pump();
    await tap(find.text('Unlock sheet'));
    expect(find.text('January 2027'), findsOneWidget);
    await tap(find.byTooltip('Previous month'));
    expect(find.text('Account opened 19 December 2026'), findsOneWidget);
    expect(
      tester
          .widget<IconButton>(
            find.widgetWithIcon(IconButton, Icons.chevron_left),
          )
          .onPressed,
      isNull,
    );
    expect(calls.where((c) => c['action'] == 'list').map((c) => c['month']), [
      '2027-01',
      '2026-12',
    ]);
    await tap(find.text('Add entry'));
    final day = find.byType(TextFormField).last;
    expect(tester.widget<TextFormField>(day).initialValue, '19');
    for (final (i, value) in ['5', 'Tea', 'Food', '18'].indexed) {
      await tester.enterText(find.byType(TextFormField).at(i), value);
    }
    await tap(find.text('Save entry'));
    expect(find.text('Choose day 19 or later.'), findsOneWidget);
    expect(saved, isEmpty);
    await tester.enterText(day, '19');
    await tap(find.text('Save entry'));
    expect(saved.single['date'], '2026-12-19');
    await tap(find.text('Tea'));
    await tester.enterText(day, '1');
    await tap(find.text('Save entry'));
    expect(find.text('Choose day 19 or later.'), findsOneWidget);
    expect(calls.where((c) => c['action'] == 'edit'), isEmpty);
    await tap(find.text('Cancel'));
    await tap(find.byTooltip('Next month'));
    expect(find.text('January 2027'), findsOneWidget);
    expect(find.textContaining('Account opened'), findsNothing);
    await tap(find.text('Add entry'));
    for (final (i, value) in ['5', 'Bus', 'Travel', '1'].indexed) {
      await tester.enterText(find.byType(TextFormField).at(i), value);
    }
    await tap(find.text('Save entry'));
    expect(saved.last['date'], '2027-01-01');
    await tap(find.byTooltip('Lock now'));
  });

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

  testWidgets(
    'An authorized test session opens without a code and ends on time',
    (tester) async {
      var now = DateTime(2026, 12, 22, 11);
      final calls = <Fields>[];
      Future<Fields> server(Fields data) async {
        calls.add(data);
        switch (data['action']) {
          case 'request':
            if (calls.length > 1) {
              return {'challenge': 'normal', 'digits': 8};
            }
            return {
              'grant': 'temporary',
              'testing': true,
              'seconds': 3600,
              'renewable': false,
            };
          case 'list':
            expect(data['grant'], 'temporary');
            return {'entries': <Fields>[], 'budget': 0};
          case 'lock':
            return {'locked': true};
          default:
            fail('Unexpected expense action');
        }
      }

      await tester.pumpWidget(
        MaterialApp(
          home: PersonalExpensesScreen(
            owner: 'a',
            accountCreatedAt: '2026-12-01',
            onExit: () {},
            call: server,
            now: () => now,
          ),
        ),
      );
      expect(calls, isEmpty);
      await tester.tap(find.text('Open sheet'));
      await tester.pumpAndSettle();
      expect(calls.first['accept_session'], isTrue);
      expect(find.textContaining('Testing until'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      now = now.add(const Duration(minutes: 10));
      await tester.pump(const Duration(minutes: 10));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Add entry'), findsOneWidget);
      expect(calls.map((c) => c['action']), ['request', 'list']);
      now = now.add(const Duration(minutes: 50));
      await tester.pump(const Duration(seconds: 15));
      await tester.pumpAndSettle();
      expect(find.textContaining('Testing until'), findsNothing);
      expect(find.text('Add entry'), findsNothing);
      expect(calls.last['action'], 'lock');
      await tester.tap(find.text('Open sheet'));
      await tester.pumpAndSettle();
      expect(find.textContaining('8-digit code'), findsOneWidget);
    },
  );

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
        home: PersonalExpensesScreen(
          owner: 'a',
          accountCreatedAt: '2026-12-01',
          onExit: () {},
          call: server,
        ),
      ),
    );
    for (final digits in [6, 10, 8, 7]) {
      await tester.tap(
        find.text(digits == 6 ? 'Open sheet' : 'Send a new code'),
      );
      await tester.pumpAndSettle();
      expect(attempts.last, {
        'action': 'request',
        'variable_digits': true,
        if (digits == 6) 'accept_session': true,
      });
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
            accountCreatedAt: '2026-12-12',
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
      await tap(find.text('Open sheet'));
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
      expect(find.text('Account opened 12 December 2026'), findsOneWidget);
      expect(
        tester
            .widget<IconButton>(
              find.widgetWithIcon(IconButton, Icons.chevron_left),
            )
            .onPressed,
        isNull,
      );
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
      expect(entries.single['date'], '2026-12-22');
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
      expect(find.text('Open sheet'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
