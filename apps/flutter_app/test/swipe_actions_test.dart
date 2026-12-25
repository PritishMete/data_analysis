import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/features/auth/swipe_actions.dart';

void main() {
  testWidgets('only a completed horizontal swipe acts, delete requires hold', (
    tester,
  ) async {
    var edits = 0;
    var deleted = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              Builder(
                builder: (context) => SwipeActions(
                  right: 'Edit',
                  left: 'Delete…',
                  onRight: () => edits++,
                  onLeft: () async {
                    deleted = await holdConfirmation(
                      context,
                      'Delete entry?',
                      'Hold to delete',
                    );
                  },
                  child: const SizedBox(
                    height: 100,
                    child: Center(child: Text('Entry')),
                  ),
                ),
              ),
              const SizedBox(height: 1600),
            ],
          ),
        ),
      ),
    );
    final entry = find.text('Entry');
    await tester.drag(entry, const Offset(45, 0));
    await tester.pumpAndSettle();
    expect(edits, 0);
    final drag = await tester.startGesture(tester.getCenter(entry));
    await drag.moveBy(const Offset(150, 0));
    await tester.pump();
    expect(edits, 0);
    await drag.cancel();
    await tester.pumpAndSettle();
    expect(edits, 0);
    await tester.drag(entry, const Offset(140, 0));
    await tester.pumpAndSettle();
    expect(edits, 1);
    await tester.drag(entry, const Offset(-140, 0));
    await tester.pumpAndSettle();
    final hold = find.text('Hold to delete');
    await tester.tap(hold);
    await tester.pumpAndSettle();
    expect(deleted, isFalse);
    final press = await tester.startGesture(tester.getCenter(hold));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1300));
    await press.up();
    await tester.pumpAndSettle();
    expect(deleted, isTrue);
    await tester.drag(entry, const Offset(5, -200));
    await tester.pumpAndSettle();
    expect(
      tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .pixels,
      greaterThan(0),
    );
    expect(edits, 1);
  });
}
