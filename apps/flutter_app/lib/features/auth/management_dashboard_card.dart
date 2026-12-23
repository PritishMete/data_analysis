import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:liquid_glass_widgets/theme/flat_glass_settings.dart';

class ManagementDashboardCard extends StatelessWidget {
  const ManagementDashboardCard({
    super.key,
    required this.child,
    this.width,
    this.height,
    this.constraints,
    this.radius = 16,
    this.padding = EdgeInsets.zero,
    this.accent,
  });

  final Widget child;
  final double? width;
  final double? height;
  final BoxConstraints? constraints;
  final double radius;
  final EdgeInsetsGeometry padding;
  final Color? accent;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    constraints: constraints,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: AdaptiveGlass(
        settings: flatGlassSettings,
        quality: GlassQuality.standard,
        allowElevation: false,
        shape: LiquidRoundedRectangle(borderRadius: radius),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: accent?.withValues(alpha: .08),
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(
              color:
                  accent?.withValues(alpha: .48) ??
                  Colors.white.withValues(alpha: .22),
            ),
          ),
          child: child,
        ),
      ),
    ),
  );
}

/// Keep the same card widths while loading and after the catalog arrives.
class OverviewDatasetGrid extends StatelessWidget {
  const OverviewDatasetGrid({
    super.key,
    required this.count,
    required this.buildCard,
  });

  final int count;
  final Widget Function(double width, int index) buildCard;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      const gap = 16.0;
      const minCardWidth = 264.0;
      final columns = ((constraints.maxWidth + gap) / (minCardWidth + gap))
          .floor()
          .clamp(1, 3);
      final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [for (var i = 0; i < count; i++) buildCard(width, i)],
      );
    },
  );
}
