import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/features/auth/workspace_refresh.dart';

void main() {
  const original = <String, dynamic>{
    'organization': {'organization_id': 'org', 'status': 'active'},
    'actor': {'principal_id': 'p', 'location_id': 'l', 'role_id': 'manager'},
    'ui_policy': {
      'sections': ['overview', 'people'],
    },
  };

  test('only keep existing data for the same verified access', () {
    expect(
      sameManagementAccess(original, {
        ...original,
        'summary': {'total_people': 7},
      }),
      isTrue,
    );
    for (final change in [
      {
        'organization': {'organization_id': 'o2'},
      },
      {
        'actor': {
          'principal_id': 'q',
          'location_id': 'l',
          'role_id': 'manager',
        },
      },
      {
        'actor': {
          'principal_id': 'p',
          'location_id': 'l2',
          'role_id': 'manager',
        },
      },
      {
        'actor': {
          'principal_id': 'p',
          'location_id': 'l',
          'role_id': 'employee',
        },
      },
      {
        'ui_policy': {
          'sections': ['overview'],
        },
      },
      {'ui_policy': null},
    ]) {
      expect(sameManagementAccess(original, {...original, ...change}), isFalse);
    }
    expect(sameManagementAccess({}, {}), isFalse);
  });
  for (final size in [100.0, 1600.0]) {
    testWidgets('pull refresh leaves content mounted at height $size', (
      tester,
    ) async {
      final done = Completer<void>();
      var calls = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: WorkspaceRefresh(
              onRefresh: () {
                calls++;
                return done.future;
              },
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                child: SizedBox(
                  width: 300,
                  height: size,
                  child: const Text('Current view'),
                ),
              ),
            ),
          ),
        ),
      );
      final element = tester.element(find.text('Current view'));
      await tester.fling(
        find.byType(SingleChildScrollView),
        const Offset(0, 420),
        1100,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(calls, 1);
      expect(tester.element(find.text('Current view')), same(element));
      done.complete();
      await tester.pumpAndSettle();
      expect(tester.element(find.text('Current view')), same(element));
    });
  }
}
