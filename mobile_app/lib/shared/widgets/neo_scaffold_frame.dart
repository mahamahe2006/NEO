import 'package:flutter/material.dart';

import '../../core/constants/neo_constants.dart';

/// Shared mobile-first Stitch/Figma layout frame with subtle architectural hairline border.
class NeoScaffoldFrame extends StatelessWidget {
  const NeoScaffoldFrame({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(
      horizontal: NeoConstants.pageMargin,
      vertical: NeoConstants.gutterLg,
    ),
    this.useWarmLightGradient = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final bool useWarmLightGradient;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final bool isLight = Theme.of(context).brightness == Brightness.light;
    final double screenWidth = MediaQuery.sizeOf(context).width;
    final double frameInset = screenWidth < 380 ? 12 : 18;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: useWarmLightGradient && isLight
                    ? null
                    : colorScheme.surfaceContainerLowest,
                gradient: useWarmLightGradient && isLight
                    ? const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: <Color>[
                          Color(0xFFFAF4EC),
                          Color(0xFFFAF4EC),
                          Color(0xFFF3E3D3),
                        ],
                        stops: <double>[0.0, 0.5, 1.0],
                      )
                    : null,
              ),
              child: Stack(
                children: <Widget>[
                  Positioned.fill(
                    child: IgnorePointer(
                      child: Container(
                        margin: EdgeInsets.all(frameInset),
                        decoration: BoxDecoration(
                          borderRadius:
                              BorderRadius.circular(NeoConstants.radiusLg),
                          border: Border.all(
                            color: colorScheme.outlineVariant
                                .withValues(alpha: 0.45),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: padding,
                    child: child,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
