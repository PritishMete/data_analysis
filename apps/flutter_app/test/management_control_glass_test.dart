import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/features/auth/management_control_glass.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

void main() {
  testWidgets('glass controls suppress the inner Material outlines', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              OutlinedButton(
                onPressed: () {},
                child: const Text('Refresh'),
              ).withManagementGlass(),
              const TextField().withManagementGlass(),
            ],
          ),
        ),
      ),
    );
    final button = tester.element(find.byType(OutlinedButton));
    expect(
      OutlinedButtonTheme.of(button).style!.side!.resolve({}),
      BorderSide.none,
    );
    final field = tester.element(find.byType(TextField));
    expect(InputDecorationTheme.of(field).border, InputBorder.none);
  });

  testWidgets('management glass leaves typing, selecting and tapping intact', (
    tester,
  ) async {
    String query = '';
    int? selected;
    int taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 280,
              child: Column(
                children: [
                  TextField(
                    onChanged: (value) => query = value,
                  ).withManagementGlass(),
                  DropdownButtonFormField<int>(
                    items: const [
                      DropdownMenuItem(value: 1, child: Text('People')),
                    ],
                    onChanged: (value) => selected = value,
                  ).withManagementGlass(),
                  FilledButton(
                    onPressed: () => taps++,
                    child: const Text('Apply'),
                  ).withManagementGlass(),
                  const TextButton(
                    onPressed: null,
                    child: Text('Disabled'),
                  ).withManagementGlass(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AdaptiveGlass), findsNWidgets(4));
    for (final glass in tester.widgetList<AdaptiveGlass>(
      find.byType(AdaptiveGlass),
    )) {
      expect(glass.settings.thickness, 14.67);
      expect(glass.settings.fresnelStrength, 0.12);
      expect(glass.settings.edgeAbsorption, 0);
      expect(glass.quality, GlassQuality.standard);
    }
    await tester.enterText(find.byType(TextField), 'Test');
    expect(query, 'Test');
    await tester.tap(find.byType(DropdownButton<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('People').last);
    await tester.pumpAndSettle();
    expect(selected, 1);
    await tester.tap(find.text('Apply'));
    expect(taps, 1);
    expect(
      tester.widget<TextButton>(find.byType(TextButton)).onPressed,
      isNull,
    );
    expect(tester.takeException(), isNull);
  });
}
