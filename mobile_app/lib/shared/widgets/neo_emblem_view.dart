import 'package:flutter/material.dart';

import '../../core/constants/neo_constants.dart';
import '../../core/theme/neo_colors.dart';

/// Displays the original sculpted obsidian & amber-gold 3D NEO AI logo asset
/// with smooth radial edge feathering so it blends cleanly on any surface.
class NeoEmblemView extends StatelessWidget {
  const NeoEmblemView({
    super.key,
    this.size = 112,
    this.glowIntensity = 0.28,
    this.showBorder = false,
    this.featherEdges = true,
    this.imageScale = 1.16,
  });

  final double size;
  final double glowIntensity;
  final bool showBorder;
  final bool featherEdges;
  final double imageScale;

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color ringColor = NeoColors.accentTextFor(context);
    final String assetPath = isDark
        ? NeoConstants.emblemAssetPath
        : NeoConstants.emblemLightAssetPath;

    Widget artwork = Transform.scale(
      scale: imageScale,
      child: Image.asset(
        assetPath,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.high,
        errorBuilder: (_, _, _) => Icon(
          Icons.diamond_rounded,
          size: size * 0.45,
          color: ringColor,
        ),
      ),
    );

    if (featherEdges) {
      artwork = ShaderMask(
        shaderCallback: (Rect bounds) {
          return const RadialGradient(
            colors: <Color>[
              Colors.white,
              Colors.white,
              Colors.transparent,
            ],
            stops: <double>[0.0, 0.56, 0.94],
          ).createShader(bounds);
        },
        blendMode: BlendMode.dstIn,
        child: artwork,
      );
    }

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: showBorder
            ? (isDark
                ? const Color(0xFF141215).withValues(alpha: 0.72)
                : NeoColors.lightSurfaceContainer.withValues(alpha: 0.65))
            : Colors.transparent,
        border: showBorder
            ? Border.all(
                color: isDark
                    ? NeoColors.accentAmber.withValues(alpha: 0.52)
                    : NeoColors.lightOutlineVariant.withValues(alpha: 0.75),
                width: isDark ? 1.5 : 1,
              )
            : null,
        boxShadow: glowIntensity > 0
            ? <BoxShadow>[
                BoxShadow(
                  color: (isDark ? NeoColors.accentAmber : NeoColors.lightPrimary)
                      .withValues(
                    alpha: isDark ? glowIntensity : glowIntensity * 0.35,
                  ),
                  blurRadius: size * 0.34,
                  spreadRadius: size * 0.02,
                ),
              ]
            : null,
      ),
      clipBehavior: Clip.antiAlias,
      child: artwork,
    );
  }
}
