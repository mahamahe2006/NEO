import 'package:flutter/material.dart';

import '../../core/theme/neo_spacing.dart';

/// Consistent NEO surface card with optional tap interaction and custom padding.
class NeoCard extends StatelessWidget {
  const NeoCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = NeoSpacing.cardPadding,
    this.borderColor,
    this.backgroundColor,
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  final Color? borderColor;
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;

    return Card(
      color: backgroundColor,
      clipBehavior: Clip.antiAlias,
      shape: borderColor != null
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(NeoSpacing.radiusLg),
              side: BorderSide(color: borderColor!),
            )
          : null,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(NeoSpacing.radiusLg),
        splashColor: colorScheme.primary.withValues(alpha: 0.08),
        child: Padding(
          padding: padding,
          child: child,
        ),
      ),
    );
  }
}
