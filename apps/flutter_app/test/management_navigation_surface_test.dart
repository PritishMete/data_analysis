import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/features/auth/management_navigation_surface.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

void main() {
  for (final size in const [
    Size(216, 560),
    Size(72, 560),
    Size(360, 72),
    Size(720, 72),
  ]) {
    testWidgets('navigation keeps glass settings, bounds and taps at $size', (
      tester,
    ) async {
      var tapped = false;
      final control = Center(
        child: IconButton(
          onPressed: () => tapped = true,
          icon: const Icon(Icons.menu),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: size.width,
                height: size.height == 72 ? null : size.height,
                child: size.height == 72
                    ? ManagementNavigationSurface(height: 72, child: control)
                    : ManagementSidePanel(child: control),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final finder = find.byType(AdaptiveGlass);
      final glass = tester.widget<AdaptiveGlass>(finder);
      expect(tester.getSize(finder), size);
      if (size.height == 72) {
        expect((glass.shape as LiquidRoundedRectangle).borderRadius, 0);
        expect(glass.quality, GlassQuality.standard);
        expect(glass.settings.thickness, 14.67);
        expect(glass.settings.fresnelStrength, 0.12);
        expect(glass.settings.edgeAbsorption, 0.0);
      } else {
        expect(find.byType(GlassContainer), findsOneWidget);
        expect((glass.shape as LiquidRoundedSuperellipse).borderRadius, 12);
        expect(glass.useOwnLayer, isTrue);
        expect(glass.quality, GlassQuality.premium);
        expect(glass.settings.thickness, 28);
        expect(glass.settings.blur, 3);
        expect(glass.settings.lightIntensity, .9);
        expect(glass.settings.ambientStrength, .22);
        expect(glass.settings.refractiveIndex, 1.25);
        expect(glass.settings.saturation, 1.2);
        expect(glass.settings.chromaticAberration, .02);
        expect(glass.settings.glassColor.a, closeTo(.12, .001));
      }
      await tester.tap(find.byIcon(Icons.menu));
      expect(tapped, isTrue);
      expect(tester.takeException(), isNull);
    });
  }
}
