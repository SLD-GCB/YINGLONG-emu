import 'package:flutter/material.dart';

/// Fixed deep-sea blue and cyan palette shared by every screen.
class AppTheme {
  static const Color background = Color(0xFF071523);
  static const Color surface = Color(0xFF0D2438);
  static const Color surfaceAlt = Color(0xFF153750);
  static const Color accent = Color(0xFF45D6F5);
  static const Color textPrimary = Color(0xFFEAF8FF);
  static const Color textSecondary = Color(0xFF89A7BF);

  static const Color _onAccent = Color(0xFF04212C);

  static ThemeData build() {
    final base = ThemeData.dark(useMaterial3: true);
    final indicator = accent.withAlpha(0x33);
    return base.copyWith(
      scaffoldBackgroundColor: background,
      colorScheme: base.colorScheme.copyWith(
        primary: accent,
        onPrimary: _onAccent,
        primaryContainer: surfaceAlt,
        onPrimaryContainer: textPrimary,
        secondary: accent,
        onSecondary: _onAccent,
        secondaryContainer: surfaceAlt,
        onSecondaryContainer: textPrimary,
        surface: surface,
        onSurface: textPrimary,
        onSurfaceVariant: textSecondary,
        surfaceContainerLowest: background,
        surfaceContainerLow: surface,
        surfaceContainer: surface,
        surfaceContainerHigh: surfaceAlt,
        surfaceContainerHighest: surfaceAlt,
        outline: textSecondary,
        outlineVariant: surfaceAlt,
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: surface,
        indicatorColor: indicator,
        selectedIconTheme: const IconThemeData(color: accent),
        unselectedIconTheme: const IconThemeData(color: textSecondary),
        selectedLabelTextStyle: const TextStyle(color: accent, fontSize: 12),
        unselectedLabelTextStyle: const TextStyle(color: textSecondary, fontSize: 12),
      ),
      textTheme: base.textTheme.apply(
        bodyColor: textPrimary,
        displayColor: textPrimary,
      ),
      dividerColor: surfaceAlt,
      cardTheme: const CardThemeData(
        color: surface,
        elevation: 0,
        margin: EdgeInsets.zero,
      ),
      tooltipTheme: const TooltipThemeData(
        waitDuration: Duration(milliseconds: 400),
      ),
    );
  }
}
