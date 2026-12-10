import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Typography scale matching the Stitch design system:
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

  static TextTheme buildTextTheme({
    required Brightness brightness,
    required Color onSurface,
    required Color onSurfaceVariant,
  }) {
    final TextTheme base = brightness == Brightness.dark
        ? Typography.material2021().white
        : Typography.material2021().black;

    return base.copyWith(
      displaySmall: displayFont(
        TextStyle(
          fontSize: 30,
          fontWeight: FontWeight.w700,
          height: 36 / 30,
          letterSpacing: -0.4,
          color: onSurface,
        ),
      ),
      headlineMedium: displayFont(
        TextStyle(
          fontSize: 26,
          fontWeight: FontWeight.w600,
          height: 32 / 26,
          letterSpacing: -0.25,
          color: onSurface,
        ),
      ),
      headlineSmall: displayFont(
        TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w600,
          height: 26 / 20,
          letterSpacing: -0.15,
          color: onSurface,
        ),
      ),
      titleMedium: bodyFont(
        TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          height: 22 / 16,
          letterSpacing: 0,
          color: onSurface,
        ),
      ),
      bodyLarge: bodyFont(
        TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w400,
          height: 22 / 15,
          color: onSurface,
        ),
      ),
      bodyMedium: bodyFont(
        TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w400,
          height: 20 / 14,
          color: onSurfaceVariant,
        ),
      ),
      bodySmall: bodyFont(
        TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w400,
          height: 18 / 13,
          letterSpacing: 0.1,
          color: onSurfaceVariant,
        ),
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
      labelMedium: bodyFont(
        TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          height: 16 / 12,
          letterSpacing: 0.4,
          color: onSurfaceVariant,
        ),
      ),
      labelSmall: monoFont(
        TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          height: 16 / 12,
          letterSpacing: 0.2,
          color: onSurfaceVariant,
        ),
      ),
    );
  }
}
