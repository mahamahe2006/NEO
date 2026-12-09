import 'package:flutter/material.dart';

import '../../core/theme/neo_colors.dart';
import '../../core/theme/neo_spacing.dart';

/// Semantic tone for status badges across NEO.
enum NeoStatusTone {
  neutral,
  info,
  success,
  warning,
  error,
}

/// Compact semantic badge showing connection, permission, or task states.
class NeoStatusChip extends StatelessWidget {
  const NeoStatusChip({
    super.key,
    required this.label,
    this.tone = NeoStatusTone.neutral,
    this.icon,
    this.onTap,
  });

  final String label;
  final NeoStatusTone tone;
  final IconData? icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final ColorScheme colorScheme = Theme.of(context).colorScheme;

    final Color accent = switch (tone) {
      NeoStatusTone.success =>
        isDark ? NeoColors.successDark : NeoColors.successLight,
      NeoStatusTone.warning =>
        isDark ? NeoColors.warningDark : NeoColors.warningLight,
      NeoStatusTone.error => isDark ? NeoColors.errorDark : NeoColors.errorLight,
      NeoStatusTone.info => isDark ? NeoColors.infoDark : NeoColors.infoLight,
      NeoStatusTone.neutral => colorScheme.onSurfaceVariant,
    };

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(NeoSpacing.radiusPill),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(NeoSpacing.radiusPill),
          border: Border.all(color: accent.withValues(alpha: 0.28)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (icon != null) ...<Widget>[
              Icon(icon, size: 13, color: accent),
              const SizedBox(width: 5),
            ] else ...<Widget>[
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: accent,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}
