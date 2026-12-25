import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/features/auth/figma_auth_widgets.dart';
import 'package:liquid_glass_widgets/features/auth/hold_to_delete_button.dart';
import 'package:liquid_glass_widgets/features/auth/management_overview_skeleton.dart';
import 'package:liquid_glass_widgets/features/auth/management_shimmer.dart';
import 'package:liquid_glass_widgets/features/auth/managed_dataset_access_workspace.dart';
import 'package:liquid_glass_widgets/features/auth/workspace_notifications.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show AdaptiveGlass;
import 'package:liquid_glass_widgets/web_page_interactions.dart';

Widget page(Widget child, {bool reduced = false}) => MaterialApp(
  theme: ThemeData.dark(),
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: reduced),
    child: Scaffold(body: child),
  ),
);

void main() {
  testWidgets('requirements and validator agree with five vertical checks', (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      page(FigmaAuthPasswordRequirements(controller: controller)),
    );
    for (final password in [
      'Ab1!',
      'Abcdefg1',
      'ABCDEFG1!',
      'abcdefg1!',
      'Abcd123 ',
      'Abcdefg!',
    ]) {
      expect(insightFlowPasswordIsValid(password), isFalse);
    }
    controller.text = 'Abcdef1!';
    await tester.pump();
    expect(insightFlowPasswordIsValid(controller.text), isTrue);
    expect(find.text('5/5'), findsOneWidget);
    final checks = find.byIcon(Icons.check_circle);
    expect(checks, findsNWidgets(5));
    for (int i = 1; i < 5; i++) {
      expect(
        tester.getCenter(checks.at(i)).dx,
        tester.getCenter(checks.first).dx,
      );
      expect(
        tester.getCenter(checks.at(i)).dy,
        greaterThan(tester.getCenter(checks.at(i - 1)).dy),
      );
    }
  });

  testWidgets(
    'tap, aborted hold and scroll cancel deletion, full hold fires once',
    (tester) async {
      int count = 0;
      await tester.pumpWidget(
        page(
          Center(
            child: HoldToDeleteButton(
              label: 'Hold to delete',
              onConfirmed: () => count++,
            ),
          ),
          reduced: true,
        ),
      );
      final text = find.text('Hold to delete');
      await tester.tap(text);
      await tester.pump(const Duration(seconds: 1));
      final pos = tester.getCenter(text);
      final early = await tester.startGesture(pos);
      await tester.pump(const Duration(milliseconds: 750));
      await early.up();
      await tester.pump(const Duration(seconds: 1));
      await tester.drag(text, const Offset(0, 80));
      await tester.pump(const Duration(seconds: 1));
      expect(count, 0);
      final cancelled = await tester.startGesture(pos);
      await tester.pump(const Duration(milliseconds: 700));
      await cancelled.cancel();
      await tester.pump(const Duration(seconds: 1));
      expect(count, 0);
      final hold = await tester.startGesture(pos);
      await tester.pump(const Duration(milliseconds: 999));
      expect(count, 0);
      await tester.pump(const Duration(milliseconds: 500));
      await hold.up();
      expect(count, 1);
    },
  );

  testWidgets(
    'skeleton fades at a fixed top edge and does not retain old workspace data',
    (tester) async {
      Widget frame(bool loading, {bool reduced = false}) => page(
        SingleChildScrollView(
          child: SkeletonReveal(
            loading: loading,
            child: SizedBox(
              height: loading ? 460 : 180,
              child: Text(loading ? 'loading' : 'ready'),
            ),
          ),
        ),
        reduced: reduced,
      );
      await tester.pumpWidget(frame(true));
      await tester.pumpWidget(frame(false));
      await tester.pump(const Duration(milliseconds: 90));
      expect(find.text('loading'), findsOneWidget);
      final fade = find
          .ancestor(
            of: find.text('ready'),
            matching: find.byType(FadeTransition),
          )
          .first;
      expect(
        tester.widget<FadeTransition>(fade).opacity.value,
        inExclusiveRange(0, 1),
      );
      expect(tester.getTopLeft(find.text('ready')).dy, 0);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('loading'), findsNothing);
      await tester.pumpWidget(frame(true));
      expect(find.text('ready'), findsNothing);
      await tester.pumpWidget(frame(false, reduced: true));
      expect(find.text('loading'), findsNothing);
    },
  );

  testWidgets('overview and dataset skeletons use no AdaptiveGlass', (
    tester,
  ) async {
    for (final width in [360.0, 820.0, 1366.0]) {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 860);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final overview = ManagementOverviewSkeleton(
        desktop: width >= 1280,
        viewportWidth: width,
        viewportHeight: 860,
      );
      for (final child in [
        width >= 1280 ? overview : SingleChildScrollView(child: overview),
        const SingleChildScrollView(
          child: FigmaDatasetLoadingSkeleton(access: true),
        ),
        const SingleChildScrollView(
          child: FigmaDatasetLoadingSkeleton(access: false),
        ),
      ]) {
        await tester.pumpWidget(page(child));
        expect(find.byType(ManagementShimmerBlock), findsWidgets);
        expect(find.byType(AdaptiveGlass), findsNothing);
        expect(tester.takeException(), isNull);
      }
    }
  });

  testWidgets('bell shows session updates, mark read, clear and empty state', (
    tester,
  ) async {
    final notices = WorkspaceNotifications();
    addTearDown(notices.dispose);
    await tester.pumpWidget(page(WorkspaceBell(notices: notices)));
    notices.record('Dataset imported');
    await tester.pump();
    expect(notices.unread, 1);
    await tester.tap(find.byTooltip('Notifications'));
    await tester.pumpAndSettle();
    expect(notices.unread, 1);
    await tester.drag(find.text('Dataset imported'), const Offset(130, 0));
    await tester.pumpAndSettle();
    expect(notices.unread, 0);
    expect(find.text('Dataset imported'), findsOneWidget);
    expect(find.text('Audit activity'), findsNothing);
    await tester.drag(find.text('Dataset imported'), const Offset(-130, 0));
    await tester.pumpAndSettle();
    expect(notices.items, isEmpty);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Notifications'));
    await tester.pumpAndSettle();
    expect(find.text("You're all caught up"), findsOneWidget);
  });

  testWidgets(
    'web-only selection and wheel spring leave the page at the bottom',
    (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        page(
          WebPageInteractions(
            child: ScrollConfiguration(
              behavior: const WebPageScrollBehavior(),
              child: SingleChildScrollView(
                controller: controller,
                child: const SizedBox(
                  width: 400,
                  height: 1200,
                  child: Text('Canvas'),
                ),
              ),
            ),
          ),
        ),
      );
      expect(
        find.byType(SelectionArea),
        kIsWeb ? findsOneWidget : findsNothing,
      );
      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pump();
      final start = tester.getTopLeft(find.text('Canvas'));
      await tester.sendEventToBinding(
        const PointerScrollEvent(
          position: Offset(100, 200),
          scrollDelta: Offset(0, 50),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 85));
      expect(tester.getTopLeft(find.text('Canvas')).dy, lessThan(start.dy));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('Canvas')), start);
    },
  );
}
