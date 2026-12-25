import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/features/auth/management_navigation_surface.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

void main() {
  for (final width in [390.0, 1280.0]) {
    testWidgets(
      'background dataset preload preserves the visible workspace at $width',
      (tester) async {
        await tester.binding.setSurfaceSize(Size(width, 720));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        const visible = ValueKey('visible-workspace');
        for (final preload in [false, true, false]) {
          await tester.pumpWidget(
            MaterialApp(
              home: ManagementDrawerScaffold(
                body: Stack(
                  children: [
                    const Positioned.fill(child: SizedBox(key: visible)),
                    if (preload) const Offstage(child: SizedBox.shrink()),
                  ],
                ),
              ),
            ),
          );
          expect(tester.getSize(find.byKey(visible)), Size(width, 720));
        }
      },
    );
  }

  testWidgets('drawer gently scales, dims and blurs only the page behind it', (
    tester,
  ) async {
    final key = GlobalKey();
    Widget app({bool mobile = true}) => MaterialApp(
      home: ManagementDrawerScaffold(
        drawer: mobile
            ? const Drawer(width: 216, child: Text('Navigation'))
            : null,
        body: ColoredBox(
          key: const ValueKey('background'),
          color: const Color(0xFF151922),
          child: ManagementPageContent(
            child: SizedBox.expand(key: key, child: const Text('Workspace')),
          ),
        ),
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
    final anchor = tester.getTopLeft(find.byKey(key)).dy;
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
    expect(
      tester.getRect(find.byKey(const ValueKey('background'))),
      tester.getRect(find.byType(Scaffold)),
    );
    expect(tester.getTopLeft(find.byKey(key)).dy, anchor);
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

  testWidgets(
    'long pages keep the visible top fixed throughout drawer motion',
    (tester) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      const marker = ValueKey('visible-row');
      await tester.pumpWidget(
        MaterialApp(
          home: ManagementDrawerScaffold(
            drawer: const Drawer(width: 216),
            body: SingleChildScrollView(
              controller: scroll,
              child: const ManagementPageContent(
                child: Column(
                  children: [
                    SizedBox(height: 1200),
                    SizedBox(key: marker, height: 48, width: 200),
                    SizedBox(height: 3000),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      scroll.jumpTo(1200);
      await tester.pumpAndSettle();
      final row = find.byKey(marker);
      final anchor = tester.getTopLeft(row);
      expect(anchor.dy, 0);
      final scaffold = Scaffold.of(tester.element(row));
      for (final toggle in [scaffold.openDrawer, scaffold.closeDrawer]) {
        toggle();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 110));
        expect(tester.getTopLeft(row).dy, closeTo(anchor.dy, .001));
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(row).dy, closeTo(anchor.dy, .001));
        expect(scroll.offset, 1200);
      }
    },
  );

  for (final width in [360.0, 768.0, 1440.0, 1920.0]) {
    testWidgets('only hamburger opens navigation at $width', (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 800);
      await tester.pumpWidget(
        const MaterialApp(
          home: ManagementDrawerScaffold(
            drawer: Drawer(width: 216, child: Text('Navigation')),
            body: Column(
              children: [
                ManagementNavigationSurface(
                  height: 72,
                  child: Row(children: [ManagementMenuButton()]),
                ),
              ],
            ),
          ),
        ),
      );
      final bar = find.byType(ManagementNavigationSurface);
      expect(tester.getRect(bar), Rect.fromLTWH(0, 0, width, 72));
      expect(find.text('Navigation'), findsNothing);
      await tester.dragFrom(const Offset(1, 350), const Offset(290, 0));
      await tester.pumpAndSettle();
      expect(find.text('Navigation'), findsNothing);
      await tester.tap(find.byTooltip('Open navigation'));
      await tester.pumpAndSettle();
      expect(find.text('Navigation'), findsOneWidget);
      expect(tester.getRect(bar), Rect.fromLTWH(0, 0, width, 72));
      await tester.tapAt(Offset(width - 10, 250));
      await tester.pumpAndSettle();
      expect(find.text('Navigation'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('mouse opens on hover and leaves across the final drawer edge', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: ManagementDrawerScaffold(
          drawer: Drawer(width: 216, child: Text('Navigation')),
          body: Align(
            alignment: Alignment.topLeft,
            child: ManagementMenuButton(),
          ),
        ),
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(600, 300));
    addTearDown(mouse.removePointer);
    final trigger = tester.getCenter(find.byType(ManagementMenuButton));
    await mouse.moveTo(trigger);
    await tester.pump();
    await mouse.moveTo(const Offset(200, 200));
    await tester.pumpAndSettle();
    expect(find.text('Navigation'), findsOneWidget);
    await mouse.moveTo(const Offset(215, 450));
    await tester.pumpAndSettle();
    expect(find.text('Navigation'), findsOneWidget);
    await mouse.moveTo(const Offset(217, 450));
    await tester.pumpAndSettle();
    expect(find.text('Navigation'), findsNothing);
    await mouse.moveTo(trigger);
    await tester.pump();
    await mouse.moveTo(const Offset(600, 200));
    await tester.pumpAndSettle();
    expect(find.text('Navigation'), findsNothing);
  });

  testWidgets(
    'edge hover reuses the preloaded drawer without a visible first frame',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: ManagementDrawerScaffold(
            drawer: Drawer(width: 216, child: Text('Navigation')),
            body: SizedBox.expand(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Navigation'), findsNothing);
      final prepared = tester.element(
        find.text('Navigation', skipOffstage: false),
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(300, 300));
      addTearDown(mouse.removePointer);
      await mouse.moveTo(const Offset(4, 400));
      await tester.pumpAndSettle();
      expect(find.text('Navigation'), findsNothing);
      await mouse.moveTo(const Offset(0, 400));
      await tester.pumpAndSettle();
      expect(tester.element(find.text('Navigation')), same(prepared));
      await mouse.moveTo(const Offset(300, 400));
      await tester.pumpAndSettle();
      expect(find.text('Navigation'), findsNothing);
      await mouse.moveTo(const Offset(1, 550));
      await tester.pumpAndSettle();
      expect(find.text('Navigation'), findsOneWidget);
    },
  );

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
