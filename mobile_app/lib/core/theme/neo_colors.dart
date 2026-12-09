import 'package:flutter/material.dart';

/// Restrained, WCAG-conscious color tokens for NEO across Dark and Light themes.
class NeoColors {
  NeoColors._();

  // Brand AI Accents (restrained Violet, Blue, Cyan)
  static const Color violet = Color(0xFF7C5CFF);
  static const Color blue = Color(0xFF3B82F6);
  static const Color cyan = Color(0xFF22D3EE);

  // Dark surfaces (Deep Navy / Charcoal)
  static const Color darkBackground = Color(0xFF0B0F19);
  static const Color darkSurface = Color(0xFF121826);
  static const Color darkSurfaceElevated = Color(0xFF182032);
  static const Color darkSurfaceBright = Color(0xFF212B42);
  static const Color darkBorder = Color(0xFF26314A);
  static const Color darkTextPrimary = Color(0xFFF8FAFC);
  static const Color darkTextSecondary = Color(0xFF94A3B8);

  // Light surfaces (Clean Neutral)
  static const Color lightBackground = Color(0xFFF7F9FC);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightSurfaceElevated = Color(0xFFF0F4FA);
  static const Color lightSurfaceBright = Color(0xFFE6ECF5);
  static const Color lightBorder = Color(0xFFDCE3EE);
  static const Color lightTextPrimary = Color(0xFF0F172A);
  static const Color lightTextSecondary = Color(0xFF475569);

  // Semantic colors
  static const Color successDark = Color(0xFF34D399);
  static const Color successLight = Color(0xFF059669);
  static const Color warningDark = Color(0xFFFBBF24);
  static const Color warningLight = Color(0xFFD97706);
  static const Color errorDark = Color(0xFFF87171);
  static const Color errorLight = Color(0xFFDC2626);
  static const Color infoDark = Color(0xFF38BDF8);
  static const Color infoLight = Color(0xFF0284C7);
}
