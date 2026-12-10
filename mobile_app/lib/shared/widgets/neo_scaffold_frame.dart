import 'package:flutter/material.dart';

import '../../core/constants/neo_constants.dart';

/// Shared mobile-first Stitch layout frame with subtle architectural hairline border.
class NeoScaffoldFrame extends StatelessWidget {
  const NeoScaffoldFrame({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(
      horizontal: NeoConstants.pageMargin,
      vertical: NeoConstants.gutterLg,
    ),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final double screenWidth = MediaQuery.sizeOf(context).width;
    final double frameMargin = screenWidth < 380 ? 8 : 14;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Container(
              margin: EdgeInsets.all(frameMargin),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(NeoConstants.radiusLg),
                border: Border.all(
                  color: colorScheme.outlineVariant.withValues(alpha: 0.45),
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: padding,
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
