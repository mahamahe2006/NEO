import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'neo_colors.dart';

/// Typography scale for NEO AI:
/// Wix Madefor Display for headlines, Instrument Sans for body/inputs/labels,
/// and Spline Sans Mono for technical metadata.
class NeoTypography {
  NeoTypography._();

  static TextStyle displayFont(TextStyle base) {
    try {
      return GoogleFonts.wixMadeforDisplay(textStyle: base);
    } catch (_) {
      return base;
    }
  }

  static TextStyle bodyFont(TextStyle base) {
    try {
      return GoogleFonts.instrumentSans(textStyle: base);
    } catch (_) {
      return base;
    }
  }

  static TextStyle monoFont(TextStyle base) {
    try {
      return GoogleFonts.splineSansMono(textStyle: base);
    } catch (_) {
      return base;
    }
  }

  /// Named semantic TextStyles matching the standardized hierarchy:
  /// Display (32), Heading 1 (28), Heading 2 (22), Heading 3 (18),
  /// Body Large (16), Body (14), Caption (12), Metadata (11).
  static TextStyle display({required Color color}) => displayFont(
    TextStyle(
      fontSize: 32,
      fontWeight: FontWeight.w700,
      height: 38 / 32,
      letterSpacing: -0.5,
      color: color,
    ),
  );

  static TextStyle heading1({required Color color}) => displayFont(
    TextStyle(
      fontSize: 28,
      fontWeight: FontWeight.w600,
      height: 34 / 28,
      letterSpacing: -0.35,
      color: color,
    ),
  );

  static TextStyle heading2({required Color color}) => displayFont(
    TextStyle(
      fontSize: 22,
      fontWeight: FontWeight.w600,
      height: 28 / 22,
      letterSpacing: -0.2,
      color: color,
    ),
  );

  static TextStyle heading3({required Color color}) => bodyFont(
    TextStyle(
      fontSize: 18,
      fontWeight: FontWeight.w600,
      height: 24 / 18,
      letterSpacing: -0.1,
      color: color,
    ),
  );

  static TextStyle bodyLarge({required Color color}) => bodyFont(
    TextStyle(
      fontSize: 16,
      fontWeight: FontWeight.w400,
      height: 24 / 16,
      letterSpacing: 0,
      color: color,
    ),
  );

  static TextStyle body({required Color color}) => bodyFont(
    TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w400,
      height: 20 / 14,
      letterSpacing: 0,
      color: color,
    ),
  );

  static TextStyle caption({required Color color}) => bodyFont(
    TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w500,
      height: 16 / 12,
      letterSpacing: 0.2,
      color: color,
    ),
  );

  static TextStyle metadata({required Color color}) => monoFont(
    TextStyle(
      fontSize: 11,
      fontWeight: FontWeight.w500,
      height: 15 / 11,
      letterSpacing: 0.3,
      color: color,
    ),
  );

  static TextTheme buildTextTheme({
    required Brightness brightness,
    required Color onSurface,
    required Color onSurfaceVariant,
    Color? tertiary,
  }) {
    final Color mutedTertiary =
        tertiary ?? onSurfaceVariant.withValues(alpha: 0.85);
    final TextTheme base = brightness == Brightness.dark
        ? Typography.material2021().white
        : Typography.material2021().black;

    return base.copyWith(
      displayLarge: display(color: onSurface),
      displayMedium: heading1(color: onSurface),
      displaySmall: displayFont(
        TextStyle(
          fontSize: 30,
          fontWeight: FontWeight.w600,
          height: 36 / 30,
          letterSpacing: -0.4,
          color: onSurface,
        ),
      ),
      headlineLarge: heading1(color: onSurface),
      headlineMedium: displayFont(
        TextStyle(
          fontSize: 24,
          fontWeight: FontWeight.w600,
          height: 30 / 24,
          letterSpacing: -0.25,
          color: onSurface,
        ),
      ),
      headlineSmall: heading2(color: onSurface),
      titleLarge: heading3(color: onSurface),
      titleMedium: bodyFont(
        TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          height: 22 / 16,
          letterSpacing: 0,
          color: onSurface,
        ),
      ),
      titleSmall: bodyFont(
        TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          height: 20 / 14,
          letterSpacing: 0,
          color: onSurface,
        ),
      ),
      bodyLarge: bodyLarge(color: onSurface),
      bodyMedium: body(color: onSurfaceVariant),
      bodySmall: caption(color: onSurfaceVariant).copyWith(
        fontWeight: FontWeight.w400,
      ),
      labelLarge: bodyFont(
        TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          height: 20 / 15,
          letterSpacing: 0.1,
          color: onSurface,
        ),
      ),
      labelMedium: caption(color: onSurfaceVariant),
      labelSmall: metadata(color: mutedTertiary),
    );
  }
}

/// Convenient context-aware typography accessors built from [NeoColors.of].
extension NeoTypographyContext on BuildContext {
  TextTheme get neoTextTheme => Theme.of(this).textTheme;

  TextStyle get displayStyle =>
      neoTextTheme.displayLarge ??
      NeoTypography.display(color: NeoColors.of(this).textPrimary);

  TextStyle get heading1Style =>
      neoTextTheme.headlineLarge ??
      NeoTypography.heading1(color: NeoColors.of(this).textPrimary);

  TextStyle get heading2Style =>
      neoTextTheme.headlineSmall ??
      NeoTypography.heading2(color: NeoColors.of(this).textPrimary);

  TextStyle get heading3Style =>
      neoTextTheme.titleLarge ??
      NeoTypography.heading3(color: NeoColors.of(this).textPrimary);

  TextStyle get bodyLargeStyle =>
      neoTextTheme.bodyLarge ??
      NeoTypography.bodyLarge(color: NeoColors.of(this).textPrimary);

  TextStyle get bodyStyle =>
      neoTextTheme.bodyMedium ??
      NeoTypography.body(color: NeoColors.of(this).textSecondary);

  TextStyle get captionStyle =>
      neoTextTheme.labelMedium ??
      NeoTypography.caption(color: NeoColors.of(this).textSecondary);

  TextStyle get metadataStyle =>
      neoTextTheme.labelSmall ??
      NeoTypography.metadata(color: NeoColors.of(this).textTertiary);
}
