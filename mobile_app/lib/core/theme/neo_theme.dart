import 'package:flutter/material.dart';

import 'neo_colors.dart';
import 'neo_spacing.dart';
import 'neo_typography.dart';

/// Material 3 Light and Dark themes for NEO.
class NeoTheme {
  NeoTheme._();

  static ThemeData get darkTheme {
    final ColorScheme colorScheme = ColorScheme(
      brightness: Brightness.dark,
      primary: NeoColors.violet,
      onPrimary: Colors.white,
      primaryContainer: NeoColors.violet.withValues(alpha: 0.18),
      onPrimaryContainer: const Color(0xFFE9E4FF),
      secondary: NeoColors.blue,
      onSecondary: Colors.white,
      secondaryContainer: NeoColors.blue.withValues(alpha: 0.18),
      onSecondaryContainer: const Color(0xFFDBEAFE),
      tertiary: NeoColors.cyan,
      onTertiary: const Color(0xFF042F2E),
      error: NeoColors.errorDark,
      onError: const Color(0xFF2B0A0A),
      surface: NeoColors.darkSurface,
      onSurface: NeoColors.darkTextPrimary,
      surfaceContainerHighest: NeoColors.darkSurfaceBright,
      onSurfaceVariant: NeoColors.darkTextSecondary,
      outline: NeoColors.darkBorder,
      outlineVariant: NeoColors.darkBorder,
    );

    final TextTheme textTheme = NeoTypography.buildTextTheme(
      brightness: Brightness.dark,
      primaryColor: NeoColors.darkTextPrimary,
      secondaryColor: NeoColors.darkTextSecondary,
    );

    return _buildTheme(
      colorScheme: colorScheme,
      textTheme: textTheme,
      scaffoldBackground: NeoColors.darkBackground,
      cardColor: NeoColors.darkSurfaceElevated,
      borderColor: NeoColors.darkBorder,
      inputFill: NeoColors.darkSurface,
      navBackground: NeoColors.darkSurface,
    );
  }

  static ThemeData get lightTheme {
    final ColorScheme colorScheme = ColorScheme(
      brightness: Brightness.light,
      primary: const Color(0xFF5B3DF5),
      onPrimary: Colors.white,
      primaryContainer: const Color(0xFFEDE9FE),
      onPrimaryContainer: const Color(0xFF2E1065),
      secondary: const Color(0xFF2563EB),
      onSecondary: Colors.white,
      secondaryContainer: const Color(0xFFDBEAFE),
      onSecondaryContainer: const Color(0xFF1E3A8A),
      tertiary: const Color(0xFF0891B2),
      onTertiary: Colors.white,
      error: NeoColors.errorLight,
      onError: Colors.white,
      surface: NeoColors.lightSurface,
      onSurface: NeoColors.lightTextPrimary,
      surfaceContainerHighest: NeoColors.lightSurfaceBright,
      onSurfaceVariant: NeoColors.lightTextSecondary,
      outline: NeoColors.lightBorder,
      outlineVariant: NeoColors.lightBorder,
    );

    final TextTheme textTheme = NeoTypography.buildTextTheme(
      brightness: Brightness.light,
      primaryColor: NeoColors.lightTextPrimary,
      secondaryColor: NeoColors.lightTextSecondary,
    );

    return _buildTheme(
      colorScheme: colorScheme,
      textTheme: textTheme,
      scaffoldBackground: NeoColors.lightBackground,
      cardColor: NeoColors.lightSurface,
      borderColor: NeoColors.lightBorder,
      inputFill: NeoColors.lightSurface,
      navBackground: NeoColors.lightSurface,
    );
  }

  static ThemeData _buildTheme({
    required ColorScheme colorScheme,
    required TextTheme textTheme,
    required Color scaffoldBackground,
    required Color cardColor,
    required Color borderColor,
    required Color inputFill,
    required Color navBackground,
  }) {
    return ThemeData(
      useMaterial3: true,
      brightness: colorScheme.brightness,
      colorScheme: colorScheme,
      textTheme: textTheme,
      scaffoldBackgroundColor: scaffoldBackground,
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: colorScheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: cardColor,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(NeoSpacing.radiusLg),
          side: BorderSide(color: borderColor),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: borderColor,
        thickness: 1,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: inputFill,
        hintStyle: TextStyle(color: colorScheme.onSurfaceVariant),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(NeoSpacing.radiusMd),
          borderSide: BorderSide(color: borderColor),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(NeoSpacing.radiusMd),
          borderSide: BorderSide(color: borderColor),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(NeoSpacing.radiusMd),
          borderSide: BorderSide(color: colorScheme.primary, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(NeoSpacing.radiusMd),
          borderSide: BorderSide(color: colorScheme.error),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 46),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(NeoSpacing.radiusMd),
          ),
          textStyle: textTheme.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 46),
          side: BorderSide(color: borderColor),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(NeoSpacing.radiusMd),
          ),
          textStyle: textTheme.labelLarge,
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: cardColor,
        selectedColor: colorScheme.primary.withValues(alpha: 0.14),
        side: BorderSide(color: borderColor),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(NeoSpacing.radiusPill),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: navBackground,
        indicatorColor: colorScheme.primary.withValues(alpha: 0.14),
        elevation: 0,
        height: 68,
        labelTextStyle: WidgetStateProperty.resolveWith((Set<WidgetState> states) {
          final bool selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? colorScheme.primary : colorScheme.onSurfaceVariant,
          );
        }),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: cardColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(NeoSpacing.radiusXl),
          side: BorderSide(color: borderColor),
        ),
      ),
    );
  }
}
