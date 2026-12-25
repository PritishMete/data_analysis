import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

class WebPageInteractions extends StatelessWidget {
  const WebPageInteractions({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => kIsWeb
      ? SelectionArea(
          child: ScrollConfiguration(
            behavior: const WebPageScrollBehavior(),
            child: child,
          ),
        )
      : child;
}

class WebPageScrollBehavior extends MaterialScrollBehavior {
  const WebPageScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context)
      ? const ClampingScrollPhysics()
      : const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    final controller = details.controller;
    if (controller == null ||
        details.direction != AxisDirection.down ||
        MediaQuery.disableAnimationsOf(context))
      return child;
    return _WheelSpring(controller: controller, child: child);
  }
}

/// Flutter's bouncing physics handles touch. Mouse wheels clamp at the end,
/// so add a small visual rebound without moving the actual scroll position.
class _WheelSpring extends StatefulWidget {
  const _WheelSpring({required this.controller, required this.child});
  final ScrollController controller;
  final Widget child;

  @override
  State<_WheelSpring> createState() => _WheelSpringState();
}

class _WheelSpringState extends State<_WheelSpring>
    with SingleTickerProviderStateMixin {
  late final _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 350),
  );
  late final _offset = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween(
        begin: 0.0,
        end: -9.0,
      ).chain(CurveTween(curve: Curves.easeOut)),
      weight: 25,
    ),
    TweenSequenceItem(
      tween: Tween(
        begin: -9.0,
        end: 0.0,
      ).chain(CurveTween(curve: Curves.easeOutBack)),
      weight: 75,
    ),
  ]).animate(_animation);

  void _scroll(PointerSignalEvent event) {
    if (event is! PointerScrollEvent ||
        event.scrollDelta.dy <= 0 ||
        _animation.isAnimating ||
        widget.controller.positions.length != 1)
      return;
    final p = widget.controller.position;
    if (!p.hasContentDimensions ||
        p.viewportDimension < 180 ||
        p.maxScrollExtent <= p.minScrollExtent ||
        p.extentAfter > 0 ||
        p.outOfRange)
      return;
    _animation.forward(from: 0);
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerSignal: _scroll,
    child: ClipRect(
      child: AnimatedBuilder(
        animation: _offset,
        builder: (context, child) =>
            Transform.translate(offset: Offset(0, _offset.value), child: child),
        child: widget.child,
      ),
    ),
  );
}
