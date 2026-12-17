import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/neo_colors.dart';
import '../../../shared/widgets/neo_emblem_view.dart';

/// Five animated voice interaction states matching the NEO AI Voice Orb design.
enum VoiceOrbState {
  idle('Idle', "I'm ready. What would you like to do?"),
  listening('Listening', "I'm listening..."),
  processing('Processing', 'NEO AI is thinking...'),
  speaking('Speaking', "Here's your answer"),
  completed('Completed', 'Ready to listen');

  const VoiceOrbState(this.label, this.statusText);
  final String label;
  final String statusText;
}

/// Centerpiece enlarged animated Voice Orb with smooth 380ms state morphing,
/// tactile press spring feedback, multi-layered acoustic ripples, counter-rotating
/// processing comet arcs, and harmonic speaking pulse.
class VoiceOrbStage extends StatefulWidget {
  const VoiceOrbStage({
    super.key,
    required this.state,
    required this.onTapOrb,
    this.size = 308,
  });

  final VoiceOrbState state;
  final VoidCallback onTapOrb;
  final double size;

  @override
  State<VoiceOrbStage> createState() => _VoiceOrbStageState();
}

class _VoiceOrbStageState extends State<VoiceOrbStage>
    with TickerProviderStateMixin {
  late final AnimationController _loopController;
  late final AnimationController _stateController;

  bool _pressed = false;
  VoiceOrbState _previousState = VoiceOrbState.idle;

  @override
  void initState() {
    super.initState();
    _previousState = widget.state;
    _loopController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3600),
    );
    _stateController = AnimationController(
      vsync: this,
      value: 1.0,
      duration: const Duration(milliseconds: 380),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion) {
      _loopController.stop();
      _stateController.value = 1.0;
    } else if (!_loopController.isAnimating) {
      _loopController.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant VoiceOrbStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state != widget.state) {
      _previousState = oldWidget.state;
      if (MediaQuery.disableAnimationsOf(context)) {
        _stateController.value = 1.0;
      } else {
        _stateController.forward(from: 0.0);
      }
    }
  }

  @override
  void dispose() {
    _loopController.dispose();
    _stateController.dispose();
    super.dispose();
  }

  (double scale, double glow) _motionTarget(VoiceOrbState state, double t) {
    return switch (state) {
      VoiceOrbState.idle => (
          1.0 + (math.sin(t) * 0.022),
          0.18 + (0.05 * ((math.sin(t) + 1) / 2)),
        ),
      VoiceOrbState.listening => (
          1.028 + (math.sin(t * 2.0) * 0.032),
          0.34,
        ),
      VoiceOrbState.processing => (
          0.968 + (math.sin(t * 2.5) * 0.014),
          0.26,
        ),
      VoiceOrbState.speaking => (
          1.022 +
              ((math.sin(t * 2.0) * 0.65 + math.sin(t * 3.7) * 0.35) * 0.042),
          0.38 + (0.08 * math.sin(t * 3.7).abs()),
        ),
      VoiceOrbState.completed => (1.03, 0.30),
    };
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color accentColor =
        isDark ? NeoColors.accentAmber : NeoColors.lightPrimary;
    final bool isCompleted = widget.state == VoiceOrbState.completed;
    final double orbStageSize = widget.size;
    final double emblemSize = widget.size * 0.84;

    final Animation<double> stateEase = CurvedAnimation(
      parent: _stateController,
      curve: Curves.easeOutCubic,
    );

    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapCancel: () => setState(() => _pressed = false),
      onTapUp: (_) => setState(() => _pressed = false),
      onTap: widget.onTapOrb,
      child: AnimatedScale(
        scale: _pressed ? 0.94 : 1.0,
        duration: const Duration(milliseconds: 160),
        curve: _pressed ? Curves.easeOutCubic : Curves.easeOutBack,
        child: SizedBox(
          width: orbStageSize,
          height: orbStageSize,
          child: Stack(
            alignment: Alignment.center,
            children: <Widget>[
              Positioned.fill(
                child: AnimatedBuilder(
                  animation: Listenable.merge(
                    <Listenable>[_loopController, stateEase],
                  ),
                  builder: (BuildContext context, Widget? _) {
                    return CustomPaint(
                      painter: _VoiceRingsPainter(
                        progress: _loopController.value,
                        stateTransition: stateEase.value,
                        state: widget.state,
                        previousState: _previousState,
                        ringColor: accentColor,
                        secondaryDotColor: colorScheme.onSurface,
                      ),
                    );
                  },
                ),
              ),
              AnimatedBuilder(
                animation: Listenable.merge(
                  <Listenable>[_loopController, stateEase],
                ),
                builder: (BuildContext context, Widget? child) {
                  final double t = _loopController.value * 2 * math.pi;
                  final (double prevScale, double prevGlow) =
                      _motionTarget(_previousState, t);
                  final (double nextScale, double nextGlow) =
                      _motionTarget(widget.state, t);
                  final double mix = stateEase.value;

                  final double scale =
                      prevScale + ((nextScale - prevScale) * mix);
                  final double glow =
                      prevGlow + ((nextGlow - prevGlow) * mix);

                  return Transform.scale(
                    scale: scale,
                    child: SizedBox(
                      width: emblemSize + 18,
                      height: emblemSize + 18,
                      child: Stack(
                        alignment: Alignment.center,
                        children: <Widget>[
                          Container(
                            width: emblemSize + 18,
                            height: emblemSize + 18,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: RadialGradient(
                                colors: <Color>[
                                  accentColor.withValues(
                                    alpha: isDark ? glow * 0.56 : glow * 0.28,
                                  ),
                                  Colors.transparent,
                                ],
                                stops: const <double>[0.0, 0.76],
                              ),
                            ),
                          ),
                          child!,
                        ],
                      ),
                    ),
                  );
                },
                child: NeoEmblemView(
                  size: emblemSize,
                  glowIntensity: 0,
                  imageScale: 1.0,
                ),
              ),
              Positioned(
                bottom: 12,
                child: AnimatedOpacity(
                  opacity: isCompleted ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 220),
                  child: AnimatedScale(
                    scale: isCompleted ? 1.0 : 0.85,
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutBack,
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
                            style: Theme.of(context)
                                .textTheme
                                .labelMedium
                                ?.copyWith(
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
      ),
    );
  }
}

class _VoiceRingsPainter extends CustomPainter {
  _VoiceRingsPainter({
    required this.progress,
    required this.stateTransition,
    required this.state,
    required this.previousState,
    required this.ringColor,
    required this.secondaryDotColor,
  });

  final double progress;
  final double stateTransition;
  final VoiceOrbState state;
  final VoiceOrbState previousState;
  final Color ringColor;
  final Color secondaryDotColor;

  bool _isRippleState(VoiceOrbState s) =>
      s == VoiceOrbState.listening || s == VoiceOrbState.speaking;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = Offset(size.width / 2, size.height / 2);
    final double maxR = size.shortestSide * 0.48;
    final double t = progress * 2 * math.pi;

    // 4 phase-shifted ambient micro-sparks on gentle harmonic orbits
    final List<(double angle, double distFactor, double r, Color c)> motes =
        <(double, double, double, Color)>[
      (0.75 * math.pi, 0.43, 3.0, ringColor),
      (-0.22 * math.pi, 0.45, 2.8, ringColor),
      (-0.78 * math.pi, 0.41, 2.0, secondaryDotColor.withValues(alpha: 0.7)),
      (0.28 * math.pi, 0.42, 1.8, ringColor.withValues(alpha: 0.72)),
    ];
    for (int i = 0; i < motes.length; i++) {
      final (double baseAngle, double dist, double r, Color c) = motes[i];
      final double orbitOffset = math.sin(t + (i * 1.5)) * 0.08;
      final double radialDrift = math.cos(t * 1.3 + i) * 4.5;
      final double x =
          center.dx + (math.cos(baseAngle + orbitOffset) * size.width * dist);
      final double y = center.dy +
          (math.sin(baseAngle + orbitOffset) * size.height * dist) +
          radialDrift;
      final double alpha = state == VoiceOrbState.idle ? 0.78 : 0.96;
      canvas.drawCircle(
        Offset(x, y),
        r,
        Paint()..color = c.withValues(alpha: alpha),
      );
    }

    // Listening / Speaking: 3 staggered acoustic shockwave ripples
    final double rippleWeight = _isRippleState(state)
        ? (_isRippleState(previousState) ? 1.0 : stateTransition)
        : (_isRippleState(previousState) ? (1.0 - stateTransition) : 0.0);

    if (rippleWeight > 0.01) {
      for (final double phase in <double>[0.0, 0.33, 0.66]) {
        final double p = (progress + phase) % 1.0;
        final double eased = Curves.easeOutCubic.transform(p);
        final double radius = (maxR * 0.72) + (eased * maxR * 0.28);
        final double alpha = ((1.0 - p) * (1.0 - p)) * 0.56 * rippleWeight;
        canvas.drawCircle(
          center,
          radius,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6
            ..color = ringColor.withValues(alpha: alpha),
        );
      }
      // Warm inner acoustic rim pulse
      canvas.drawCircle(
        center,
        maxR * 0.77,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = ringColor.withValues(
            alpha: (0.22 + 0.14 * math.sin(t * 2).abs()) * rippleWeight,
          ),
      );
    }

    // Processing: dual counter-rotating golden comet sweep arcs
    final double procWeight = state == VoiceOrbState.processing
        ? stateTransition
        : (previousState == VoiceOrbState.processing
            ? (1.0 - stateTransition)
            : 0.0);
    if (procWeight > 0.01) {
      final Rect outerRect = Rect.fromCircle(center: center, radius: maxR * 0.94);
      canvas.drawCircle(
        center,
        maxR * 0.94,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6
          ..strokeCap = StrokeCap.round
          ..shader = SweepGradient(
            transform: GradientRotation(t * 1.6),
            colors: <Color>[
              Colors.transparent,
              ringColor.withValues(alpha: 0.35 * procWeight),
              ringColor.withValues(alpha: procWeight),
            ],
            stops: const <double>[0.0, 0.55, 1.0],
          ).createShader(outerRect),
      );

      final Rect innerRect = Rect.fromCircle(center: center, radius: maxR * 0.85);
      canvas.drawCircle(
        center,
        maxR * 0.85,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..strokeCap = StrokeCap.round
          ..shader = SweepGradient(
            transform: GradientRotation(-t * 1.2),
            colors: <Color>[
              Colors.transparent,
              ringColor.withValues(alpha: 0.22 * procWeight),
              ringColor.withValues(alpha: 0.65 * procWeight),
            ],
            stops: const <double>[0.1, 0.65, 1.0],
          ).createShader(innerRect),
      );
    }

    // Completed: golden lock halo ring expanding softly on settle
    if (state == VoiceOrbState.completed) {
      final double settleScale = 0.88 + (0.04 * stateTransition);
      canvas.drawCircle(
        center,
        maxR * settleScale,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0
          ..color = ringColor.withValues(alpha: 0.72 * stateTransition),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _VoiceRingsPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.stateTransition != stateTransition ||
        oldDelegate.state != state ||
        oldDelegate.previousState != previousState ||
        oldDelegate.ringColor != ringColor ||
        oldDelegate.secondaryDotColor != secondaryDotColor;
  }
}
