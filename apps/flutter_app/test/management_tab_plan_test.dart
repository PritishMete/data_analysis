import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/features/auth/management_shell.dart';

void main() {
  testWidgets('overview refills free slots without waiting on slow reads', (
    tester,
  ) async {
    final plan = ManagementTabPlan(ManagementSection.values);
    plan.completed.add(ManagementRead.locations);
    final calls = <ManagementRead>[];
    Future<void> fetch(ManagementRead read) async {
      calls.add(read);
      await Future<void>.delayed(
        Duration(milliseconds: read == ManagementRead.people ? 500 : 100),
      );
    }

    Future<void> load() async {
      while (!plan.ready(ManagementSection.overview)) {
        await plan.advance(ManagementSection.overview, fetch);
      }
    }

    final result = load();
    expect(calls.length, 3);
    await tester.pump(const Duration(milliseconds: 100));
    expect(calls.length, 5);
    await tester.pump(const Duration(milliseconds: 100));
    expect(plan.ready(ManagementSection.audit), isTrue);
    expect(plan.ready(ManagementSection.overview), isFalse);
    await tester.pump(const Duration(milliseconds: 300));
    await result;
    expect(calls.toSet().length, 5);
  });

  test('slow catalog does not block tabs with completed reads', () async {
    final plan = ManagementTabPlan(ManagementSection.values);
    plan.completed.addAll([
      ManagementRead.locations,
      ManagementRead.sections,
      ManagementRead.people,
    ]);
    final requests = <ManagementRead, Completer<void>>{};
    Future<void> fetch(ManagementRead read) {
      expect(requests.containsKey(read), isFalse);
      return (requests[read] = Completer<void>()).future;
    }

    final first = plan.advance(ManagementSection.overview, fetch);
    requests[ManagementRead.activity]!.complete();
    await first;
    expect(plan.ready(ManagementSection.invitations), isTrue);
    expect(plan.ready(ManagementSection.overview), isFalse);
    final second = plan.advance(ManagementSection.people, fetch);
    requests[ManagementRead.assignments]!.complete();
    await second;
    expect(plan.ready(ManagementSection.people), isTrue);
    final last = plan.advance(ManagementSection.overview, fetch);
    requests[ManagementRead.catalog]!.complete();
    await last;
    expect(plan.hasWork(ManagementSection.overview), isFalse);
  });

  test('background failures do not stop unrelated tabs', () {
    final plan = ManagementTabPlan(ManagementSection.values);
    plan.failed.add(ManagementRead.assignments);
    expect(plan.blocked(ManagementSection.overview), isTrue);
    expect(plan.next(ManagementSection.overview), [ManagementRead.activity]);
    plan.completed.add(ManagementRead.activity);
    expect(plan.ready(ManagementSection.audit), isTrue);
    expect(
      plan.next(ManagementSection.audit),
      isNot(contains(ManagementRead.assignments)),
    );
  });

  test('invitations first excludes unrelated assignments and catalog', () {
    final plan = ManagementTabPlan(ManagementSection.values);
    plan.completed.add(ManagementRead.locations);
    final first = plan.next(ManagementSection.invitations);
    expect(
      first,
      unorderedEquals([
        ManagementRead.activity,
        ManagementRead.people,
        ManagementRead.sections,
      ]),
    );
    plan.completed.addAll(first);
    expect(plan.ready(ManagementSection.invitations), isTrue);
    expect(plan.ready(ManagementSection.audit), isTrue);
    expect(plan.ready(ManagementSection.overview), isFalse);
    expect(plan.next(ManagementSection.organization), [
      ManagementRead.assignments,
    ]);
  });

  test('skip inaccessible tabs and do not fetch shared resources twice', () {
    final plan = ManagementTabPlan([
      ManagementSection.audit,
      ManagementSection.invitations,
    ]);
    expect(plan.next(ManagementSection.overview), [ManagementRead.activity]);
    plan.completed.add(ManagementRead.activity);
    final next = plan.next(ManagementSection.invitations);
    expect(next, isNot(contains(ManagementRead.activity)));
    plan.completed.addAll(next);
    expect(plan.next(ManagementSection.invitations), isEmpty);
  });

  test('every initial destination reaches a fully warm state', () {
    for (final tab in ManagementSection.values) {
      final plan = ManagementTabPlan(ManagementSection.values);
      expect(plan.ready(tab), tab == ManagementSection.dataAccess);
      for (var i = 0; i < ManagementRead.values.length; i++) {
        final batch = plan.next(tab);
        if (batch.isEmpty) break;
        expect(batch.length, lessThanOrEqualTo(3));
        expect(batch.toSet().intersection(plan.completed), isEmpty);
        plan.completed.addAll(batch);
      }
      expect(ManagementSection.values.every(plan.ready), isTrue);
    }
  });
}
