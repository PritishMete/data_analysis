import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/features/auth/management_dashboard_card.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

void main() {
  for (final (width, columns) in [
    (288.0, 1),
    (520.0, 1),
    (704.0, 2),
    (920.0, 3),
  ]) {
    testWidgets('overview keeps all dataset cards inside $width', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(Size(width, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OverviewDatasetGrid(
              count: 3,
              buildCard: (w, i) => ManagementDashboardCard(
                width: w,
                height: 168,
                child: Text('Dataset $i'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final cards = find.byType(ManagementDashboardCard);
      expect(cards, findsNWidgets(3));
      final rects = [for (var i = 0; i < 3; i++) tester.getRect(cards.at(i))];
      expect(
        rects.where((rect) => rect.top == rects.first.top),
        hasLength(columns),
      );
      for (final rect in rects) {
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(width + .001));
        expect(rect.height, 168);
        expect(rects.where((other) => rect.overlaps(other)), hasLength(1));
      }
      expect(tester.takeException(), isNull);
    });
  }

  for (final width in [280.0, 376.0, 1160.0]) {
    testWidgets('dashboard glass preserves dimensions and taps at $width', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(Size(1200, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var tapped = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: Center(
              child: ManagementDashboardCard(
                width: width,
                height: 168,
                accent: width == 280 ? Colors.green : null,
                child: Stack(
                  children: [
                    Positioned(
                      left: 23,
                      top: 19,
                      child: TextButton(
                        onPressed: () => tapped = true,
                        child: const Text('Open'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final finder = find.byType(AdaptiveGlass);
      final glass = tester.widget<AdaptiveGlass>(finder);
      expect(tester.getSize(finder), Size(width, 168));
      expect(glass.quality, GlassQuality.standard);
      expect(glass.settings.fresnelStrength, 0.12);
      expect(glass.settings.thickness, 14.67);
      expect(glass.settings.edgeAbsorption, 0.0);
      await tester.tap(find.text('Open'));
      expect(tapped, isTrue);
      expect(tester.takeException(), isNull);
    });
  }
}
