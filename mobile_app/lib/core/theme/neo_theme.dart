import 'package:flutter/material.dart';

import 'neo_colors.dart';
import 'neo_typography.dart';

/// Material 3 Dark-first theme matching "NEO AI — Obsidian Amber".
class NeoTheme {
  NeoTheme._();

  static ThemeData get darkTheme {
    const ColorScheme colorScheme = ColorScheme(
      brightness: Brightness.dark,
      primary: NeoColors.darkPrimary,
      onPrimary: NeoColors.darkOnPrimary,
      primaryContainer: NeoColors.darkPrimaryContainer,
      onPrimaryContainer: NeoColors.darkOnPrimaryContainer,
      secondary: NeoColors.darkSecondary,
      onSecondary: NeoColors.darkOnSecondary,
      secondaryContainer: NeoColors.darkSecondaryContainer,
      onSecondaryContainer: NeoColors.darkOnSecondaryContainer,
      tertiary: NeoColors.accentAmber,
      onTertiary: NeoColors.darkOnPrimary,
      error: NeoColors.darkError,
      onError: NeoColors.darkOnError,
      errorContainer: NeoColors.darkErrorContainer,
      onErrorContainer: Color(0xFFFFDAD6),
      surface: NeoColors.darkSurfaceContainer,
      onSurface: NeoColors.darkOnSurface,
      surfaceContainerLow: NeoColors.darkSurfaceLow,
      surfaceContainerLowest: NeoColors.darkSurfaceLowest,
      surfaceContainerHigh: NeoColors.darkSurfaceHigh,
      surfaceContainerHighest: NeoColors.darkSurfaceHighest,
      onSurfaceVariant: NeoColors.darkOnSurfaceVariant,
      outline: NeoColors.darkOutline,
      outlineVariant: NeoColors.darkOutlineVariant,
    );

    final TextTheme textTheme = NeoTypography.buildTextTheme(
      brightness: Brightness.dark,
      onSurface: NeoColors.darkOnSurface,
      onSurfaceVariant: NeoColors.darkOnSurfaceVariant,
    );

    return _buildTheme(
      colorScheme: colorScheme,
      textTheme: textTheme,
      scaffoldBg: NeoColors.darkBackground,
      inputFill: NeoColors.darkSurfaceContainer,
      borderColor: NeoColors.darkOutlineVariant,
    );
  }

  static ThemeData get lightTheme {
    const ColorScheme colorScheme = ColorScheme(
      brightness: Brightness.light,
      primary: NeoColors.lightPrimary,
      onPrimary: NeoColors.lightOnPrimary,
      primaryContainer: NeoColors.lightPrimaryContainer,
      onPrimaryContainer: Color(0xFF141414),
      secondary: Color(0xFF6F5B40),
      onSecondary: Colors.white,
      error: NeoColors.lightError,
      onError: Colors.white,
      surface: NeoColors.lightSurfaceContainer,
      onSurface: NeoColors.lightOnSurface,
      surfaceContainerLow: NeoColors.lightSurfaceLow,
      surfaceContainerLowest: NeoColors.lightBackground,
      surfaceContainerHigh: NeoColors.lightSurfaceHigh,
      onSurfaceVariant: NeoColors.lightOnSurfaceVariant,
      outline: NeoColors.lightOutline,
      outlineVariant: NeoColors.lightOutlineVariant,
    );

    final TextTheme textTheme = NeoTypography.buildTextTheme(
      brightness: Brightness.light,
      onSurface: NeoColors.lightOnSurface,
      onSurfaceVariant: NeoColors.lightOnSurfaceVariant,
    );

    return _buildTheme(
      colorScheme: colorScheme,
      textTheme: textTheme,
      scaffoldBg: NeoColors.lightBackground,
      inputFill: NeoColors.lightSurfaceContainer,
      borderColor: NeoColors.lightOutlineVariant,
    );
  }

  static ThemeData _buildTheme({
    required ColorScheme colorScheme,
    required TextTheme textTheme,
    required Color scaffoldBg,
    required Color inputFill,
    required Color borderColor,
  }) {
    return ThemeData(
      useMaterial3: true,
      brightness: colorScheme.brightness,
      colorScheme: colorScheme,
      textTheme: textTheme,
      scaffoldBackgroundColor: scaffoldBg,
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: inputFill,
        hintStyle: TextStyle(color: colorScheme.outline),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: borderColor.withValues(alpha: 0.6)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: borderColor.withValues(alpha: 0.6)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: colorScheme.primary, width: 1.4),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: colorScheme.error),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 52),
          shape: const StadiumBorder(),
          textStyle: textTheme.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 48),
          side: BorderSide(color: borderColor.withValues(alpha: 0.7)),
          shape: const StadiumBorder(),
          textStyle: textTheme.labelLarge,
        ),
      ),
    );
  }
}
