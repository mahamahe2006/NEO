import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Inter-based typography scale with Tamil-friendly fallbacks.
class NeoTypography {
  NeoTypography._();

  static const List<String> _fallbacks = <String>[
    'Noto Sans Tamil',
    'Latha',
    'Roboto',
    'sans-serif',
  ];

  static TextTheme buildTextTheme({
    required Brightness brightness,
    required Color primaryColor,
    required Color secondaryColor,
  }) {
    final TextTheme base = brightness == Brightness.dark
        ? Typography.material2021().white
        : Typography.material2021().black;

    TextStyle inter(TextStyle style) {
      try {
        return GoogleFonts.inter(textStyle: style).copyWith(
          fontFamilyFallback: _fallbacks,
        );
      } catch (_) {
        return style.copyWith(fontFamilyFallback: _fallbacks);
      }
    }

    return base.copyWith(
      headlineMedium: inter(
        TextStyle(
          fontSize: 28,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.6,
          height: 1.2,
          color: primaryColor,
        ),
      ),
      headlineSmall: inter(
        TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
          height: 1.25,
          color: primaryColor,
        ),
      ),
      titleLarge: inter(
        TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
          height: 1.3,
          color: primaryColor,
        ),
      ),
      titleMedium: inter(
        TextStyle(
          fontSize: 15.5,
          fontWeight: FontWeight.w600,
          height: 1.35,
          color: primaryColor,
        ),
      ),
      bodyLarge: inter(
        TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w400,
          height: 1.5,
          color: primaryColor,
        ),
      ),
      bodyMedium: inter(
        TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w400,
          height: 1.45,
          color: secondaryColor,
        ),
      ),
      bodySmall: inter(
        TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w400,
          height: 1.4,
          color: secondaryColor,
        ),
      ),
      labelLarge: inter(
        TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
          color: primaryColor,
        ),
      ),
      labelMedium: inter(
        TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: secondaryColor,
        ),
      ),
    );
  }
}
