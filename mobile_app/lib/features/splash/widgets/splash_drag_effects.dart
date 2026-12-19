import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Paints the theme-aware vertical tether guide line between the bottom ring
/// and the sculpted "N" emblem during upward drag, plus the silky radial
/// energy ripple & seamless background wash expanding from the "N" emblem center.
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

  // Pre-allocated Paint objects avoid frame-by-frame GC churn at 90/120Hz.
  static final Paint _haloPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);
  static final Paint _linePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round;
  static final Paint _targetDotPaint = Paint();
  static final Paint _fillWavePaint = Paint();
  static final Paint _ringStrokePaint = Paint()..style = PaintingStyle.stroke;
  static final Paint _echoRingPaint = Paint()..style = PaintingStyle.stroke;
  static final Paint _veilPaint = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    final Color primaryGlow = isDark
        ? const Color(0xFFF59E0B)
        : const Color(0xFFD4AF37);
    final Color brightGlow = isDark
        ? const Color(0xFFFBBF24)
        : const Color(0xFFE6C280);
    final Color canvasTint = isDark
        ? const Color(0xFF0E0D10)
        : const Color(0xFFFAF4EC);

    // 1. Subtle vertical tether guide line while dragging / gliding upward.
    if (tetherOpacity > 0.005 &&
        anchorCenter != null &&
        orbCenter != null &&
        emblemBottomEdgeY != null) {
      final Offset start = Offset(anchorCenter!.dx, anchorCenter!.dy);
      final Offset target = Offset(
        anchorCenter!.dx,
        emblemCenter?.dy ?? emblemBottomEdgeY!,
      );
      final double clampedAlpha = tetherOpacity.clamp(0.0, 1.0);
      final Rect guideRect = Rect.fromPoints(start, target);

      _haloPaint
        ..strokeWidth = 6.0 + (3.5 * dragProgress)
        ..shader = LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: <Color>[
            primaryGlow.withValues(alpha: 0.06 * clampedAlpha),
            brightGlow.withValues(
              alpha: (0.24 + (0.20 * dragProgress)) * clampedAlpha,
            ),
          ],
        ).createShader(guideRect);
      canvas.drawLine(start, orbCenter!, _haloPaint);

      _linePaint
        ..strokeWidth = 1.5 + (0.7 * dragProgress)
        ..shader = LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: <Color>[
            primaryGlow.withValues(alpha: 0.12 * clampedAlpha),
            brightGlow.withValues(
              alpha: (0.42 + (0.36 * dragProgress)) * clampedAlpha,
            ),
          ],
        ).createShader(Rect.fromPoints(start, orbCenter!));
      canvas.drawLine(start, orbCenter!, _linePaint);

      final double targetAlpha =
          (0.16 + (0.44 * dragProgress)) * clampedAlpha;
      _targetDotPaint.color = brightGlow.withValues(alpha: targetAlpha * 0.42);
      canvas.drawCircle(
        Offset(anchorCenter!.dx, emblemBottomEdgeY!),
        3.5 + (3.5 * dragProgress),
        _targetDotPaint,
      );
    }

    // 2. Silky radial energy wave + seamless canvas dissolve from emblem center.
    if (rippleProgress > 0.001 && emblemCenter != null) {
      final double t = rippleProgress.clamp(0.0, 1.0);
      final double eased = Curves.easeOutCubic.transform(t);
      final double maxRadius = _farthestCornerDistance(emblemCenter!, size);
      final double radius = math.max(18.0, maxRadius * eased);
      final double fadeOut = (1.0 - eased * 0.72).clamp(0.0, 1.0);

      // Luminous warm expansion wave from emblem heart.
      _fillWavePaint.shader = RadialGradient(
        colors: <Color>[
          brightGlow.withValues(alpha: (isDark ? 0.24 : 0.20) * fadeOut),
          primaryGlow.withValues(alpha: (isDark ? 0.12 : 0.10) * fadeOut),
          Colors.transparent,
        ],
        stops: const <double>[0.0, 0.62, 1.0],
      ).createShader(Rect.fromCircle(center: emblemCenter!, radius: radius));
      canvas.drawCircle(emblemCenter!, radius, _fillWavePaint);

      // Crisp leading shockwave ring.
      _ringStrokePaint
        ..strokeWidth = 2.2 * (1.0 - (eased * 0.6)).clamp(0.25, 1.0)
        ..color = brightGlow.withValues(
          alpha: (isDark ? 0.72 : 0.62) * (1.0 - eased * 0.85),
        );
      canvas.drawCircle(emblemCenter!, radius, _ringStrokePaint);

      // Secondary soft echo ring.
      if (eased > 0.12) {
        final double innerRadius = radius * 0.66;
        _echoRingPaint
          ..strokeWidth = 1.2
          ..color = primaryGlow.withValues(
            alpha: (isDark ? 0.36 : 0.30) * (1.0 - eased * 0.90),
          );
        canvas.drawCircle(emblemCenter!, innerRadius, _echoRingPaint);
      }

      // Soft radial canvas wash (t = 0.28..1.0) so Splash dissolves invisibly
      // into the destination Welcome/Chat backdrop without any sudden cut.
      if (t > 0.28) {
        final double veilT =
            Curves.easeInOutCubic.transform(((t - 0.28) / 0.72).clamp(0.0, 1.0));
        _veilPaint.color = canvasTint.withValues(alpha: 0.90 * veilT);
        canvas.drawCircle(
          emblemCenter!,
          math.max(24.0, maxRadius * (0.32 + 0.78 * veilT)),
          _veilPaint,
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
    return maxDist * 1.12;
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
    transitionDuration: const Duration(milliseconds: 380),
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
        curve: Curves.easeOutCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.985, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
}
