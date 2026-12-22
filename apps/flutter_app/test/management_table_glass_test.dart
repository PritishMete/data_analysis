import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/features/auth/management_control_glass.dart';
import 'package:liquid_glass_widgets/features/auth/management_dashboard_card.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

void main() {
  testWidgets('flat glass keeps tables scrollable and list rows selectable', (
    tester,
  ) async {
    var selected = false;
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 300,
            child: ListView(
              children: [
                SingleChildScrollView(
                  controller: scroll,
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    columns: const [DataColumn(label: Text('Dataset'))],
                    rows: const [
                      DataRow(
                        cells: [
                          DataCell(SizedBox(width: 600, child: Text('Sales'))),
                        ],
                      ),
                    ],
                  ),
                ).withManagementGlass(radius: 10),
                ManagementDashboardCard(
                  child: ListTile(
                    title: const Text('Open dataset'),
                    onTap: () => selected = true,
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
    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(-160, 0),
    );
    await tester.pumpAndSettle();
    expect(scroll.offset, greaterThan(0));
    await tester.tap(find.text('Open dataset'));
    expect(selected, isTrue);
    expect(tester.takeException(), isNull);
  });
}
