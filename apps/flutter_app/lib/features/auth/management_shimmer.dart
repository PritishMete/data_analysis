import 'package:flutter/material.dart';

import 'management_control_glass.dart';

/// One animation clock for all placeholders in a loading region.
class ManagementShimmer extends StatefulWidget {
  const ManagementShimmer({super.key, required this.child, this.label});
  final Widget child;
  final String? label;

  @override
  State<ManagementShimmer> createState() => _ManagementShimmerState();
}

class _ManagementShimmerState extends State<ManagementShimmer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.of(context).disableAnimations) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final content = _ShimmerClock(animation: _controller, child: widget.child);
    if (widget.label == null) return content;
    return Semantics(
      label: widget.label,
      child: ExcludeSemantics(child: content),
    );
  }
}

class _ShimmerClock extends InheritedWidget {
  const _ShimmerClock({required this.animation, required super.child});
  final Animation<double> animation;

  static Animation<double>? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ShimmerClock>()?.animation;

  @override
  bool updateShouldNotify(_ShimmerClock oldWidget) =>
      animation != oldWidget.animation;
}

/// A placeholder with the same dimensions as the content it replaces.
class ManagementShimmerBlock extends StatelessWidget {
  const ManagementShimmerBlock({
    super.key,
    this.width,
    required this.height,
    this.radius = 7,
  });

  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final animation = _ShimmerClock.maybeOf(context);
    Widget block(double progress) => Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          begin: Alignment(-2 + progress * 4, 0),
          end: Alignment(progress * 4, 0),
          colors: const [
            Color(0x992F3B4F),
            Color(0xB5627691),
            Color(0x992F3B4F),
          ],
          stops: const [0, .5, 1],
        ),
      ),
    );
    final shimmer = animation == null
        ? block(0)
        : AnimatedBuilder(
            animation: animation,
            builder: (context, child) => block(animation.value),
          );
    // Standalone control placeholders need a backing. Text lines share the
    // panel's glass so a dense list doesn't create a shader for each line.
    return height >= 36 ? shimmer.withManagementGlass(radius: radius) : shimmer;
  }
}
