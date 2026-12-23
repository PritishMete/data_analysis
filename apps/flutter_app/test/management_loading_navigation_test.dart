import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/features/auth/management_account_actions.dart';
import 'package:liquid_glass_widgets/features/auth/management_exit_icon.dart';
import 'package:liquid_glass_widgets/features/auth/management_overview_skeleton.dart';
import 'package:liquid_glass_widgets/features/auth/management_dashboard_card.dart';
import 'package:liquid_glass_widgets/features/auth/management_recent_analyses.dart';
import 'package:liquid_glass_widgets/features/expenses/personal_expenses.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:liquid_glass_widgets/theme/flat_glass_settings.dart';

void main() {
  testWidgets(
    'mobile profile expands to three text actions inside the screen',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var profile = 0, logout = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(12),
              child: Align(
                alignment: Alignment.topRight,
                child: ManagementAccountActions(
                  compact: true,
                  onProfile: () => profile++,
                  onExit: () => logout++,
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.byType(ManagementExitIcon), findsNothing);
      expect(find.byIcon(Icons.account_balance_wallet_outlined), findsNothing);
      expect(
        tester.widget<GlassMenu>(find.byType(GlassMenu)).menuAlignment,
        GlassMenuAlignment.topRight,
      );
      for (final choice in ['Profile', 'Logout']) {
        final trigger = find.byIcon(Icons.account_circle_outlined);
        final center = tester.getCenter(trigger);
        await tester.tap(trigger);
        await tester.pump();
        final panel = find.byWidgetPredicate(
          (widget) =>
              widget is GlassContainer &&
              (widget.width ?? 0) > 48 &&
              (widget.height ?? 0) > 48,
        );
        var sampled = 0;
        for (var frame = 0; frame < 16; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          if (panel.evaluate().isEmpty) continue;
          final rect = tester.getRect(panel);
          expect(rect.center.dy, greaterThan(center.dy));
          expect(rect.top, greaterThanOrEqualTo(center.dy - 24.5));
          sampled++;
        }
        expect(sampled, greaterThan(0));
        await tester.pumpAndSettle();
        final bounds = tester.getRect(panel);
        expect(bounds.width, closeTo(156, 1));
        expect(bounds.height, greaterThan(bounds.width * 1.2));
        expect(bounds.right, closeTo(center.dx + 24, 1));
        for (final title in ['Profile', 'Expenses', 'Logout']) {
          final item = find.text(title);
          expect(item, findsOneWidget);
          expect(tester.getTopLeft(item).dy, greaterThanOrEqualTo(0));
          expect(tester.getBottomRight(item).dx, lessThanOrEqualTo(320));
        }
        await tester.tap(find.text(choice));
        await tester.pumpAndSettle();
      }
      expect(profile, 1);
      expect(logout, 1);
    },
  );

  testWidgets('compact menu tracks drags and commits only the release row', (
    tester,
  ) async {
    final actions = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topRight,
            child: ManagementAccountActions(
              compact: true,
              onProfile: () => actions.add('Profile'),
              onExpenses: () => actions.add('Expenses'),
              onExit: () => actions.add('Logout'),
            ),
          ),
        ),
      ),
    );
    final menu = tester.widget<GlassMenu>(find.byType(GlassMenu));
    expect(menu.enableInteractionGlow, isFalse);
    expect(menu.settings!.glowIntensity, 0);
    expect(menu.settings!.shadowElevation, 0);
    expect(menu.quality, GlassQuality.premium);
    final highlight = find.byKey(const ValueKey('glass-menu-highlight'));
    Offset row(String name) => tester.getCenter(find.text(name));
    const choices = ['Logout', 'Profile', 'Expenses'];
    for (final choice in choices) {
      await tester.tap(find.byIcon(Icons.account_circle_outlined));
      await tester.pumpAndSettle();
      final start = row(choice == 'Profile' ? 'Logout' : 'Profile');
      final end = row(choice);
      final restingCenter = row('Expenses');
      final gesture = await tester.startGesture(
        start,
        kind: choice == 'Profile'
            ? PointerDeviceKind.mouse
            : PointerDeviceKind.touch,
      );
      await tester.pump();
      expect(tester.getCenter(highlight).dy, closeTo(start.dy, 2));
      await gesture.moveTo(end);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      final y = tester.getCenter(highlight).dy;
      expect((y - start.dy) / (end.dy - start.dy), inExclusiveRange(0, 1));
      await tester.pump(const Duration(milliseconds: 500));
      final shift = row('Expenses').dy - restingCenter.dy;
      expect(shift * (end.dy - start.dy).sign, inExclusiveRange(0.1, 12));
      expect(tester.getCenter(highlight).dy, closeTo(row(choice).dy, 2));
      expect(actions, isNot(contains(choice)));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(actions.last, choice);
      expect(find.text(choice), findsNothing);
    }
    await tester.tap(find.byIcon(Icons.account_circle_outlined));
    await tester.pumpAndSettle();
    final drag = await tester.startGesture(row('Profile'));
    await drag.moveTo(row('Logout'));
    await drag.cancel();
    await tester.pumpAndSettle();
    final outside = await tester.startGesture(row('Expenses'));
    await outside.moveTo(row('Logout') - const Offset(180, 0));
    await outside.up();
    await tester.pumpAndSettle();
    expect(actions, choices);
    expect(highlight, findsNothing);
  });

  for (final name in [
    null,
    'TST',
    'VERY LONG WORKSPACE NAME WITH MANY WORDS',
  ]) {
    testWidgets('navbar leaves space before Profile and Exit for $name', (
      tester,
    ) async {
      var profiles = 0;
      var exits = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: name == null ? 112 : 300,
              height: 48,
              child: ManagementAccountActions(
                organization: name,
                onProfile: () => profiles++,
                onExit: () => exits++,
              ),
            ),
          ),
        ),
      );
      final profile = find.byTooltip('Profile');
      final exit = find.byTooltip('Sign out');
      final blue = ManagementExitIcon.colorOf(tester.element(exit));
      expect(
        tester.widget<Icon>(find.byIcon(Icons.account_circle_outlined)).color,
        blue,
      );
      expect(
        tester.widget<ExpensesButton>(find.byType(ExpensesButton)).iconColor,
        blue,
      );
      expect(
        tester.getTopLeft(exit).dx - tester.getTopRight(profile).dx,
        greaterThanOrEqualTo(8),
      );
      if (name != null) {
        expect(
          tester.getTopLeft(find.text(name)).dx -
              tester.getTopRight(find.text('Help')).dx,
          greaterThanOrEqualTo(26),
        );
        expect(
          tester.getTopLeft(profile).dx -
              tester.getTopRight(find.text(name)).dx,
          greaterThanOrEqualTo(16),
        );
      }
      expect(
        tester.getCenter(find.byType(ManagementExitIcon)),
        tester.getCenter(exit) + const Offset(2, 0),
      );
      await tester.tap(profile);
      await tester.tap(exit);
      expect([profiles, exits], [1, 1]);
      expect(tester.takeException(), isNull);
    });
  }

  for (final width in [320.0, 360.0, 432.0, 600.0, 768.0, 1024.0]) {
    testWidgets('Recent analyses stays within both gutters at $width', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(Size(width, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final gutter = width >= 768 ? 32.0 : 16.0;
      for (final card in [
        const ManagementRecentAnalyses.loading(),
        const ManagementRecentAnalyses(rows: []),
        const ManagementRecentAnalyses(
          rows: [
            ('Revenue by region', 'employee_tasks', '2026-12-15'),
            (
              'Long analysis title with multiple words',
              'a_very_long_dataset_name_that_needs_to_wrap',
              '2026-12-16',
            ),
          ],
        ),
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                padding: EdgeInsets.symmetric(horizontal: gutter),
                child: MediaQuery(
                  data: MediaQueryData(textScaler: TextScaler.linear(1.5)),
                  child: card,
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        final rect = tester.getRect(find.byType(ManagementRecentAnalyses));
        expect(rect.left, gutter);
        expect(rect.right, width - gutter);
        expect(find.byType(Scrollable), findsOneWidget);
        final labels = find.byType(Text);
        final count = labels.evaluate().length;
        for (var i = 0; i < count; i++) {
          final bounds = tester.getRect(labels.at(i));
          expect(bounds.left, greaterThanOrEqualTo(rect.left));
          expect(bounds.right, lessThanOrEqualTo(rect.right));
        }
        expect(tester.takeException(), isNull);
      }
    });
  }

  for (final width in [360.0, 768.0, 1366.0]) {
    testWidgets('overview skeleton uses dashboard glass at $width', (
      tester,
    ) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 900);
      final skeleton = ManagementOverviewSkeleton(
        desktop: width >= 1280,
        viewportWidth: width,
        viewportHeight: 900,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: width >= 1280
                ? Padding(
                    padding: const EdgeInsets.only(top: 72),
                    child: skeleton,
                  )
                : SingleChildScrollView(child: skeleton),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(ManagementDashboardCard), findsWidgets);
      if (width < 1280) {
        expect(
          tester.getSize(find.byType(ManagementRecentAnalyses)).width,
          width,
        );
        expect(
          tester
              .widgetList<Scrollable>(find.byType(Scrollable))
              .any(
                (w) => axisDirectionToAxis(w.axisDirection) == Axis.horizontal,
              ),
          isFalse,
        );
      }
      final glass = tester.widgetList<AdaptiveGlass>(
        find.byType(AdaptiveGlass),
      );
      expect(glass, isNotEmpty);
      for (final panel in glass) {
        expect(panel.settings, flatGlassSettings);
      }
      expect(tester.takeException(), isNull);
    });
  }
}
