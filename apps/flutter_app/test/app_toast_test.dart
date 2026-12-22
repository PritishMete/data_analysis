import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:liquid_glass_widgets/widgets/overlays/app_toast.dart';

void main() {
  testWidgets(
    'Feedback toasts use the four top glass variants and replace each other',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: Text('page'))),
      );
      final context = tester.element(find.text('page'));
      for (final entry in {
        GlassToastType.success: CupertinoIcons.check_mark_circled,
        GlassToastType.error: CupertinoIcons.xmark_circle_fill,
        GlassToastType.info: CupertinoIcons.info_circle_fill,
        GlassToastType.warning: CupertinoIcons.exclamationmark_triangle_fill,
      }.entries) {
        showAppToast(context, entry.key.name, entry.key);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 550));
        final finder = find.byType(GlassToast);
        final toast = tester.widget<GlassToast>(finder);
        expect(toast.type, entry.key);
        expect(toast.position, GlassToastPosition.top);
        expect(find.byIcon(entry.value), findsOneWidget);
        expect(find.byType(AdaptiveGlass), findsOneWidget);
        expect(tester.getSize(finder).width, lessThanOrEqualTo(400));
        expect(tester.getTopLeft(finder).dy, 16);
        expect(tester.takeException(), isNull);
      }
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(GlassToast), findsNothing);
    },
  );

  testWidgets('long errors fit narrow screens and swipe away', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      const CupertinoApp(home: CupertinoPageScaffold(child: Text('page'))),
    );
    showAppToast(
      tester.element(find.text('page')),
      StateError('Connection failed. ' * 8),
      GlassToastType.error,
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Bad state:'), findsNothing);
    await tester.fling(find.byType(GlassToast), const Offset(0, -160), 1200);
    await tester.pumpAndSettle();
    expect(find.byType(GlassToast), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
