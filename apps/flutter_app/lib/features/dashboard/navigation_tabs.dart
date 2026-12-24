// lib/features/dashboard/navigation_tabs.dart
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'data_screen.dart';
import '../../core/interop/office_host.dart';

/// Shared glass preset retained for the Management Cell navigation surface.
const kInsightFlowNavigationGlassSettings = LiquidGlassSettings(
  thickness: 20,
  blur: 20,
  glassColor: Color(0x26FFFFFF),
  lightAngle: 0.75 * math.pi,
  lightIntensity: 0.7,
  ambientStrength: 0.5,
  saturation: 1.2,
  refractiveIndex: 1.2,
  chromaticAberration: 0.0,
);

/// The analysis workspace uses the same animated liquid-glass tab bar as the
/// AI Analyst surface. It is deliberately placed above the selected view,
/// rather than at the bottom of the screen, so every analysis destination
/// shares one consistent navigation treatment.
class NavigationTabs extends StatelessWidget {
  final DataScreenState state;
  const NavigationTabs({super.key, required this.state});

  static const _tabWidth = 76.0;

  Color _glowFor(String id) {
    switch (id) {
      case 'AI_ANALYTICS':
        return const Color(0xFF8B83FF);
      case 'NEURAL_CHAT':
        return const Color(0xFF53D9D0);
      case 'PIPELINES':
      case 'PIVOT_EDITOR':
        return const Color(0xFF78A9FF);
      case 'QUALITY':
      case 'LOGS':
        return const Color(0xFFFFB86B);
      default:
        return const Color(0xFF78D9D0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tabs = state.views.map((tab) {
      final id = tab['id'] as String;
      final label = (tab['label'] as String)
          .replaceAll('AI ANALYTICS', 'AI ANALYST')
          .replaceAll('ANALYTICS GUIDE', 'GUIDE');
      final icon = tab['icon'] as IconData;
      return GlassTab(
        icon: Icon(icon),
        activeIcon: Icon(icon),
        label: label,
        glowColor: _glowFor(id),
      );
    }).toList(growable: false);

    return LayoutBuilder(
      builder: (context, constraints) {
        final contentWidth = math.max(
          constraints.maxWidth,
          state.views.length * _tabWidth,
        ).toDouble();
        return SizedBox(
          height: 76,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            child: SizedBox(
              width: contentWidth,
              child: AdaptiveLiquidGlassLayer(
                settings: kInsightFlowNavigationGlassSettings,
                quality: isRunningInsideOffice
                    ? GlassQuality.minimal
                    : GlassQuality.premium,
                child: GlassTabBar.bottom(
                  tabs: tabs,
                  selectedIndex: state.views.indexWhere(
                    (tab) => tab['id'] == state.selectedView,
                  ).clamp(0, tabs.length - 1).toInt(),
                  onTabSelected: (index) {
                    if (index < 0 || index >= state.views.length) return;
                    final id = state.views[index]['id'] as String;
                    state.setState(() => state.selectedView = id);
                  },
                  horizontalPadding: 5,
                  verticalPadding: 0,
                  barHeight: 62,
                  iconSize: 17,
                  labelFontSize: 8,
                  magnification: 1.08,
                  selectedLabelColor: const Color(0xFF9FECE5),
                  unselectedLabelColor: const Color(0xFF9EADC4),
                  indicatorColor: const Color(0xFF6574C9).withValues(alpha: .34),
                  interactionGlowColor: const Color(0xFF8B83FF),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
