import 'dart:math' as math;
import 'package:flutter/material.dart' show Color;
import '../liquid_glass_widgets.dart' show LiquidGlassSettings;

/// Shared by authentication, onboarding and chat.
const flatGlassSettings = LiquidGlassSettings(
  blur: 4,
  thickness: 14.67,
  fresnelStrength: 0.12,
  edgeAbsorption: 0.0,
  glassColor: Color.fromRGBO(255, 255, 255, 0.08),
  lightAngle: 0.75 * math.pi,
  lightIntensity: 0.7,
  saturation: 1.2,
  glowIntensity: 0,
  shadowElevation: 0,
);
