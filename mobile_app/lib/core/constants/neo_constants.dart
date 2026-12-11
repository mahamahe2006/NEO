/// Shared design tokens, asset paths, and brand copy for NEO AI.
class NeoConstants {
  NeoConstants._();

  static const String appName = 'NEO AI';
  static const String emblemAssetPath = 'assets/images/neo_emblem.png';
  static const String emblemLightAssetPath = 'assets/images/neo_emblem_light.png';
  static const String glassOrbAssetPath = 'assets/images/neo_glass_orb.png';
  static const String glassOrbLightAssetPath =
      'assets/images/neo_glass_orb_light.png';
  static const String welcomeClusterDarkAssetPath =
      'assets/images/welcome_orb_cluster_dark.png';
  static const String welcomeClusterLightAssetPath =
      'assets/images/welcome_orb_cluster_light.png';

  // Spacing scale from ai_assistant_design_system.md
  static const double gutterXs = 4;
  static const double gutterSm = 8;
  static const double gutterMd = 16;
  static const double gutterLg = 24;
  static const double gutterXl = 32;
  static const double pageMargin = 24;

  // Radii
  static const double radiusSm = 8;
  static const double radiusDefault = 12;
  static const double radiusMd = 16;
  static const double radiusLg = 20;
  static const double radiusXl = 24;

  // Motion durations
  static const Duration stateChangeDuration = Duration(milliseconds: 120);
  static const Duration surfaceEnterDuration = Duration(milliseconds: 260);
  static const Duration surfaceExitDuration = Duration(milliseconds: 160);
}
