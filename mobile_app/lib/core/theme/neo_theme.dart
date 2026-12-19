import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

import '../constants/neo_constants.dart';
import 'neo_colors.dart';
import 'neo_typography.dart';

/// Material 3 Dark-first & Wabi Light centralized theme system for NEO AI.
class NeoTheme {
  NeoTheme._();

  static ThemeData get darkTheme {
    const NeoSemanticColors semantic = NeoSemanticColors.dark();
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
      onSurface: semantic.textPrimary,
      onSurfaceVariant: semantic.textSecondary,
      tertiary: semantic.textTertiary,
    );

    return _buildTheme(
      colorScheme: colorScheme,
      semantic: semantic,
      textTheme: textTheme,
    );
  }

  static ThemeData get lightTheme {
    const NeoSemanticColors semantic = NeoSemanticColors.light();
    const ColorScheme colorScheme = ColorScheme(
      brightness: Brightness.light,
      primary: NeoColors.lightPrimary,
      onPrimary: NeoColors.lightOnPrimary,
      primaryContainer: NeoColors.lightPrimaryContainer,
      onPrimaryContainer: Color(0xFF141414),
      secondary: NeoColors.lightSecondary,
      onSecondary: NeoColors.lightSurfaceContainer,
      error: NeoColors.lightError,
      onError: NeoColors.lightSurfaceContainer,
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
      onSurface: semantic.textPrimary,
      onSurfaceVariant: semantic.textSecondary,
      tertiary: semantic.textTertiary,
    );

    return _buildTheme(
      colorScheme: colorScheme,
      semantic: semantic,
      textTheme: textTheme,
    );
  }

  static ThemeData _buildTheme({
    required ColorScheme colorScheme,
    required NeoSemanticColors semantic,
    required TextTheme textTheme,
  }) {
    final BorderRadius inputRadius = BorderRadius.circular(NeoRadii.md);
    final BorderRadius cardRadius = BorderRadius.circular(NeoRadii.md);
    final BorderRadius dialogRadius = BorderRadius.circular(NeoRadii.xl);
    final Color subtleBorder =
        semantic.border.withValues(alpha: NeoMetrics.borderAlphaSubtle);
    final Color defaultBorder =
        semantic.border.withValues(alpha: NeoMetrics.borderAlphaDefault);
    final Color hoverOverlay =
        semantic.textPrimary.withValues(alpha: NeoMetrics.hoverTintAlpha);
    final Color pressOverlay =
        semantic.textPrimary.withValues(alpha: NeoMetrics.pressTintAlpha);

    WidgetStateProperty<Color?> interactiveOverlay(Color base) {
      return WidgetStateProperty.resolveWith<Color?>((Set<WidgetState> states) {
        if (states.contains(WidgetState.pressed)) {
          return base.withValues(alpha: NeoMetrics.pressTintAlpha);
        }
        if (states.contains(WidgetState.hovered) ||
            states.contains(WidgetState.focused)) {
          return base.withValues(alpha: NeoMetrics.hoverTintAlpha);
        }
        return null;
      });
    }

    return ThemeData(
      useMaterial3: true,
      brightness: colorScheme.brightness,
      colorScheme: colorScheme,
      textTheme: textTheme,
      scaffoldBackgroundColor: semantic.background,
      dividerColor: semantic.divider,
      extensions: <ThemeExtension<dynamic>>[semantic],

      appBarTheme: AppBarTheme(
        backgroundColor: semantic.background,
        foregroundColor: semantic.textPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        titleTextStyle: textTheme.titleLarge,
        iconTheme: IconThemeData(color: semantic.textPrimary, size: 22),
      ),

      iconTheme: IconThemeData(
        color: semantic.textSecondary,
        size: 20,
      ),

      iconButtonTheme: IconButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll<Size>(
            Size(NeoMetrics.minTouchTarget, NeoMetrics.minTouchTarget),
          ),
          foregroundColor: WidgetStateProperty.resolveWith<Color?>(
            (Set<WidgetState> states) {
              if (states.contains(WidgetState.disabled)) {
                return semantic.disabled;
              }
              return semantic.textPrimary;
            },
          ),
          overlayColor: interactiveOverlay(semantic.textPrimary),
        ),
      ),

      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ButtonStyle(
          elevation: const WidgetStatePropertyAll<double>(0),
          minimumSize: const WidgetStatePropertyAll<Size>(
            Size(0, NeoMetrics.primaryButtonHeight),
          ),
          padding: const WidgetStatePropertyAll<EdgeInsetsGeometry>(
            EdgeInsets.symmetric(
              horizontal: NeoSpacing.xl,
              vertical: NeoSpacing.md,
            ),
          ),
          shape: const WidgetStatePropertyAll<OutlinedBorder>(StadiumBorder()),
          backgroundColor: WidgetStateProperty.resolveWith<Color?>(
            (Set<WidgetState> states) {
              if (states.contains(WidgetState.disabled)) {
                return semantic.surfaceContainer;
              }
              return semantic.surfaceHigh;
            },
          ),
          foregroundColor: WidgetStateProperty.resolveWith<Color?>(
            (Set<WidgetState> states) {
              if (states.contains(WidgetState.disabled)) {
                return semantic.disabled;
              }
              return semantic.textPrimary;
            },
          ),
          overlayColor: interactiveOverlay(semantic.primary),
          textStyle: WidgetStatePropertyAll<TextStyle?>(textTheme.labelLarge),
        ),
      ),

      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(
          elevation: const WidgetStatePropertyAll<double>(0),
          minimumSize: const WidgetStatePropertyAll<Size>(
            Size(0, NeoMetrics.primaryButtonHeight),
          ),
          padding: const WidgetStatePropertyAll<EdgeInsetsGeometry>(
            EdgeInsets.symmetric(
              horizontal: NeoSpacing.lg,
              vertical: NeoSpacing.md,
            ),
          ),
          shape: const WidgetStatePropertyAll<OutlinedBorder>(StadiumBorder()),
          backgroundColor: WidgetStateProperty.resolveWith<Color?>(
            (Set<WidgetState> states) {
              if (states.contains(WidgetState.disabled)) {
                return semantic.primary.withValues(alpha: 0.28);
              }
              if (states.contains(WidgetState.pressed)) {
                return Color.lerp(semantic.primary, semantic.onPrimary, 0.10);
              }
              return semantic.primary;
            },
          ),
          foregroundColor: WidgetStateProperty.resolveWith<Color?>(
            (Set<WidgetState> states) {
              if (states.contains(WidgetState.disabled)) {
                return semantic.onPrimary.withValues(alpha: 0.55);
              }
              return semantic.onPrimary;
            },
          ),
          overlayColor: interactiveOverlay(semantic.onPrimary),
          textStyle: WidgetStatePropertyAll<TextStyle?>(textTheme.labelLarge),
        ),
      ),

      outlinedButtonTheme: OutlinedButtonThemeData(
        style: ButtonStyle(
          elevation: const WidgetStatePropertyAll<double>(0),
          minimumSize: const WidgetStatePropertyAll<Size>(
            Size(0, NeoMetrics.secondaryButtonHeight),
          ),
          padding: const WidgetStatePropertyAll<EdgeInsetsGeometry>(
            EdgeInsets.symmetric(
              horizontal: NeoSpacing.lg,
              vertical: NeoSpacing.md,
            ),
          ),
          shape: const WidgetStatePropertyAll<OutlinedBorder>(StadiumBorder()),
          backgroundColor: WidgetStateProperty.resolveWith<Color?>(
            (Set<WidgetState> states) {
              if (states.contains(WidgetState.pressed)) {
                return semantic.surfaceContainer;
              }
              return Colors.transparent;
            },
          ),
          foregroundColor: WidgetStateProperty.resolveWith<Color?>(
            (Set<WidgetState> states) {
              if (states.contains(WidgetState.disabled)) {
                return semantic.disabled;
              }
              return semantic.textPrimary;
            },
          ),
          side: WidgetStateProperty.resolveWith<BorderSide?>(
            (Set<WidgetState> states) {
              if (states.contains(WidgetState.disabled)) {
                return BorderSide(
                  color: semantic.border.withValues(alpha: 0.2),
                );
              }
              if (states.contains(WidgetState.focused)) {
                return BorderSide(
                  color: semantic.primary,
                  width: NeoMetrics.focusedStroke,
                );
              }
              return BorderSide(color: defaultBorder);
            },
          ),
          overlayColor: interactiveOverlay(semantic.textPrimary),
          textStyle: WidgetStatePropertyAll<TextStyle?>(textTheme.labelLarge),
        ),
      ),

      textButtonTheme: TextButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll<Size>(
            Size(NeoMetrics.minTouchTarget, NeoMetrics.minTouchTarget),
          ),
          padding: const WidgetStatePropertyAll<EdgeInsetsGeometry>(
            EdgeInsets.symmetric(
              horizontal: NeoSpacing.md,
              vertical: NeoSpacing.sm,
            ),
          ),
          shape: WidgetStatePropertyAll<OutlinedBorder>(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(NeoRadii.defaultRadius),
            ),
          ),
          foregroundColor: WidgetStateProperty.resolveWith<Color?>(
            (Set<WidgetState> states) {
              if (states.contains(WidgetState.disabled)) {
                return semantic.disabled;
              }
              return semantic.primaryText;
            },
          ),
          overlayColor: WidgetStatePropertyAll<Color?>(hoverOverlay),
          textStyle: WidgetStatePropertyAll<TextStyle?>(textTheme.labelLarge),
        ),
      ),

      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: semantic.surface,
        hintStyle: textTheme.bodyMedium?.copyWith(color: semantic.textTertiary),
        labelStyle: textTheme.labelMedium,
        errorStyle: textTheme.labelMedium?.copyWith(color: semantic.error),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: NeoSpacing.lg,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: inputRadius,
          borderSide: BorderSide(color: subtleBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: inputRadius,
          borderSide: BorderSide(color: subtleBorder),
        ),
        disabledBorder: OutlineInputBorder(
          borderRadius: inputRadius,
          borderSide: BorderSide(
            color: semantic.border.withValues(alpha: 0.16),
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: inputRadius,
          borderSide: BorderSide(
            color: semantic.primary,
            width: NeoMetrics.focusedStroke,
          ),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: inputRadius,
          borderSide: BorderSide(color: semantic.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: inputRadius,
          borderSide: BorderSide(
            color: semantic.error,
            width: NeoMetrics.focusedStroke,
          ),
        ),
      ),

      cardTheme: CardThemeData(
        color: semantic.surfaceLow,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: cardRadius,
          side: BorderSide(color: semantic.divider),
        ),
      ),

      dialogTheme: DialogThemeData(
        backgroundColor: semantic.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: dialogRadius,
          side: BorderSide(color: subtleBorder),
        ),
        titleTextStyle: textTheme.headlineSmall,
        contentTextStyle: textTheme.bodyMedium,
      ),

      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: semantic.surfaceLow,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        modalElevation: 0,
        modalBarrierColor: Colors.black.withValues(
          alpha: colorScheme.brightness == Brightness.dark ? 0.62 : 0.34,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(NeoRadii.xl),
          ),
        ),
      ),

      pageTransitionsTheme: const PageTransitionsTheme(
        builders: <TargetPlatform, PageTransitionsBuilder>{
          TargetPlatform.android: CupertinoPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.windows: FadeUpwardsPageTransitionsBuilder(),
          TargetPlatform.linux: FadeUpwardsPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        },
      ),

      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        backgroundColor: colorScheme.brightness == Brightness.dark
            ? semantic.surfaceHigh
            : semantic.textPrimary,
        contentTextStyle: textTheme.bodyMedium?.copyWith(
          color: colorScheme.brightness == Brightness.dark
              ? semantic.textPrimary
              : semantic.surface,
        ),
        actionTextColor: colorScheme.brightness == Brightness.dark
            ? semantic.primary
            : NeoColors.darkPrimary,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(NeoRadii.md),
        ),
      ),

      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith<Color?>(
          (Set<WidgetState> states) {
            if (states.contains(WidgetState.disabled)) {
              return semantic.disabled;
            }
            if (states.contains(WidgetState.selected)) {
              return semantic.onPrimary;
            }
            return semantic.textSecondary;
          },
        ),
        trackColor: WidgetStateProperty.resolveWith<Color?>(
          (Set<WidgetState> states) {
            if (states.contains(WidgetState.disabled)) {
              return semantic.surfaceContainer;
            }
            if (states.contains(WidgetState.selected)) {
              return semantic.primary;
            }
            return semantic.surfaceHigh;
          },
        ),
        trackOutlineColor: WidgetStateProperty.resolveWith<Color?>(
          (Set<WidgetState> states) {
            if (states.contains(WidgetState.selected)) {
              return Colors.transparent;
            }
            return defaultBorder;
          },
        ),
      ),

      checkboxTheme: CheckboxThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(NeoRadii.xs),
        ),
        fillColor: WidgetStateProperty.resolveWith<Color?>(
          (Set<WidgetState> states) {
            if (states.contains(WidgetState.disabled)) {
              return semantic.surfaceContainer;
            }
            if (states.contains(WidgetState.selected)) {
              return semantic.primary;
            }
            return Colors.transparent;
          },
        ),
        checkColor: WidgetStatePropertyAll<Color?>(semantic.onPrimary),
        side: BorderSide(color: defaultBorder, width: 1.4),
      ),

      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith<Color?>(
          (Set<WidgetState> states) {
            if (states.contains(WidgetState.disabled)) {
              return semantic.disabled;
            }
            if (states.contains(WidgetState.selected)) {
              return semantic.primary;
            }
            return semantic.textSecondary;
          },
        ),
      ),

      dividerTheme: DividerThemeData(
        color: semantic.divider,
        thickness: NeoMetrics.hairlineStroke,
        space: NeoMetrics.hairlineStroke,
      ),

      splashColor: pressOverlay,
      highlightColor: hoverOverlay,
    );
  }
}
