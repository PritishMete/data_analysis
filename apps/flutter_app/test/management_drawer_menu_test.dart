import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' show GlassGlow;
import 'package:liquid_glass_widgets/features/auth/management_drawer_menu.dart';

void main() {
  final selected = <int>[];
  final highlight = find.byKey(const ValueKey('drawer-highlight'));
  setUp(selected.clear);
  Widget app({double height = 600, int active = 0}) => MaterialApp(
    home: Scaffold(
      body: SizedBox(
        width: 216,
        height: height,
        child: ListView(
          children: [
            ManagementDrawerMenu(
              items: [
                for (var i = 0; i < 5; i++)
                  (
                    label: 'Row $i',
                    active: i == active,
                    onTap: i == 3 ? null : () => selected.add(i),
                  ),
              ],
            ),
          ],
        ),
      ),
    ),
  );

  for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.mouse]) {
    testWidgets(
      'glide tracks each row and selects once on release with $kind',
      (tester) async {
        await tester.pumpWidget(app());
        final gesture = await tester.startGesture(
          const Offset(60, 24),
          kind: kind,
        );
        await tester.pump();
        await gesture.moveTo(const Offset(65, 80));
        await tester.pumpAndSettle();
        expect(find.byType(GlassGlow), findsNothing);
        expect(tester.getCenter(highlight).dy, 80);
        expect(
          (tester.widget<DecoratedBox>(highlight).decoration as BoxDecoration)
              .color,
          const Color(0xFF1C2230),
        );
        for (final label in ['Row 0', 'Row 1']) {
          expect(
            tester.widget<Text>(find.text(label)).style!.color,
            const Color(0xFFA995FF),
          );
        }
        await gesture.moveTo(const Offset(70, 136));
        await tester.pumpAndSettle();
        expect(tester.getCenter(highlight).dy, 136);
        expect(selected, isEmpty);
        await gesture.up();
        await tester.pumpAndSettle();
        expect(selected, [2]);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'disabled rows, outside releases and cancellation do not navigate',
    (tester) async {
      await tester.pumpWidget(app());
      for (final target in [
        const Offset(70, 192),
        const Offset(260, 136),
        const Offset(70, 52),
      ]) {
        final gesture = await tester.startGesture(const Offset(70, 24));
        await gesture.moveTo(target);
        await gesture.up();
        await tester.pumpAndSettle();
        expect(selected, isEmpty);
      }
      final drag = await tester.startGesture(const Offset(70, 24));
      await drag.moveTo(const Offset(70, 136));
      await drag.cancel();
      await tester.pumpAndSettle();
      expect(tester.getCenter(highlight).dy, 24);
      await tester.tap(find.text('Row 1'));
      await tester.pumpAndSettle();
      expect(selected, [1]);
    },
  );

  testWidgets('short menus select immediately on drag and release', (
    tester,
  ) async {
    await tester.pumpWidget(app(height: 160));
    final gesture = await tester.startGesture(const Offset(70, 24));
    await gesture.moveTo(const Offset(70, 136));
    expect(selected, isEmpty);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(selected, [2]);
  });

  testWidgets('dragging at the edge reveals the last tab', (tester) async {
    await tester.pumpWidget(app(height: 160));
    final gesture = await tester.startGesture(const Offset(70, 24));
    await gesture.moveTo(const Offset(70, 156));
    await tester.pumpAndSettle();
    final last = tester.getCenter(find.text('Row 4'));
    expect(last.dy, lessThan(160));
    expect(selected, isEmpty);
    await gesture.moveTo(last);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(selected, [4]);
  });

  testWidgets('hover glides directly from active to last and back', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(300, 100));
    addTearDown(mouse.removePointer);
    expect(tester.getCenter(highlight).dy, 24);
    await mouse.moveTo(const Offset(70, 248));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    final forward = tester.getCenter(highlight).dy - 24;
    expect(forward, inExclusiveRange(0, 224));
    await tester.pumpAndSettle();
    expect(tester.getCenter(highlight).dy, 248);
    await mouse.moveTo(const Offset(212, 248));
    await tester.pumpAndSettle();
    expect(tester.getCenter(highlight).dy, 248);
    await mouse.moveTo(const Offset(217, 248));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(248 - tester.getCenter(highlight).dy, closeTo(forward, .01));
    await tester.pumpAndSettle();
    expect(tester.getCenter(highlight).dy, 24);
    expect(selected, isEmpty);
  });

  testWidgets('leaving mid-animation returns to the current selected tab', (
    tester,
  ) async {
    await tester.pumpWidget(app(active: 2));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(300, 100));
    addTearDown(mouse.removePointer);
    await mouse.moveTo(const Offset(70, 24));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    final from = tester.getCenter(highlight).dy;
    expect(from, inExclusiveRange(24, 136));
    await mouse.moveTo(const Offset(300, 24));
    await tester.pump();
    expect(tester.getCenter(highlight).dy, from);
    await tester.pump(const Duration(milliseconds: 60));
    expect(tester.getCenter(highlight).dy, inExclusiveRange(from, 136));
    await tester.pumpAndSettle();
    expect(tester.getCenter(highlight).dy, 136);
    expect(selected, isEmpty);
  });

  testWidgets(
    'sliding in a real drawer activates only the release target and closes once',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            drawerEnableOpenDragGesture: false,
            body: const Text('Workspace'),
            drawer: Drawer(
              width: 216,
              child: Builder(
                builder: (context) => ListView(
                  children: [
                    ManagementDrawerMenu(
                      items: [
                        for (var i = 0; i < 4; i++)
                          (
                            label: 'Tab $i',
                            active: i == 0,
                            onTap: () {
                              selected.add(i);
                              Navigator.of(context).pop();
                            },
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      final scaffold = Scaffold.of(tester.element(find.text('Workspace')));
      scaffold.openDrawer();
      await tester.pumpAndSettle();
      final drag = await tester.startGesture(
        tester.getCenter(find.text('Tab 0')),
      );
      await drag.moveTo(tester.getCenter(find.text('Tab 2')));
      await tester.pumpAndSettle();
      expect(selected, isEmpty);
      await drag.up();
      await tester.pumpAndSettle();
      expect(selected, [2]);
      expect(scaffold.isDrawerOpen, isFalse);
      expect(find.text('Workspace'), findsOneWidget);
    },
  );
}
