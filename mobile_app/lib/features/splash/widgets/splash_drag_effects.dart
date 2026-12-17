import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Paints the theme-aware vertical tether guide line between the bottom ring
/// and the sculpted "N" emblem during upward drag, plus the full-screen radial
/// energy ripple expanding from the "N" emblem center upon edge contact.
class SplashTetherAndRipplePainter extends CustomPainter {
  SplashTetherAndRipplePainter({
    required this.isDark,
    required this.tetherOpacity,
    required this.dragProgress,
    required this.orbCenter,
    required this.anchorCenter,
    required this.emblemCenter,
    required this.emblemBottomEdgeY,
    required this.rippleProgress,
  });

  final bool isDark;
  final double tetherOpacity;
  final double dragProgress;
  final Offset? orbCenter;
  final Offset? anchorCenter;
  final Offset? emblemCenter;
  final double? emblemBottomEdgeY;
  final double rippleProgress;

  @override
  void paint(Canvas canvas, Size size) {
    final Color primaryGlow = isDark
        ? const Color(0xFFF59E0B)
        : const Color(0xFFD4AF37);
    final Color brightGlow = isDark
        ? const Color(0xFFFBBF24)
        : const Color(0xFFE6C280);

    // 1. Subtle vertical tether guide line while dragging / launching upward.
    if (tetherOpacity > 0.005 &&
        anchorCenter != null &&
        orbCenter != null &&
        emblemBottomEdgeY != null) {
      final Offset start = Offset(anchorCenter!.dx, anchorCenter!.dy);
      final Offset target = Offset(anchorCenter!.dx, emblemBottomEdgeY!);
      final double clampedAlpha = tetherOpacity.clamp(0.0, 1.0);

      final Paint guideHaloPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6.0 + (4.0 * dragProgress)
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6)
        ..shader = LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: <Color>[
            primaryGlow.withValues(alpha: 0.08 * clampedAlpha),
            brightGlow.withValues(
              alpha: (0.28 + (0.24 * dragProgress)) * clampedAlpha,
            ),
          ],
        ).createShader(Rect.fromPoints(start, target));
      canvas.drawLine(start, target, guideHaloPaint);

      final Paint guideLinePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6 + (0.8 * dragProgress)
        ..strokeCap = StrokeCap.round
        ..shader = LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: <Color>[
            primaryGlow.withValues(alpha: 0.14 * clampedAlpha),
            brightGlow.withValues(
              alpha: (0.45 + (0.4 * dragProgress)) * clampedAlpha,
            ),
          ],
        ).createShader(Rect.fromPoints(start, orbCenter!));
      canvas.drawLine(start, orbCenter!, guideLinePaint);

      // Subtle magnetic destination arc near the bottom edge of the "N" emblem.
      final double targetAlpha =
          (0.18 + (0.52 * dragProgress)) * clampedAlpha;
      canvas.drawCircle(
        target,
        4.0 + (4.0 * dragProgress),
        Paint()..color = brightGlow.withValues(alpha: targetAlpha * 0.45),
      );
    }

    // 2. Full-screen radial energy ripple expanding outward from "N" emblem center.
    if (rippleProgress > 0.001 && emblemCenter != null) {
      final double eased = Curves.easeOutCubic.transform(
        rippleProgress.clamp(0.0, 1.0),
      );
      final double maxRadius = _farthestCornerDistance(emblemCenter!, size);
      final double radius = math.max(16.0, maxRadius * eased);
      final double fadeOut = (1.0 - eased * 0.55).clamp(0.0, 1.0);

      // Translucent radial fill wave.
      final Paint fillPaint = Paint()
        ..shader = RadialGradient(
          colors: <Color>[
            brightGlow.withValues(alpha: (isDark ? 0.24 : 0.20) * fadeOut),
            primaryGlow.withValues(alpha: (isDark ? 0.14 : 0.12) * fadeOut),
            Colors.transparent,
          ],
          stops: const <double>[0.0, 0.65, 1.0],
        ).createShader(Rect.fromCircle(center: emblemCenter!, radius: radius));
      canvas.drawCircle(emblemCenter!, radius, fillPaint);

      // Crisp leading shockwave ring.
      final double ringStroke = 2.6 * (1.0 - (eased * 0.65)).clamp(0.2, 1.0);
      canvas.drawCircle(
        emblemCenter!,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = ringStroke
          ..color = brightGlow.withValues(
            alpha: (isDark ? 0.85 : 0.72) * (1.0 - eased * 0.75),
          ),
      );

      // Secondary trailing inner echo ring.
      if (eased > 0.14) {
        final double innerRadius = radius * 0.68;
        canvas.drawCircle(
          emblemCenter!,
          innerRadius,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4
            ..color = primaryGlow.withValues(
              alpha: (isDark ? 0.48 : 0.40) * (1.0 - eased * 0.85),
            ),
        );
      }
    }
  }

  double _farthestCornerDistance(Offset center, Size size) {
    final List<Offset> corners = <Offset>[
      Offset.zero,
      Offset(size.width, 0),
      Offset(0, size.height),
      Offset(size.width, size.height),
    ];
    double maxDist = 0;
    for (final Offset corner in corners) {
      maxDist = math.max(maxDist, (corner - center).distance);
    }
    return maxDist * 1.08;
  }

  @override
  bool shouldRepaint(covariant SplashTetherAndRipplePainter oldDelegate) {
    return oldDelegate.isDark != isDark ||
        oldDelegate.tetherOpacity != tetherOpacity ||
        oldDelegate.dragProgress != dragProgress ||
        oldDelegate.orbCenter != orbCenter ||
        oldDelegate.anchorCenter != anchorCenter ||
        oldDelegate.emblemCenter != emblemCenter ||
        oldDelegate.emblemBottomEdgeY != emblemBottomEdgeY ||
        oldDelegate.rippleProgress != rippleProgress;
  }
}

/// Smooth fade/reveal [PageRouteBuilder] used when dissolving out of Splash
/// outside an active GoRouter context.
PageRouteBuilder<void> buildSplashMorphRevealRoute(Widget destination) {
  return PageRouteBuilder<void>(
    transitionDuration: const Duration(milliseconds: 550),
    pageBuilder: (
      BuildContext context,
      Animation<double> animation,
      Animation<double> secondaryAnimation,
    ) =>
        destination,
    transitionsBuilder: (
      BuildContext context,
      Animation<double> animation,
      Animation<double> secondaryAnimation,
      Widget child,
    ) {
      final CurvedAnimation curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeInOutCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.98, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
}
