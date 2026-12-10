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
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0xFF141215),
        border: showBorder
            ? Border.all(
                color: NeoColors.accentAmber.withValues(alpha: 0.6),
                width: 2,
              )
            : null,
        boxShadow: glowIntensity > 0
            ? <BoxShadow>[
                BoxShadow(
                  color: NeoColors.accentAmber.withValues(alpha: glowIntensity),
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
          NeoConstants.emblemAssetPath,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => Icon(
            Icons.diamond_rounded,
            size: size * 0.45,
            color: NeoColors.accentAmber,
          ),
        ),
      ),
    );
  }
}
