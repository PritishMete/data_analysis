import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'management_control_glass.dart';
import '../expenses/personal_expenses.dart';
import 'management_exit_icon.dart';

class ManagementAccountActions extends StatelessWidget {
  const ManagementAccountActions({
    super.key,
    this.organization,
    this.compact = false,
    this.onExpenses,
    required this.onProfile,
    required this.onExit,
  });

  final String? organization;
  final bool compact;
  final VoidCallback? onExpenses;
  final VoidCallback onProfile;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) {
    const foreground = Color(0xFFF3F5FA);
    const label = TextStyle(color: foreground, fontSize: 13, height: 1.45);
    if (compact) {
      return GlassMenu(
        menuAlignment: GlassMenuAlignment.topRight,
        autoAdjustToScreen: true,
        menuPadding: const EdgeInsets.all(12),
        menuWidth: 156,
        continuousSelection: true,
        // Keep the premium menu spring and let it follow upward drags too.
        allowNegativeY: true,
        enableInteractionGlow: false,
        quality: GlassQuality.premium,
        settings: const LiquidGlassSettings(
          glassColor: Color.fromRGBO(255, 255, 255, 0.12),
          thickness: 10,
          blur: 10,
          lightIntensity: 0.7,
          glowIntensity: 0,
          shadowElevation: 0,
          ambientStrength: 0.4,
          chromaticAberration: 0,
          refractiveIndex: 0.7,
          saturation: 1.2,
        ),
        items: [
          GlassMenuItem(height: 56, title: 'Profile', onTap: onProfile),
          GlassMenuItem(
            height: 56,
            title: 'Expenses',
            onTap: onExpenses ?? () => ExpensesButton.open(context),
          ),
          GlassMenuItem(height: 56, title: 'Logout', onTap: onExit),
        ],
        triggerBuilder: (context, toggle) => Tooltip(
          message: 'Account menu',
          child: AdaptiveLiquidGlassLayer(
            child: GlassButton.custom(
              onTap: toggle,
              glowOpacity: 0,
              ambientBaseLight: 0,
              width: 48,
              height: 48,
              quality: GlassQuality.premium,
              shape: const LiquidOval(),
              settings: const LiquidGlassSettings(
                glassColor: Color(0x1AFFFFFF),
                thickness: 18,
                blur: 3,
                lightIntensity: 0,
                fresnelStrength: 0,
                glowIntensity: 0,
                shadowElevation: 0,
                ambientStrength: 0.08,
                chromaticAberration: 0.01,
                refractiveIndex: 1.2,
                saturation: 1.15,
              ),
              child: const Center(
                child: Icon(Icons.account_circle_outlined, color: foreground),
              ),
            ),
          ),
        ),
      );
    }
    final iconColor = ManagementExitIcon.colorOf(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        if (organization case final name?) ...[
          GestureDetector(
            onTap: onProfile,
            child: const Text('Help', style: label),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 13),
            child: Text('•', style: TextStyle(color: Color(0xFFA6B0C3))),
          ),
          Flexible(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: label,
            ),
          ),
          const SizedBox(width: 16),
        ],
        ExpensesButton(iconColor: iconColor),
        IconButton(
          tooltip: 'Profile',
          onPressed: onProfile,
          icon: Icon(Icons.account_circle_outlined, color: iconColor),
        ).withManagementGlass(radius: 24),
        const SizedBox(width: 8),
        IconButton(
          tooltip: 'Sign out',
          onPressed: onExit,
          icon: Transform.translate(
            offset: const Offset(2, 0),
            transformHitTests: false,
            child: const ManagementExitIcon(),
          ),
        ).withManagementGlass(radius: 24),
      ],
    );
  }
}
