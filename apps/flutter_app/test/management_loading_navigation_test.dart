import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/features/auth/management_account_actions.dart';
import 'package:liquid_glass_widgets/features/auth/management_exit_icon.dart';
import 'package:liquid_glass_widgets/features/auth/management_overview_skeleton.dart';
import 'package:liquid_glass_widgets/features/auth/management_dashboard_card.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:liquid_glass_widgets/theme/flat_glass_settings.dart';

void main() {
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
        tester.getCenter(exit) + const Offset(-2, 0),
      );
      await tester.tap(profile);
      await tester.tap(exit);
      expect([profiles, exits], [1, 1]);
      expect(tester.takeException(), isNull);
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
        tablet: width == 768,
        viewportWidth: width,
        viewportHeight: 900,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: width >= 1280
                ? Padding(
                    padding: const EdgeInsets.only(left: 216, top: 72),
                    child: skeleton,
                  )
                : SingleChildScrollView(child: skeleton),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(ManagementDashboardCard), findsWidgets);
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
