import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../dashboard/analysis_workspace_theme.dart';

import 'package:liquid_glass_widgets/theme/flat_glass_settings.dart';

/// A transparent Material keeps chip ink and expandable result controls visible.
class ChatGlassSurface extends StatelessWidget {
  const ChatGlassSurface({
    super.key,
    required this.child,
    this.radius = 14,
    this.padding = EdgeInsets.zero,
    this.margin = EdgeInsets.zero,
  });

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) => Padding(
    padding: margin,
    child: AdaptiveGlass(
      settings: flatGlassSettings,
      quality: GlassQuality.standard,
      allowElevation: false,
      shape: LiquidRoundedRectangle(borderRadius: radius),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: AnalysisWorkspaceTheme.border),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: Padding(padding: padding, child: child),
        ),
      ),
    ),
  );
}
