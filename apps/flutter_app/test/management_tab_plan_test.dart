import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/features/auth/management_shell.dart';

void main() {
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
