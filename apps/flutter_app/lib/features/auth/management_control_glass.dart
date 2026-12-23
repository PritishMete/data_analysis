import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:liquid_glass_widgets/theme/flat_glass_settings.dart';

// Dense web tabs replace dozens of glass surfaces in one frame. Use the
// browser-safe frosted glass renderer with its own single specular rim.
const managementSurfaceQuality = kIsWeb
    ? GlassQuality.minimal
    : GlassQuality.standard;

const double managementSearchRadius = 22;

/// Keep the original control in charge of layout, focus, semantics and menus.
/// Use the same boundary for the glass, foreground and touch feedback.
extension ManagementControlGlass on Widget {
  Widget withManagementGlass({double radius = 14, Color? tint}) => Material(
    type: MaterialType.transparency,
    borderRadius: BorderRadius.circular(radius),
    clipBehavior: Clip.antiAlias,
    child: Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: AdaptiveGlass(
              shape: LiquidRoundedRectangle(borderRadius: radius),
              settings: tint == null
                  ? flatGlassSettings
                  : flatGlassSettings.copyWith(glassColor: tint),
              quality: managementSurfaceQuality,
              allowElevation: false,
              child: const SizedBox.expand(),
            ),
          ),
        ),
        if (this is OutlinedButton)
          OutlinedButtonTheme(
            data: OutlinedButtonThemeData(
              style: OutlinedButton.styleFrom(side: BorderSide.none),
            ),
            child: this,
          )
        else if (this is TextField || this is DropdownButtonFormField)
          InputDecorationTheme(
            data: const InputDecorationThemeData(border: InputBorder.none),
            child: this,
          )
        else if (this is FilledButton)
          Builder(
            builder: (context) {
              final theme = Theme.of(context);
              return FilledButtonTheme(
                data: FilledButtonThemeData(
                  style: (theme.filledButtonTheme.style ?? const ButtonStyle())
                      .copyWith(
                        backgroundColor: WidgetStateProperty.resolveWith(
                          (states) => states.contains(WidgetState.disabled)
                              ? null
                              : theme.colorScheme.primary.withValues(
                                  alpha: .86,
                                ),
                        ),
                      ),
                ),
                child: this,
              );
            },
          )
        else
          this,
      ],
    ),
  );
}
