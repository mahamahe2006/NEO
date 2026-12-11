import 'package:flutter/material.dart';

import '../../core/constants/neo_constants.dart';
import '../../core/theme/neo_colors.dart';

/// Displays the original sculpted obsidian & amber-gold 3D NEO AI logo asset
/// with an optional subtle golden glow.
class NeoEmblemView extends StatelessWidget {
  const NeoEmblemView({
    super.key,
    this.size = 112,
    this.glowIntensity = 0.28,
    this.showBorder = false,
  });

  final double size;
  final double glowIntensity;
  final bool showBorder;

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color ringColor = NeoColors.accentTextFor(context);
    final String assetPath = isDark
        ? NeoConstants.emblemAssetPath
        : NeoConstants.emblemLightAssetPath;

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: isDark ? const Color(0xFF141215) : NeoColors.lightSurfaceContainer,
        border: showBorder
            ? Border.all(
                color: isDark
                    ? NeoColors.accentAmber.withValues(alpha: 0.6)
                    : NeoColors.lightOutlineVariant,
                width: isDark ? 2 : 1,
              )
            : null,
        boxShadow: glowIntensity > 0
            ? <BoxShadow>[
                BoxShadow(
                  color: (isDark ? NeoColors.accentAmber : NeoColors.lightPrimary)
                      .withValues(
                    alpha: isDark ? glowIntensity : glowIntensity * 0.45,
                  ),
                  blurRadius: size * 0.34,
                  spreadRadius: size * 0.02,
                ),
              ]
            : null,
      ),
      clipBehavior: Clip.antiAlias,
      child: Transform.scale(
        scale: 1.16,
        child: Image.asset(
          assetPath,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => Icon(
            Icons.diamond_rounded,
            size: size * 0.45,
            color: ringColor,
          ),
        ),
      ),
    );
  }
}
