import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/neo_colors.dart';

/// Animated smoked-obsidian & warm amber liquid glass orb CTA reproducing
/// Stitch's `domeFloat` (4.2s) and `ringRipple` (2.4s) animations.
class LiquidOrbCta extends StatefulWidget {
  const LiquidOrbCta({
    super.key,
    required this.onTap,
    this.size = 124,
    this.child,
    this.morphContour = false,
  });

  final VoidCallback onTap;
  final double size;
  final Widget? child;
  final bool morphContour;

  @override
  State<LiquidOrbCta> createState() => _LiquidOrbCtaState();
}

class _LiquidOrbCtaState extends State<LiquidOrbCta>
    with TickerProviderStateMixin {
  late final AnimationController _domeController;
  late final AnimationController _rippleController;
  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    _domeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 4200),
    );
    _rippleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion) {
      _domeController.stop();
      _rippleController.stop();
    } else {
      if (!_domeController.isAnimating) {
        _domeController.repeat(reverse: true);
      }
      if (!_rippleController.isAnimating) {
        _rippleController.repeat();
      }
    }
  }

  @override
  void dispose() {
    _domeController.dispose();
    _rippleController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Animation<double> domeEase = CurvedAnimation(
      parent: _domeController,
      curve: const Cubic(0.37, 0.0, 0.63, 1.0),
    );
    final Animation<double> rippleEase = CurvedAnimation(
      parent: _rippleController,
      curve: const Cubic(0.22, 1.0, 0.36, 1.0),
    );

    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapCancel: () => setState(() => _pressed = false),
      onTapUp: (_) => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _pressed ? 0.95 : 1.0,
        duration: const Duration(milliseconds: 140),
        child: SizedBox(
          width: widget.size + 32,
          height: widget.size + 16,
          child: AnimatedBuilder(
            animation: Listenable.merge(<Listenable>[domeEase, rippleEase]),
            builder: (BuildContext context, Widget? child) {
              final double floatY = -6.0 * domeEase.value;
              final double domeScale = 1.0 + (0.025 * domeEase.value);
              return CustomPaint(
                painter: _LiquidSpherePainter(
                  domeProgress: domeEase.value,
                  rippleProgress: rippleEase.value,
                  floatOffsetY: floatY,
                  domeScale: domeScale,
                  morphContour: widget.morphContour,
                ),
                child: Center(
                  child: Transform.translate(
                    offset: Offset(0, floatY),
                    child: child,
                  ),
                ),
              );
            },
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

class _LiquidSpherePainter extends CustomPainter {
  _LiquidSpherePainter({
    required this.domeProgress,
    required this.rippleProgress,
    required this.floatOffsetY,
    required this.domeScale,
    required this.morphContour,
  });

  final double domeProgress;
  final double rippleProgress;
  final double floatOffsetY;
  final double domeScale;
  final bool morphContour;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset baseCenter = Offset(size.width / 2, size.height / 2);
    final double baseRadius = (size.shortestSide * 0.42) * domeScale;

    // Stitch ringRipple: scale(0.9 -> 1.28), opacity(0.55 -> 0.0)
    final double rippleRadius =
        (size.shortestSide * 0.42) * (0.9 + (rippleProgress * 0.38));
    final double rippleAlpha = (1.0 - rippleProgress).clamp(0.0, 1.0) * 0.52;
    canvas.drawCircle(
      baseCenter,
      rippleRadius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = NeoColors.accentAmber.withValues(alpha: rippleAlpha),
    );

    final Offset center = Offset(baseCenter.dx, baseCenter.dy + floatOffsetY);
    final double t = domeProgress * 2 * math.pi;

    // Ambient drop-shadow glow beneath the dome
    canvas.drawCircle(
      center,
      baseRadius * 1.06,
      Paint()
        ..color = NeoColors.accentAmber.withValues(alpha: 0.22)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18),
    );

    final Path spherePath = Path();
    if (!morphContour) {
      spherePath.addOval(Rect.fromCircle(center: center, radius: baseRadius));
    } else {
      const int count = 28;
      final List<Offset> pts = List<Offset>.generate(count, (int i) {
        final double theta = (i / count) * 2 * math.pi;
        final double wobble =
            0.045 * math.sin((theta * 3) + t) + 0.03 * math.cos((theta * 2) - t);
        final double r = baseRadius * (1 + wobble);
        return Offset(
          center.dx + r * math.cos(theta),
          center.dy + r * math.sin(theta),
        );
      });
      final Offset startMid = Offset(
        (pts.last.dx + pts.first.dx) / 2,
        (pts.last.dy + pts.first.dy) / 2,
      );
      spherePath.moveTo(startMid.dx, startMid.dy);
      for (int i = 0; i < count; i++) {
        final Offset p0 = pts[i];
        final Offset p1 = pts[(i + 1) % count];
        spherePath.quadraticBezierTo(
          p0.dx,
          p0.dy,
          (p0.dx + p1.dx) / 2,
          (p0.dy + p1.dy) / 2,
        );
      }
      spherePath.close();
    }

    // Feathered smoked obsidian & warm amber inner gradient (`orb-glass-dark`)
    final Rect bounds = Rect.fromCircle(center: center, radius: baseRadius);
    final Paint fillPaint = Paint()
      ..shader = RadialGradient(
        center: Alignment(0.18 * math.cos(t), -0.24 + 0.14 * math.sin(t)),
        radius: 1.0,
        colors: <Color>[
          NeoColors.accentAmber.withValues(alpha: 0.52),
          const Color(0xFF4B3014),
          const Color(0xFF171319),
          const Color(0xFF0E0D10).withValues(alpha: 0.0),
        ],
        stops: const <double>[0.0, 0.34, 0.72, 1.0],
      ).createShader(bounds);
    canvas.drawPath(spherePath, fillPaint);

    // Subtle specular glass arc
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(center.dx - baseRadius * 0.22, center.dy - baseRadius * 0.32),
        width: baseRadius * 0.52,
        height: baseRadius * 0.2,
      ),
      Paint()..color = Colors.white.withValues(alpha: 0.22),
    );
  }

  @override
  bool shouldRepaint(covariant _LiquidSpherePainter oldDelegate) {
    return oldDelegate.domeProgress != domeProgress ||
        oldDelegate.rippleProgress != rippleProgress ||
        oldDelegate.morphContour != morphContour;
  }
}

/// Floating cluster of smoked obsidian and amber glass spheres for Welcome Dark.
class ObsidianOrbCluster extends StatelessWidget {
  const ObsidianOrbCluster({super.key, this.height = 175});

  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: height,
      child: CustomPaint(
        painter: const _ClusterPainter(),
      ),
    );
  }
}

class _ClusterPainter extends CustomPainter {
  const _ClusterPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final List<({Offset offset, double radius, double amber})> spheres =
        <({Offset offset, double radius, double amber})>[
      (offset: Offset(size.width * 0.18, size.height * 0.38), radius: 34, amber: 0.22),
      (offset: Offset(size.width * 0.82, size.height * 0.35), radius: 38, amber: 0.25),
      (offset: Offset(size.width * 0.35, size.height * 0.24), radius: 22, amber: 0.35),
      (offset: Offset(size.width * 0.66, size.height * 0.62), radius: 26, amber: 0.3),
      (offset: Offset(size.width * 0.50, size.height * 0.46), radius: 56, amber: 0.42),
    ];

    for (final sphere in spheres) {
      final Rect rect =
          Rect.fromCircle(center: sphere.offset, radius: sphere.radius);
      final Paint fill = Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.32, -0.36),
          colors: <Color>[
            NeoColors.accentAmber.withValues(alpha: sphere.amber),
            const Color(0xFF282129),
            const Color(0xFF121014),
          ],
          stops: const <double>[0.0, 0.55, 1.0],
        ).createShader(rect);
      canvas.drawCircle(sphere.offset, sphere.radius, fill);

      final Paint rim = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..color = NeoColors.accentAmber.withValues(alpha: 0.3);
      canvas.drawCircle(sphere.offset, sphere.radius, rim);
    }
  }

  @override
  bool shouldRepaint(covariant _ClusterPainter oldDelegate) => false;
}
