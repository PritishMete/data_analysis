import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/features/neural_chat/chat_composer.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

void main() {
  late TextEditingController controller;
  int sends = 0;
  int picks = 0;
  setUp(() {
    sends = picks = 0;
    controller = TextEditingController();
    addTearDown(controller.dispose);
  });
  Future<void> show(
    WidgetTester tester, {
    bool busy = false,
    bool upload = false,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 295,
              child: ChatComposer(
                controller: controller,
                busy: busy,
                replacesSession: true,
                onPickDataset: upload
                    ? () {
                        picks++;
                      }
                    : null,
                onSend: () {
                  sends++;
                  controller.clear();
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('expands, caps height, sends and collapses', (tester) async {
    await show(tester);
    final field = find.byType(GlassTextField);
    void checkGlass() {
      final glass = tester.widget<AdaptiveGlass>(
        find.descendant(of: field, matching: find.byType(AdaptiveGlass)),
      );
      expect(glass.quality, GlassQuality.standard);
      expect(glass.settings.thickness, 14.67);
      expect(glass.settings.fresnelStrength, 0.12);
      expect(glass.settings.edgeAbsorption, 0.0);
    }

    checkGlass();
    final initial = tester.getSize(field).height;
    expect(find.byTooltip('Choose dataset'), findsNothing);
    await tester.enterText(
      find.byType(EditableText),
      List.filled(12, 'message').join('\n'),
    );
    await tester.pumpAndSettle();
    checkGlass();
    expect(tester.getSize(field).height, greaterThan(initial));
    expect(tester.getSize(field).height, lessThanOrEqualTo(160));
    await tester.tap(find.byTooltip('Send message'));
    await tester.pumpAndSettle();
    expect(sends, 1);
    expect(tester.getSize(field).height, initial);
    checkGlass();
  });

  testWidgets('Enter sends once and ignores blank or busy messages', (
    tester,
  ) async {
    await show(tester);
    await tester.enterText(find.byType(EditableText), '   ');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(sends, 0);
    await tester.enterText(find.byType(EditableText), 'hello');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(sends, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(sends, 1);
    await show(tester, busy: true);
    await tester.enterText(find.byType(EditableText), 'draft');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(sends, 1);
    expect(controller.text, 'draft');
  });

  testWidgets('dataset replacement waits for confirmation', (tester) async {
    await show(tester, upload: true);
    await tester.tap(find.byTooltip('Choose dataset'));
    await tester.pumpAndSettle();
    expect(picks, 0);
    await tester.tap(find.text('Choose file'));
    await tester.pumpAndSettle();
    expect(picks, 1);
  });
}
