import 'package:flutter/cupertino.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../app_colors.dart';
import '../../theme/flat_glass_settings.dart';

class ChatMessageSurface extends StatelessWidget {
  const ChatMessageSurface({
    super.key,
    required this.isUser,
    required this.child,
    this.detailed = false,
  });

  final bool isUser;
  final Widget child;
  final bool detailed;

  @override
  Widget build(BuildContext context) {
    final radius = detailed ? 17.0 : 16.0;
    final accent = detailed
        ? TechColors.borderActive
        : CupertinoColors.activeBlue;
    return AdaptiveGlass(
      settings: flatGlassSettings,
      quality: GlassQuality.standard,
      allowElevation: false,
      shape: LiquidRoundedRectangle(borderRadius: radius),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: 14,
          vertical: detailed ? 14 : 10,
        ),
        decoration: BoxDecoration(
          color: isUser ? accent.withValues(alpha: detailed ? .16 : .48) : null,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(
            color: CupertinoColors.white.withValues(alpha: .22),
          ),
        ),
        child: child,
      ),
    );
  }
}
