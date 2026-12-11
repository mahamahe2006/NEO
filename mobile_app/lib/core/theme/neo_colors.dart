import 'package:flutter/material.dart';

/// Exact color tokens from the Stitch "NEO AI — Obsidian Amber" design system.
class NeoColors {
  NeoColors._();

  // Core Amber Accents
  static const Color accentAmber = Color(0xFFF5B041);
  static const Color accentAmberDeep = Color(0xFFE69A28);

  // Dark Mode (Default)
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
  static const Color darkOutline = Color(0xFF8C8478);
  static const Color darkOutlineVariant = Color(0xFF322D35);
  static const Color darkError = Color(0xFFFFB4AB);
  static const Color darkOnError = Color(0xFF690005);
  static const Color darkErrorContainer = Color(0xFF93000A);

  // Semantic feedback
  static const Color success = Color(0xFF4ADE80);
  static const Color warning = Color(0xFFFBBF24);

  // Light Mode counterpart (Figma "Wabi" tokens from 22:984 Design System)
  static const Color lightPrimary = Color(0xFFD88A17);
  static const Color lightOnPrimary = Color(0xFF211503);
  static const Color lightPrimaryContainer = Color(0xFFB36E00);
  static const Color lightAccentText = Color(0xFF995408);
  static const Color lightBackground = Color(0xFFFAF4EC);
  static const Color lightBackgroundWarmBottom = Color(0xFFF3E3D3);
  static const Color lightSurfaceLow = Color(0xFFFFFAF3);
  static const Color lightSurfaceContainer = Color(0xFFFFFFFF);
  static const Color lightSurfaceHigh = Color(0xFFF2E7D8);
  static const Color lightOnSurface = Color(0xFF1E1B18);
  static const Color lightOnSurfaceVariant = Color(0xFF655D56);
  static const Color lightOutline = Color(0xFF8C8478);
  static const Color lightOutlineVariant = Color(0xFFD5C7B6);
  static const Color lightError = Color(0xFFA12C25);

  /// Accessible amber highlight color for text/icons per active brightness.
  static Color accentTextFor(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? darkPrimary
          : lightAccentText;
}
