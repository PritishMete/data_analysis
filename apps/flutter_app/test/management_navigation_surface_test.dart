import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/features/auth/management_navigation_surface.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

void main() {
  testWidgets('drawer gently scales, dims and blurs only the page behind it', (
    tester,
  ) async {
    final key = GlobalKey();
    Widget app({bool mobile = true}) => MaterialApp(
      home: ManagementDrawerScaffold(
        drawer: mobile
            ? const Drawer(width: 216, child: Text('Navigation'))
            : null,
        body: SizedBox.expand(key: key, child: const Text('Workspace')),
      ),
    );
    ImageFiltered filter() => tester.widget<ImageFiltered>(
      find.ancestor(of: find.byKey(key), matching: find.byType(ImageFiltered)),
    );
    double pageScale() {
      final page = find.byKey(key);
      final width = tester.getTopRight(page).dx - tester.getTopLeft(page).dx;
      return width / tester.getSize(page).width;
    }

    await tester.pumpWidget(app());
    final center = tester.getCenter(find.byKey(key));
    expect(filter().enabled, isFalse);
    expect(pageScale(), 1);
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold)).drawerScrimColor!.a,
      closeTo(.18, .001),
    );
    Scaffold.of(key.currentContext!).openDrawer();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 110));
    expect(pageScale(), inExclusiveRange(.98, 1));
    await tester.pumpAndSettle();
    expect(pageScale(), closeTo(.98, .0001));
    expect(tester.getCenter(find.byKey(key)), center);
    expect(tester.getTopRight(find.byType(Drawer)).dx, 216);
    expect(filter().enabled, isTrue);
    expect(
      find.ancestor(
        of: find.text('Navigation'),
        matching: find.byType(ImageFiltered),
      ),
      findsNothing,
    );
    await tester.tapAt(const Offset(300, 250));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 110));
    expect(pageScale(), inExclusiveRange(.98, 1));
    await tester.pumpAndSettle();
    expect(filter().enabled, isFalse);
    expect(pageScale(), 1);
    Scaffold.of(key.currentContext!).openDrawer();
    await tester.pumpAndSettle();
    await tester.pumpWidget(app(mobile: false));
    await tester.pumpAndSettle();
    expect(filter().enabled, isFalse);
    expect(pageScale(), 1);
    expect(tester.takeException(), isNull);
  });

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
        expect((glass.shape as LiquidRoundedRectangle).borderRadius, 0);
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
