import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

/// Shared visual language for every destination in the authenticated
/// analysis workspace. Kept local to this workspace so other product areas
/// retain their existing theme.
class AnalysisWorkspaceTheme {
  static const Color background = Color(0xFF080B14);
  static const Color backgroundMid = Color(0xFF10172A);
  static const Color surface = Color(0xCC141D30);
  static const Color surfaceRaised = Color(0xE61B2740);
  static const Color accent = Color(0xFFAA9BFF);
  static const Color accentSoft = Color(0xFF8F83E8);
  static const Color aqua = Color(0xFF78E2D6);
  static const Color blue = Color(0xFF83B0FF);
  static const Color textPrimary = Color(0xFFEAF0FF);
  static const Color textSecondary = Color(0xFFAFBCD2);
  static const Color textMuted = Color(0xFF7F8CA7);
  static const Color border = Color(0x48D8E2F7);
  static const Color borderSoft = Color(0x28D8E2F7);
  static const Color error = Color(0xFFFF91A5);

  static const LiquidGlassSettings glassSettings = LiquidGlassSettings(
    glassColor: Color(0x1FFFFFFF),
    thickness: 20,
    blur: 14,
    refractiveIndex: 0.9,
    saturation: 1.2,
    ambientStrength: 0.4,
    lightIntensity: 0.8,
  );

  static const CupertinoThemeData cupertino = CupertinoThemeData(
    brightness: Brightness.dark,
    primaryColor: accent,
    scaffoldBackgroundColor: background,
    barBackgroundColor: Color(0xE611192A),
  );

  static ThemeData material(ThemeData inherited) {
    final base = inherited.copyWith(
      brightness: Brightness.dark,
      useMaterial3: true,
    );
    final scheme = ColorScheme.dark(
      primary: accent,
      onPrimary: Color(0xFF111426),
      secondary: aqua,
      onSecondary: Color(0xFF071C20),
      surface: surface,
      onSurface: textPrimary,
      surfaceContainerLowest: Color(0xB20A1020),
      surfaceContainerLow: Color(0xCC141E30),
      surfaceContainer: Color(0xDD18243A),
      surfaceContainerHigh: Color(0xEE202D45),
      surfaceContainerHighest: Color(0xFF26334C),
      onSurfaceVariant: textSecondary,
      outline: border,
      outlineVariant: borderSoft,
      error: error,
      onError: Color(0xFF2A0A12),
    );

    return base.copyWith(
      colorScheme: scheme,
      scaffoldBackgroundColor: Colors.transparent,
      canvasColor: background,
      cardColor: surface,
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: borderSoft),
        ),
      ),
      dividerColor: borderSoft,
      dividerTheme: const DividerThemeData(
        color: borderSoft,
        thickness: 1,
        space: 1,
      ),
      listTileTheme: const ListTileThemeData(
        iconColor: textSecondary,
        textColor: textPrimary,
        tileColor: surface,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: surfaceRaised,
        textStyle: const TextStyle(color: textPrimary),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: borderSoft),
        ),
      ),
      textTheme: base.textTheme.apply(
        bodyColor: textPrimary,
        displayColor: textPrimary,
      ),
      iconTheme: const IconThemeData(color: textSecondary),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0x332A3854),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
        hintStyle: const TextStyle(color: textMuted),
        labelStyle: const TextStyle(color: textSecondary),
        floatingLabelStyle: const TextStyle(color: aqua),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: borderSoft),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: accent, width: 1.4),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: error, width: 1.4),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: accentSoft,
          foregroundColor: textPrimary,
          disabledBackgroundColor: const Color(0xFF3A4052),
          disabledForegroundColor: textMuted,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: surfaceRaised,
          foregroundColor: textPrimary,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: borderSoft),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: textPrimary,
          side: const BorderSide(color: border),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: aqua,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: const Color(0x332A3854),
        selectedColor: accent.withValues(alpha: .22),
        disabledColor: const Color(0x221C2638),
        secondarySelectedColor: aqua.withValues(alpha: .18),
        labelStyle: const TextStyle(color: textSecondary),
        secondaryLabelStyle: const TextStyle(color: textPrimary),
        side: const BorderSide(color: borderSoft),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.selected) ? accent : textSecondary),
        trackColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.selected)
                ? aqua.withValues(alpha: .30)
                : const Color(0x5537465E)),
        trackOutlineColor: WidgetStateProperty.all(borderSoft),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.selected) ? accentSoft : Colors.transparent),
        checkColor: WidgetStateProperty.all(const Color(0xFF111426)),
        side: const BorderSide(color: textMuted),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.selected) ? aqua : textMuted),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: aqua,
        linearTrackColor: borderSoft,
      ),
    );
  }

  static Widget wrap(BuildContext context, Widget child) => Theme(
    data: material(Theme.of(context)),
    child: CupertinoTheme(data: cupertino, child: child),
  );
}

/// Broad ambient color fields give the glass surfaces something subtle to
/// refract without creating obvious floating bubbles behind the workspace.
class AnalysisWorkspaceBackground extends StatelessWidget {
  const AnalysisWorkspaceBackground({super.key});

  Widget _ambient(Color color) => SizedBox.expand(
    child: DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [color.withValues(alpha: .20), color.withValues(alpha: .045), Colors.transparent],
          stops: const [0, .48, 1],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [AnalysisWorkspaceTheme.background, AnalysisWorkspaceTheme.backgroundMid, Color(0xFF090E1B)],
      ),
    ),
    child: Stack(
      fit: StackFit.expand,
      children: [
        Positioned(
          left: -460,
          top: -560,
          width: 1280,
          height: 1280,
          child: IgnorePointer(child: _ambient(AnalysisWorkspaceTheme.accentSoft)),
        ),
        Positioned(
          right: -520,
          bottom: -640,
          width: 1400,
          height: 1400,
          child: IgnorePointer(child: _ambient(AnalysisWorkspaceTheme.blue)),
        ),
        Positioned(
          left: 100,
          bottom: -900,
          width: 1500,
          height: 1500,
          child: IgnorePointer(child: _ambient(AnalysisWorkspaceTheme.aqua)),
        ),
      ],
    ),
  );
}
