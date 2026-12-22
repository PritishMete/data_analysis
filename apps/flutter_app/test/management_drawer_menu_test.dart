import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/features/auth/management_drawer_menu.dart';

void main() {
  final selected = <int>[];
  final highlight = find.byKey(const ValueKey('drawer-highlight'));
  setUp(selected.clear);
  Widget app({double height = 600}) => MaterialApp(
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
                    active: i == 0,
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
        expect(tester.getCenter(highlight).dy, 80);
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
      expect(highlight, findsNothing);
      await tester.tap(find.text('Row 1'));
      await tester.pumpAndSettle();
      expect(selected, [1]);
    },
  );

  testWidgets(
    'short menus scroll without selecting and support hold then slide',
    (tester) async {
      await tester.pumpWidget(app(height: 160));
      await tester.dragFrom(const Offset(70, 136), const Offset(0, -112));
      await tester.pumpAndSettle();
      expect(selected, isEmpty);
      final last = tester.getCenter(find.text('Row 4'));
      expect(last.dy, lessThan(160));
      final gesture = await tester.startGesture(Offset(70, last.dy - 112));
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveTo(last);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(selected, [4]);
    },
  );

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
