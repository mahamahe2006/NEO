import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/neo_constants.dart';
import '../../../core/theme/neo_colors.dart';

/// Five animated voice interaction states matching the Stitch Voice Orb design.
enum VoiceOrbState {
  idle('Idle', 'Tap to talk'),
  listening('Listening', 'Listening...'),
  processing('Processing', 'Processing...'),
  speaking('Speaking', 'Speaking...'),
  completed('Completed', 'Ready');

  const VoiceOrbState(this.label, this.statusText);
  final String label;
  final String statusText;
}

/// Centerpiece 256px animated Voice Orb visualization supporting Idle, Listening,
/// Processing, Speaking, and Completed states with CustomPainter + AnimationController.
class VoiceOrbStage extends StatefulWidget {
  const VoiceOrbStage({
    super.key,
    required this.state,
    required this.onTapOrb,
  });

  final VoiceOrbState state;
  final VoidCallback onTapOrb;

  @override
  State<VoiceOrbStage> createState() => _VoiceOrbStageState();
}

class _VoiceOrbStageState extends State<VoiceOrbStage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color accentColor = isDark ? NeoColors.accentAmber : NeoColors.lightPrimary;
    final bool isCompleted = widget.state == VoiceOrbState.completed;

    return GestureDetector(
      onTap: widget.onTapOrb,
      child: SizedBox(
        width: 248,
        height: 248,
        child: Stack(
          alignment: Alignment.center,
          children: <Widget>[
            Positioned.fill(
              child: AnimatedBuilder(
                animation: _controller,
                builder: (BuildContext context, Widget? _) {
                  return CustomPaint(
                    painter: _VoiceRingsPainter(
                      progress: _controller.value,
                      state: widget.state,
                      ringColor: accentColor,
                      secondaryDotColor: colorScheme.onSurface,
                    ),
                  );
                },
              ),
            ),
            AnimatedBuilder(
              animation: _controller,
              builder: (BuildContext context, Widget? child) {
                final double t = _controller.value * 2 * math.pi;
                final double scale = switch (widget.state) {
                  VoiceOrbState.idle => 1.0 + (math.sin(t) * 0.025),
                  VoiceOrbState.listening => 1.03 + (math.sin(t * 2) * 0.035),
                  VoiceOrbState.processing => 0.98 + (math.sin(t * 2) * 0.02),
                  VoiceOrbState.speaking => 1.02 + (math.sin(t * 3) * 0.045),
                  VoiceOrbState.completed => 1.04,
                };
                final double glow = switch (widget.state) {
                  VoiceOrbState.idle => 0.18,
                  VoiceOrbState.listening => 0.36,
                  VoiceOrbState.processing => 0.28,
                  VoiceOrbState.speaking => 0.40,
                  VoiceOrbState.completed => 0.32,
                };

                return Transform.scale(
                  scale: scale,
                  child: SizedBox(
                    width: 204,
                    height: 204,
                    child: Stack(
                      alignment: Alignment.center,
                      children: <Widget>[
                        if (isDark)
                          Container(
                            width: 204,
                            height: 204,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: RadialGradient(
                                colors: <Color>[
                                  accentColor.withValues(alpha: glow * 0.5),
                                  Colors.transparent,
                                ],
                                stops: const <double>[0.0, 0.72],
                              ),
                            ),
                          ),
                        child!,
                      ],
                    ),
                  ),
                );
              },
              child: ClipOval(
                child: SizedBox(
                  width: 196,
                  height: 196,
                  child: Transform.scale(
                    scale: 1.08,
                    child: Image.asset(
                      isDark
                          ? NeoConstants.emblemAssetPath
                          : NeoConstants.emblemLightAssetPath,
                      fit: BoxFit.cover,
                      filterQuality: FilterQuality.high,
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              bottom: 10,
              child: AnimatedOpacity(
                opacity: isCompleted ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 220),
                child: AnimatedScale(
                  scale: isCompleted ? 1.0 : 0.85,
                  duration: const Duration(milliseconds: 220),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: colorScheme.surface,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: colorScheme.primary.withValues(alpha: 0.65),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          Icons.check_circle_rounded,
                          size: 16,
                          color: colorScheme.primary,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Ready',
                          style:
                              Theme.of(context).textTheme.labelMedium?.copyWith(
                                    color: colorScheme.primary,
                                    fontWeight: FontWeight.w600,
                                  ),
                        ),
                      ],
                    ),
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

class _VoiceRingsPainter extends CustomPainter {
  _VoiceRingsPainter({
    required this.progress,
    required this.state,
    required this.ringColor,
    required this.secondaryDotColor,
  });

  final double progress;
  final VoiceOrbState state;
  final Color ringColor;
  final Color secondaryDotColor;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = Offset(size.width / 2, size.height / 2);
    final double maxR = size.shortestSide * 0.48;
    final double t = progress * 2 * math.pi;

    // Subtle ambient orbital dots matching Figma Voice Orb (19:142)
    final List<(Offset, double, Color)> particles = <(Offset, double, Color)>[
      (Offset(size.width * 0.17, size.height * 0.14), 3.0, ringColor),
      (Offset(size.width * 0.85, size.height * 0.82), 3.0, ringColor),
      (
        Offset(size.width * 0.85, size.height * 0.20),
        2.0,
        secondaryDotColor.withValues(alpha: 0.75),
      ),
    ];
    for (int i = 0; i < particles.length; i++) {
      final (Offset basePos, double r, Color c) = particles[i];
      final double driftY = math.sin(t + (i * 1.4)) * 4.5;
      final double alpha = state == VoiceOrbState.idle ? 0.85 : 1.0;
      canvas.drawCircle(
        Offset(basePos.dx, basePos.dy + driftY),
        r,
        Paint()..color = c.withValues(alpha: alpha),
      );
    }

    // Listening / Speaking: expanding circular ripple rings
    if (state == VoiceOrbState.listening || state == VoiceOrbState.speaking) {
      for (final double phase in <double>[0.0, 0.5]) {
        final double p = (progress + phase) % 1.0;
        final double radius = (maxR * 0.74) + (p * maxR * 0.26);
        final double alpha = (1.0 - p) * 0.58;
        canvas.drawCircle(
          center,
          radius,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = ringColor.withValues(alpha: alpha),
        );
      }
    }

    // Processing: rotating amber orbital arc
    if (state == VoiceOrbState.processing) {
      final Rect orbitRect = Rect.fromCircle(center: center, radius: maxR * 0.94);
      final Paint orbitPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round
        ..shader = SweepGradient(
          transform: GradientRotation(t),
          colors: <Color>[
            Colors.transparent,
            ringColor.withValues(alpha: 0.35),
            ringColor,
          ],
          stops: const <double>[0.0, 0.55, 1.0],
        ).createShader(orbitRect);
      canvas.drawCircle(center, maxR * 0.94, orbitPaint);
    }

    // Completed: crisp golden halo ring
    if (state == VoiceOrbState.completed) {
      canvas.drawCircle(
        center,
        maxR * 0.9,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0
          ..color = ringColor.withValues(alpha: 0.72),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _VoiceRingsPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.state != state ||
        oldDelegate.ringColor != ringColor ||
        oldDelegate.secondaryDotColor != secondaryDotColor;
  }
}
