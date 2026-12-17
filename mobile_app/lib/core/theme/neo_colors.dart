import 'package:flutter/material.dart';

/// Semantic color theme extension providing tonal & accessible tokens
/// for Obsidian-Amber Dark and Wabi Warm Light modes.
@immutable
class NeoSemanticColors extends ThemeExtension<NeoSemanticColors> {
  const NeoSemanticColors({
    required this.background,
    required this.surface,
    required this.surfaceLow,
    required this.surfaceContainer,
    required this.surfaceHigh,
    required this.primary,
    required this.onPrimary,
    required this.primaryText,
    required this.secondary,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.border,
    required this.divider,
    required this.success,
    required this.warning,
    required this.error,
    required this.disabled,
    required this.scrim,
  });

  const NeoSemanticColors.dark()
    : background = NeoColors.darkBackground,
      surface = NeoColors.darkSurfaceContainer,
      surfaceLow = NeoColors.darkSurfaceLow,
      surfaceContainer = NeoColors.darkSurfaceContainer,
      surfaceHigh = NeoColors.darkSurfaceHigh,
      primary = NeoColors.darkPrimary,
      onPrimary = NeoColors.darkOnPrimary,
      primaryText = NeoColors.darkPrimary,
      secondary = NeoColors.darkSecondary,
      textPrimary = NeoColors.darkOnSurface,
      textSecondary = NeoColors.darkOnSurfaceVariant,
      textTertiary = NeoColors.darkTextTertiary,
      border = NeoColors.darkOutlineVariant,
      divider = NeoColors.darkDivider,
      success = NeoColors.success,
      warning = NeoColors.warning,
      error = NeoColors.darkError,
      disabled = NeoColors.darkDisabled,
      scrim = NeoColors.darkBackground;

  const NeoSemanticColors.light()
    : background = NeoColors.lightBackground,
      surface = NeoColors.lightSurfaceContainer,
      surfaceLow = NeoColors.lightSurfaceLow,
      surfaceContainer = NeoColors.lightSurfaceHigh,
      surfaceHigh = NeoColors.lightSurfaceHigh,
      primary = NeoColors.lightPrimary,
      onPrimary = NeoColors.lightOnPrimary,
      primaryText = NeoColors.lightAccentText,
      secondary = NeoColors.lightSecondary,
      textPrimary = NeoColors.lightOnSurface,
      textSecondary = NeoColors.lightOnSurfaceVariant,
      textTertiary = NeoColors.lightTextTertiary,
      border = NeoColors.lightOutlineVariant,
      divider = NeoColors.lightDivider,
      success = NeoColors.lightSuccess,
      warning = NeoColors.lightWarning,
      error = NeoColors.lightError,
      disabled = NeoColors.lightDisabled,
      scrim = NeoColors.lightOnSurface;

  final Color background;
  final Color surface;
  final Color surfaceLow;
  final Color surfaceContainer;
  final Color surfaceHigh;
  final Color primary;
  final Color onPrimary;
  final Color primaryText;
  final Color secondary;
  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;
  final Color border;
  final Color divider;
  final Color success;
  final Color warning;
  final Color error;
  final Color disabled;
  final Color scrim;

  @override
  NeoSemanticColors copyWith({
    Color? background,
    Color? surface,
    Color? surfaceLow,
    Color? surfaceContainer,
    Color? surfaceHigh,
    Color? primary,
    Color? onPrimary,
    Color? primaryText,
    Color? secondary,
    Color? textPrimary,
    Color? textSecondary,
    Color? textTertiary,
    Color? border,
    Color? divider,
    Color? success,
    Color? warning,
    Color? error,
    Color? disabled,
    Color? scrim,
  }) {
    return NeoSemanticColors(
      background: background ?? this.background,
      surface: surface ?? this.surface,
      surfaceLow: surfaceLow ?? this.surfaceLow,
      surfaceContainer: surfaceContainer ?? this.surfaceContainer,
      surfaceHigh: surfaceHigh ?? this.surfaceHigh,
      primary: primary ?? this.primary,
      onPrimary: onPrimary ?? this.onPrimary,
      primaryText: primaryText ?? this.primaryText,
      secondary: secondary ?? this.secondary,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textTertiary: textTertiary ?? this.textTertiary,
      border: border ?? this.border,
      divider: divider ?? this.divider,
      success: success ?? this.success,
      warning: warning ?? this.warning,
      error: error ?? this.error,
      disabled: disabled ?? this.disabled,
      scrim: scrim ?? this.scrim,
    );
  }

  @override
  NeoSemanticColors lerp(covariant ThemeExtension<NeoSemanticColors>? other, double t) {
    if (other is! NeoSemanticColors) {
      return this;
    }
    return NeoSemanticColors(
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceLow: Color.lerp(surfaceLow, other.surfaceLow, t)!,
      surfaceContainer: Color.lerp(surfaceContainer, other.surfaceContainer, t)!,
      surfaceHigh: Color.lerp(surfaceHigh, other.surfaceHigh, t)!,
      primary: Color.lerp(primary, other.primary, t)!,
      onPrimary: Color.lerp(onPrimary, other.onPrimary, t)!,
      primaryText: Color.lerp(primaryText, other.primaryText, t)!,
      secondary: Color.lerp(secondary, other.secondary, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textTertiary: Color.lerp(textTertiary, other.textTertiary, t)!,
      border: Color.lerp(border, other.border, t)!,
      divider: Color.lerp(divider, other.divider, t)!,
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      error: Color.lerp(error, other.error, t)!,
      disabled: Color.lerp(disabled, other.disabled, t)!,
      scrim: Color.lerp(scrim, other.scrim, t)!,
    );
  }
}

/// Exact color tokens from the Stitch "NEO AI — Obsidian Amber" & Wabi Light design system.
class NeoColors {
  NeoColors._();

  // Core Amber Accents
  static const Color accentAmber = Color(0xFFF5B041);
  static const Color accentAmberDeep = Color(0xFFE69A28);

  // Dark Mode (Obsidian-Amber)
  static const Color darkPrimary = Color(0xFFF5B041);
  static const Color darkOnPrimary = Color(0xFF1C1304);
  static const Color darkPrimaryContainer = Color(0xFFE69A28);
  static const Color darkOnPrimaryContainer = Color(0xFF140D02);
  static const Color darkSecondary = Color(0xFFD8C4A8);
  static const Color darkOnSecondary = Color(0xFF3B2E1A);
  static const Color darkSecondaryContainer = Color(0xFF53442F);
  static const Color darkOnSecondaryContainer = Color(0xFFF5E0C2);
  static const Color darkBackground = Color(0xFF0E0D10);
  static const Color darkSurfaceLowest = Color(0xFF0E0D10);
  static const Color darkSurfaceLow = Color(0xFF161418);
  static const Color darkSurfaceContainer = Color(0xFF1D1A1F);
  static const Color darkSurfaceHigh = Color(0xFF262228);
  static const Color darkSurfaceHighest = Color(0xFF302B33);
  static const Color darkOnSurface = Color(0xFFF4EFE6);
  static const Color darkOnSurfaceVariant = Color(0xFFB8B0A4);
  static const Color darkTextTertiary = Color(0xFF8C8478);
  static const Color darkOutline = Color(0xFF8C8478);
  static const Color darkOutlineVariant = Color(0xFF322D35);
  static const Color darkDivider = Color(0xFF27232A);
  static const Color darkDisabled = Color(0x5CF4EFE6);
  static const Color darkError = Color(0xFFFFB4AB);
  static const Color darkOnError = Color(0xFF690005);
  static const Color darkErrorContainer = Color(0xFF93000A);

  // Semantic feedback (Dark defaults preserved, plus high-contrast Light variants)
  static const Color success = Color(0xFF4ADE80);
  static const Color warning = Color(0xFFFBBF24);
  static const Color lightSuccess = Color(0xFF15803D);
  static const Color lightWarning = Color(0xFFB45309);

  // Light Mode counterpart (Wabi Light Design System)
  static const Color lightPrimary = Color(0xFFD88A17);
  static const Color lightOnPrimary = Color(0xFF211503);
  static const Color lightPrimaryContainer = Color(0xFFB36E00);
  static const Color lightAccentText = Color(0xFF995408);
  static const Color lightSecondary = Color(0xFF6F5B40);
  static const Color lightBackground = Color(0xFFFAF4EC);
  static const Color lightBackgroundWarmBottom = Color(0xFFF3E3D3);
  static const Color lightSurfaceLow = Color(0xFFFFFAF3);
  static const Color lightSurfaceContainer = Color(0xFFFFFFFF);
  static const Color lightSurfaceHigh = Color(0xFFF2E7D8);
  static const Color lightOnSurface = Color(0xFF1E1B18);
  static const Color lightOnSurfaceVariant = Color(0xFF655D56);
  static const Color lightTextTertiary = Color(0xFF7B7268);
  static const Color lightOutline = Color(0xFF8C8478);
  static const Color lightOutlineVariant = Color(0xFFD5C7B6);
  static const Color lightDivider = Color(0xFFE7DDD0);
  static const Color lightDisabled = Color(0x5C1E1B18);
  static const Color lightError = Color(0xFFA12C25);

  /// Resolves the active [NeoSemanticColors] palette for [context].
  static NeoSemanticColors of(BuildContext context) {
    final NeoSemanticColors? ext =
        Theme.of(context).extension<NeoSemanticColors>();
    if (ext != null) {
      return ext;
    }
    return Theme.of(context).brightness == Brightness.dark
        ? const NeoSemanticColors.dark()
        : const NeoSemanticColors.light();
  }

  /// Accessible amber/bronze highlight color for text and icons per active brightness.
  static Color accentTextFor(BuildContext context) => of(context).primaryText;
}
