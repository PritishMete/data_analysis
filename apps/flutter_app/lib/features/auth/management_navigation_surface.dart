import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:liquid_glass_widgets/theme/flat_glass_settings.dart';

/// Flat edges keep the navigation flush with the viewport and adjoining panels.
class ManagementNavigationSurface extends StatelessWidget {
  const ManagementNavigationSurface({
    super.key,
    required this.child,
    this.height,
    this.padding,
    this.decoration,
  });

  final Widget child;
  final double? height;
  final EdgeInsetsGeometry? padding;
  final BoxDecoration? decoration;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: AdaptiveGlass(
      settings: flatGlassSettings,
      quality: GlassQuality.standard,
      allowElevation: false,
      shape: const LiquidRoundedRectangle(borderRadius: 0),
      child: Container(padding: padding, decoration: decoration, child: child),
    ),
  );
}
