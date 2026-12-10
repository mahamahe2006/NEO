import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/neo_colors.dart';

/// Emotional & activity states for the animated NEO voice/assistant orb.
enum CreatureMood {
  idle,
  listening,
  processing,
  responding,
  speaking,
  error,
}

/// Organic NEO AI orb using restrained Violet, Blue, and Cyan accents.
/// Animates only during active states to preserve battery.
class NeoCreature extends StatefulWidget {
  const NeoCreature({
    super.key,
    this.size = 120,
    this.mood = CreatureMood.idle,
  });

  final double size;
  final CreatureMood mood;

  @override
  State<NeoCreature> createState() => _NeoCreatureState();
}

class _NeoCreatureState extends State<NeoCreature>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  bool get _shouldAnimate =>
      widget.mood == CreatureMood.listening ||
      widget.mood == CreatureMood.processing ||
      widget.mood == CreatureMood.responding ||
      widget.mood == CreatureMood.speaking;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2800),
    );
    if (_shouldAnimate) {
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant NeoCreature oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_shouldAnimate && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!_shouldAnimate && _controller.isAnimating) {
      _controller.stop();
      _controller.value = 0.0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (BuildContext context, Widget? child) {
          return CustomPaint(
            painter: _NeoCreaturePainter(
              progress: _controller.value,
              mood: widget.mood,
            ),
          );
        },
      ),
    );
  }
}

class _NeoCreaturePainter extends CustomPainter {
  _NeoCreaturePainter({
    required this.progress,
    required this.mood,
  });

  final double progress;
  final CreatureMood mood;

  static const int _pointCount = 28;

  @override
  void paint(Canvas canvas, Size size) {
    final double t = progress * 2 * math.pi;
    final double radius = size.shortestSide * 0.36;
    final double bobY =
        mood == CreatureMood.idle || mood == CreatureMood.error
            ? 0.0
            : math.sin(t) * (size.shortestSide * 0.025);
    final Offset center = Offset(size.width / 2, (size.height / 2) + bobY);

    final double activityAmplitude = switch (mood) {
      CreatureMood.listening => 0.1,
      CreatureMood.speaking => 0.11,
      CreatureMood.processing => 0.075,
      CreatureMood.responding => 0.06,
      CreatureMood.idle => 0.025,
      CreatureMood.error => 0.015,
    };

    final Color primaryTone = mood == CreatureMood.error
        ? NeoColors.errorDark
        : (mood == CreatureMood.speaking ? NeoColors.cyan : NeoColors.violet);
    final Color secondaryTone =
        mood == CreatureMood.error ? const Color(0xFF991B1B) : NeoColors.blue;

    if (mood != CreatureMood.idle) {
      final double haloPulse = 1.0 + (math.sin(t * 2) * 0.06);
      final Paint haloPaint = Paint()
        ..shader = RadialGradient(
          colors: <Color>[
            primaryTone.withValues(alpha: 0.28),
            secondaryTone.withValues(alpha: 0.1),
            Colors.transparent,
          ],
          stops: const <double>[0.25, 0.65, 1.0],
        ).createShader(
          Rect.fromCircle(center: center, radius: radius * 1.55 * haloPulse),
        );
      canvas.drawCircle(center, radius * 1.55 * haloPulse, haloPaint);
    }

    final List<Offset> points = List<Offset>.generate(_pointCount, (int i) {
      final double theta = (i / _pointCount) * 2 * math.pi;
      final double lobe1 = math.sin((theta * 3) + t);
      final double lobe2 = math.cos((theta * 2) - (t * 1.4));
      final double r =
          radius * (1 + activityAmplitude * (0.6 * lobe1 + 0.4 * lobe2));
      return Offset(
        center.dx + (r * math.cos(theta)),
        center.dy + (r * math.sin(theta)),
      );
    });

    final Path blobPath = Path();
    final Offset startMid = Offset(
      (points.last.dx + points.first.dx) / 2,
      (points.last.dy + points.first.dy) / 2,
    );
    blobPath.moveTo(startMid.dx, startMid.dy);
    for (int i = 0; i < _pointCount; i++) {
      final Offset p0 = points[i];
      final Offset p1 = points[(i + 1) % _pointCount];
      final Offset mid = Offset((p0.dx + p1.dx) / 2, (p0.dy + p1.dy) / 2);
      blobPath.quadraticBezierTo(p0.dx, p0.dy, mid.dx, mid.dy);
    }
    blobPath.close();

    final Rect shaderRect = Rect.fromCircle(center: center, radius: radius * 1.2);
    final Paint bodyPaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.3, -0.35),
        radius: 1.05,
        colors: mood == CreatureMood.error
            ? const <Color>[
                Color(0xFFFCA5A5),
                NeoColors.errorDark,
                Color(0xFF991B1B),
              ]
            : const <Color>[
                NeoColors.cyan,
                NeoColors.blue,
                NeoColors.violet,
                Color(0xFF312E81),
              ],
        stops: mood == CreatureMood.error
            ? const <double>[0.0, 0.5, 1.0]
            : const <double>[0.0, 0.35, 0.72, 1.0],
      ).createShader(shaderRect);

    canvas.drawPath(blobPath, bodyPaint);

    final Paint sheenPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.2)
      ..style = PaintingStyle.fill;
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(center.dx - radius * 0.28, center.dy - radius * 0.34),
        width: radius * 0.4,
        height: radius * 0.2,
      ),
      sheenPaint,
    );

    _drawFace(canvas, center, radius, t);
  }

  void _drawFace(Canvas canvas, Offset center, double radius, double t) {
    final double eyeSpacing = radius * 0.28;
    final double eyeY = center.dy - radius * 0.04;
    final double eyeWidth = radius * 0.15;

    if (mood == CreatureMood.listening || mood == CreatureMood.speaking) {
      final Paint arcPaint = Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(2.0, radius * 0.085)
        ..strokeCap = StrokeCap.round;

      for (final double dir in <double>[-1.0, 1.0]) {
        final Rect rect = Rect.fromCenter(
          center: Offset(center.dx + (dir * eyeSpacing), eyeY + radius * 0.06),
          width: eyeWidth * 1.55,
          height: eyeWidth * 1.3,
        );
        canvas.drawArc(rect, math.pi * 1.12, math.pi * 0.76, false, arcPaint);
      }
      return;
    }

    final double glanceOffset =
        mood == CreatureMood.processing ? math.sin(t * 2) * (radius * 0.09) : 0.0;
    final double eyeHeight =
        mood == CreatureMood.error ? radius * 0.14 : radius * 0.24;

    final Paint eyePaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;

    for (final double dir in <double>[-1.0, 1.0]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(center.dx + (dir * eyeSpacing) + glanceOffset, eyeY),
            width: eyeWidth,
            height: eyeHeight,
          ),
          Radius.circular(eyeWidth / 2),
        ),
        eyePaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _NeoCreaturePainter oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.mood != mood;
  }
}
