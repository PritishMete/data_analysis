import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/features/neural_chat/chat_message_surface.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

void main() {
  for (final detailed in [false, true]) {
    testWidgets(
      'both senders use flat glass in a scrolling list (detailed: $detailed)',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark(),
            home: Scaffold(
              body: SizedBox(
                width: 300,
                child: ListView(
                  children: [
                    for (final user in [true, false])
                      Align(
                        alignment: user
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: ChatMessageSurface(
                          isUser: user,
                          detailed: detailed,
                          child: Text(
                            user
                                ? 'Hello'
                                : 'An answer that wraps across several lines in a narrow chat window.',
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final surfaces = find.byType(AdaptiveGlass);
        expect(surfaces, findsNWidgets(2));
        for (final glass in tester.widgetList<AdaptiveGlass>(surfaces)) {
          expect(glass.quality, GlassQuality.standard);
          expect(glass.settings.thickness, 14.67);
          expect(glass.settings.fresnelStrength, 0.12);
          expect(glass.settings.edgeAbsorption, 0);
        }
        expect(tester.getSize(surfaces.first).width, lessThan(300));
        expect(
          tester.getSize(surfaces.last).height,
          greaterThan(tester.getSize(surfaces.first).height),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
}
