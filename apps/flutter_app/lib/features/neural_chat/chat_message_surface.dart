import 'package:flutter/cupertino.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../dashboard/analysis_workspace_theme.dart';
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
        ? AnalysisWorkspaceTheme.accentSoft
        : AnalysisWorkspaceTheme.accent;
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
            color: AnalysisWorkspaceTheme.border,
          ),
        ),
        child: child,
      ),
    );
  }
}
