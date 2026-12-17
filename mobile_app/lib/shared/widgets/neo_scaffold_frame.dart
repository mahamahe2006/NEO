import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/constants/neo_constants.dart';
import '../../core/theme/neo_colors.dart';

/// Shared responsive breakpoints keeping mobile app layout primary while
/// expanding gracefully on tablet and laptop screens.
class NeoBreakpoints {
  NeoBreakpoints._();

  static const double tablet = 600;
  static const double laptop = 960;

  static bool isMobile(double width) => width < tablet;
  static bool isTablet(double width) => width >= tablet && width < laptop;
  static bool isLaptop(double width) => width >= laptop;
}

/// Shared responsive layout frame with full-bleed Obsidian Dark / Wabi Warm
/// Light backdrop and adaptive width constraints across mobile, tablet, and laptop.
class NeoScaffoldFrame extends StatelessWidget {
  const NeoScaffoldFrame({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(
      horizontal: NeoConstants.pageMargin,
      vertical: NeoConstants.gutterLg,
    ),
    this.useWarmLightGradient = false,
    this.laptopMaxWidth = 1080,
    this.tabletMaxWidth = 580,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final bool useWarmLightGradient;
  final double laptopMaxWidth;
  final double tabletMaxWidth;

  @override
  Widget build(BuildContext context) {
    final NeoSemanticColors colors = NeoColors.of(context);
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final bool isLight = Theme.of(context).brightness == Brightness.light;
    final double screenWidth = MediaQuery.sizeOf(context).width;
    final bool laptop = NeoBreakpoints.isLaptop(screenWidth);
    final bool tablet = NeoBreakpoints.isTablet(screenWidth);

    final double resolvedMaxWidth = laptop
        ? math.min(laptopMaxWidth, screenWidth - 48)
        : (tablet ? math.min(tabletMaxWidth, screenWidth - 32) : screenWidth);
    final double frameInset = laptop ? 18 : (screenWidth < 380 ? 10 : 14);

    return Scaffold(
      backgroundColor: colors.background,
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: BoxDecoration(
          color: useWarmLightGradient && isLight
              ? null
              : colors.background,
          gradient: useWarmLightGradient && isLight
              ? const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: <Color>[
                    NeoColors.lightBackground,
                    NeoColors.lightBackground,
                    NeoColors.lightBackgroundWarmBottom,
                  ],
                  stops: <double>[0.0, 0.5, 1.0],
                )
              : null,
        ),
        child: Stack(
          children: <Widget>[
            // Subtle ambient golden aura on wide tablet/laptop viewports
            if (!isLight && (tablet || laptop))
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: const Alignment(0.25, -0.35),
                        radius: 1.15,
                        colors: <Color>[
                          NeoColors.accentAmber.withValues(alpha: 0.05),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: resolvedMaxWidth),
                  child: Stack(
                    children: <Widget>[
                      if (!NeoBreakpoints.isMobile(screenWidth))
                        Positioned.fill(
                          child: IgnorePointer(
                            child: Container(
                              margin: EdgeInsets.all(frameInset),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(
                                  NeoConstants.radiusLg,
                                ),
                                border: Border.all(
                                  color: colorScheme.outlineVariant
                                      .withValues(alpha: 0.38),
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
          ],
        ),
      ),
    );
  }
}
