/// Shared design tokens, asset paths, spacing, radii, and brand copy for NEO AI.
class NeoConstants {
  NeoConstants._();

  static const String appName = 'NEO AI';
  static const String launchLogoAssetPath = 'assets/images/neo_launch_logo.png';
  static const String emblemAssetPath = 'assets/images/neo_emblem.png';
  static const String emblemLightAssetPath = 'assets/images/neo_emblem_light.png';
  static const String glassOrbAssetPath = 'assets/images/neo_glass_orb.png';
  static const String glassOrbLightAssetPath =
      'assets/images/neo_glass_orb_light.png';
  static const String welcomeClusterDarkAssetPath =
      'assets/images/welcome_orb_cluster_dark.png';
  static const String welcomeClusterLightAssetPath =
      'assets/images/welcome_orb_cluster_light.png';

  // Legacy spacing tokens preserved for backward compatibility
  static const double gutterXs = NeoSpacing.xs;
  static const double gutterSm = NeoSpacing.sm;
  static const double gutterMd = NeoSpacing.lg;
  static const double gutterLg = NeoSpacing.xl;
  static const double gutterXl = NeoSpacing.xxl;
  static const double pageMargin = NeoSpacing.xl;

  // Legacy radius tokens preserved for backward compatibility
  static const double radiusSm = NeoRadii.sm;
  static const double radiusDefault = NeoRadii.defaultRadius;
  static const double radiusMd = NeoRadii.md;
  static const double radiusLg = NeoRadii.lg;
  static const double radiusXl = NeoRadii.xl;

  // Motion durations (synchronized with NeoMotion)
  static const Duration stateChangeDuration = Duration(milliseconds: 160);
  static const Duration surfaceEnterDuration = Duration(milliseconds: 220);
  static const Duration surfaceExitDuration = Duration(milliseconds: 180);
}

/// Standardized vertical and horizontal spacing scale for NEO AI.
class NeoSpacing {
  NeoSpacing._();

  static const double xxs = 2;
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
  static const double xxxl = 48;

  static const double screenHorizontal = 24;
  static const double screenVertical = 20;
  static const double cardPadding = 16;
  static const double compactPadding = 12;
}

/// Standardized corner radius hierarchy separating cards, inputs, and CTAs.
class NeoRadii {
  NeoRadii._();

  static const double xs = 6;
  static const double sm = 8;
  static const double defaultRadius = 12;
  static const double md = 16;
  static const double lg = 20;
  static const double xl = 24;
  static const double pill = 999;
}

/// Standardized interactive sizing, border stroke, and surface state alphas.
class NeoMetrics {
  NeoMetrics._();

  static const double minTouchTarget = 44;
  static const double iconButtonSize = 44;
  static const double primaryButtonHeight = 52;
  static const double secondaryButtonHeight = 48;

  static const double hairlineStroke = 1.0;
  static const double focusedStroke = 1.4;
  static const double indicatorStroke = 2.0;

  static const double borderAlphaSubtle = 0.28;
  static const double borderAlphaDefault = 0.42;
  static const double borderAlphaStrong = 0.65;

  static const double hoverTintAlpha = 0.06;
  static const double focusTintAlpha = 0.10;
  static const double pressTintAlpha = 0.12;
  static const double disabledAlpha = 0.38;
}
