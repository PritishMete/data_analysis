import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/features/analysis/shared_chat.dart';

void main() {
  testWidgets('loads, retries the same request and shows both sources', (
    tester,
  ) async {
    final opened = Completer<Map<String, dynamic>>();
    final sends = <Map<String, dynamic>>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SharedChat(
            call: (body) async {
              if (body['action'] == 'open') return opened.future;
              sends.add(body);
              if (sends.length == 1) throw StateError('offline');
              return {
                'conversation': 'demo',
                'linked': true,
                'messages': [
                  for (final source in ['web', 'telegram'])
                    {
                      'content': 'Hello $source',
                      'source': source,
                      'timestamp': '2026-01-01T00:00:00Z',
                      'role': 'user',
                    },
                ],
              };
            },
          ),
        ),
      ),
    );
    expect(find.text('Loading chat…'), findsOneWidget);
    opened.complete({'conversation': 'demo', 'linked': false, 'messages': []});
    await tester.pumpAndSettle();
    expect(find.textContaining('No messages yet'), findsOneWidget);
    expect(find.text('Telegram disconnected'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Hello web');
    await tester.tap(find.byTooltip('Send shared message'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Request failed'));
    await tester.pumpAndSettle();
    expect(sends.first['request_id'], sends.last['request_id']);
    expect(find.text('Telegram connected'), findsOneWidget);
    expect(find.textContaining('You · Website'), findsOneWidget);
    expect(find.textContaining('You · Telegram'), findsOneWidget);
  });

  testWidgets('link needs a return code and confirmation', (tester) async {
    final ops = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SharedChat(
            call: (body) async {
              ops.add(body['action']);
              return {
                'conversation': 'demo',
                'linked': body['action'] == 'confirm',
                'messages': [],
                if (body['action'] == 'challenge') 'challenge': 'synthetic',
              };
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Link Telegram'));
    await tester.pumpAndSettle();
    expect(find.text('/link synthetic'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'example');
    await tester.tap(find.text('Confirm link'));
    await tester.pumpAndSettle();
    expect(ops, ['open', 'challenge']);
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(find.text('Telegram connected'), findsOneWidget);
  });

  testWidgets(
    'refresh replaces stale Telegram status and hides denied history',
    (tester) async {
      var loads = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SharedChat(
              call: (_) async {
                loads++;
                if (loads == 3) throw StateError('denied');
                return {
                  'conversation': 'demo',
                  'linked': loads == 1,
                  'relink_required': loads == 2,
                  'messages': [],
                };
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Telegram connected'), findsOneWidget);
      await tester.tap(find.byTooltip('Refresh history'));
      await tester.pumpAndSettle();
      expect(find.text('Telegram connected'), findsNothing);
      expect(find.text('Reconnect Telegram'), findsOneWidget);
      await tester.tap(find.byTooltip('Refresh history'));
      await tester.pumpAndSettle();
      expect(find.text('Telegram connected'), findsNothing);
      expect(find.text('Reconnect Telegram'), findsNothing);
    },
  );
}
