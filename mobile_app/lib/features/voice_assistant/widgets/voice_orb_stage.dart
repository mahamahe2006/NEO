import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../core/theme/neo_colors.dart';
import '../../../shared/widgets/neo_emblem_view.dart';
import '../../../shared/widgets/neo_motion.dart';

/// Seven purposeful voice interaction states matching the NEO AI Voice Assistant.
enum VoiceOrbState {
  idle('Idle', "I'm ready. What would you like to do?"),
  listening('Listening', "I'm listening..."),
  processing('Processing', 'Let me think...'),
  speaking('Speaking', "Here's what I found."),
  paused('Paused', 'Take your time.'),
  completed('Completed', 'Ready to listen'),
  error('Error', "I couldn't hear you clearly. Please try again.");

  const VoiceOrbState(this.label, this.statusText);
  final String label;
  final String statusText;
}

/// Centerpiece enlarged animated Voice Stage preserving the sculpted 3D NEO emblem
/// with audio-reactive listening breathing, calm paused stillness, orbital thinking
/// arcs, conversational speaking motion, and RepaintBoundary isolation.
class VoiceOrbStage extends StatefulWidget {
  const VoiceOrbStage({
    super.key,
    required this.state,
    required this.onTapOrb,
    this.soundLevelListenable,
    this.size = 308,
  });

  final VoiceOrbState state;
  final VoidCallback onTapOrb;
  final ValueListenable<double>? soundLevelListenable;
  final double size;

  @override
  State<VoiceOrbStage> createState() => _VoiceOrbStageState();
}

class _VoiceOrbStageState extends State<VoiceOrbStage>
    with TickerProviderStateMixin {
  late final AnimationController _loopController;
  late final AnimationController _stateController;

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

  bool get _shouldAnimateLoop =>
      widget.state != VoiceOrbState.paused &&
      widget.state != VoiceOrbState.error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion || !_shouldAnimateLoop) {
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
      final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
      if (reduceMotion) {
        _loopController.stop();
        _stateController.value = 1.0;
      } else {
        if (_shouldAnimateLoop && !_loopController.isAnimating) {
          _loopController.repeat();
        } else if (!_shouldAnimateLoop && _loopController.isAnimating) {
          _loopController.stop();
        }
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

  (double scale, double glow) _motionTarget(
    VoiceOrbState state,
    double t,
    double audioLevel,
  ) {
    return switch (state) {
      VoiceOrbState.idle => (
          1.0 + (math.sin(t) * 0.016),
          0.16 + (0.04 * ((math.sin(t) + 1) / 2)),
        ),
      VoiceOrbState.listening => (
          1.015 + (math.sin(t * 1.4) * 0.012) + (audioLevel * 0.042),
          0.24 + (audioLevel * 0.24),
        ),
      VoiceOrbState.processing => (
          0.974 + (math.sin(t * 1.8) * 0.010),
          0.24,
        ),
      VoiceOrbState.speaking => (
          1.015 +
              (audioLevel * 0.032) +
              ((math.sin(t * 2.0) * 0.65 + math.sin(t * 3.4) * 0.35) * 0.022),
          0.32 + (audioLevel * 0.16),
        ),
      VoiceOrbState.paused => (1.0, 0.08),
      VoiceOrbState.completed => (1.02, 0.26),
      VoiceOrbState.error => (1.0, 0.14),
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

    final Listenable stageListenable = widget.soundLevelListenable != null
        ? Listenable.merge(<Listenable>[
            _loopController,
            stateEase,
            widget.soundLevelListenable!,
          ])
        : Listenable.merge(<Listenable>[_loopController, stateEase]);

    return NeoTactileScale(
      enabled: !MediaQuery.disableAnimationsOf(context),
      pressedScale: 0.955,
      child: GestureDetector(
        onTap: widget.onTapOrb,
        child: SizedBox(
          width: orbStageSize,
          height: orbStageSize,
          child: Stack(
            alignment: Alignment.center,
            children: <Widget>[
              Positioned.fill(
                child: RepaintBoundary(
                  child: AnimatedBuilder(
                    animation: stageListenable,
                    builder: (BuildContext context, Widget? _) {
                      return CustomPaint(
                        painter: _VoiceRingsPainter(
                          progress: _loopController.value,
                          stateTransition: stateEase.value,
                          audioLevel: widget.soundLevelListenable?.value ?? 0.0,
                          state: widget.state,
                          previousState: _previousState,
                          ringColor: widget.state == VoiceOrbState.error
                              ? colorScheme.error
                              : accentColor,
                          secondaryDotColor: colorScheme.onSurface,
                        ),
                      );
                    },
                  ),
                ),
              ),
              RepaintBoundary(
                child: AnimatedBuilder(
                  animation: stageListenable,
                  builder: (BuildContext context, Widget? child) {
                    final double t = _loopController.value * 2 * math.pi;
                    final double audioLevel =
                        widget.soundLevelListenable?.value ?? 0.0;
                    final (double prevScale, double prevGlow) =
                        _motionTarget(_previousState, t, audioLevel);
                    final (double nextScale, double nextGlow) =
                        _motionTarget(widget.state, t, audioLevel);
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
              ),
              Positioned(
                bottom: 12,
                child: AnimatedOpacity(
                  opacity: isCompleted ? 1.0 : 0.0,
                  duration: NeoMotion.effectiveDuration(
                    context,
                    NeoMotion.cardExpand,
                  ),
                  child: AnimatedScale(
                    scale: isCompleted ? 1.0 : 0.90,
                    duration: NeoMotion.effectiveDuration(
                      context,
                      NeoMotion.cardExpand,
                    ),
                    curve: NeoMotion.entranceCurve,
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
    required this.audioLevel,
    required this.state,
    required this.previousState,
    required this.ringColor,
    required this.secondaryDotColor,
  });

  final double progress;
  final double stateTransition;
  final double audioLevel;
  final VoiceOrbState state;
  final VoiceOrbState previousState;
  final Color ringColor;
  final Color secondaryDotColor;

  final Paint _strokePaint = Paint()..style = PaintingStyle.stroke;
  final Paint _fillPaint = Paint();
  final Paint _shaderPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round;

  bool _isRippleState(VoiceOrbState s) =>
      s == VoiceOrbState.listening || s == VoiceOrbState.speaking;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = Offset(size.width / 2, size.height / 2);
    final double maxR = size.shortestSide * 0.48;
    final double t = progress * 2 * math.pi;

    // Paused / Error: calm minimal halo with reduced brightness & no motion distraction
    if (state == VoiceOrbState.paused || state == VoiceOrbState.error) {
      final double alpha = state == VoiceOrbState.paused ? 0.24 : 0.42;
      _strokePaint
        ..strokeWidth = 1.4
        ..color = ringColor.withValues(alpha: alpha);
      canvas.drawCircle(center, maxR * 0.80, _strokePaint);
      return;
    }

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
      final double alpha = state == VoiceOrbState.idle ? 0.70 : 0.94;
      _fillPaint.color = c.withValues(alpha: alpha);
      canvas.drawCircle(Offset(x, y), r, _fillPaint);
    }

    // Listening / Speaking: 3 staggered acoustic shockwave ripples driven smoothly by audio activity
    final double rippleWeight = _isRippleState(state)
        ? (_isRippleState(previousState) ? 1.0 : stateTransition)
        : (_isRippleState(previousState) ? (1.0 - stateTransition) : 0.0);

    if (rippleWeight > 0.01) {
      final double activityBoost =
          state == VoiceOrbState.listening ? (0.45 + audioLevel * 0.55) : 0.85;
      for (final double phase in <double>[0.0, 0.33, 0.66]) {
        final double p = (progress + phase) % 1.0;
        final double eased = Curves.easeOutCubic.transform(p);
        final double radius =
            (maxR * 0.72) + (eased * maxR * (0.20 + audioLevel * 0.12));
        final double alpha =
            ((1.0 - p) * (1.0 - p)) * 0.52 * rippleWeight * activityBoost;
        _strokePaint
          ..strokeWidth = 1.6
          ..color = ringColor.withValues(alpha: alpha);
        canvas.drawCircle(center, radius, _strokePaint);
      }
      // Warm inner acoustic rim pulse responsive to mic volume
      _strokePaint
        ..strokeWidth = 1.3 + (audioLevel * 1.1)
        ..color = ringColor.withValues(
          alpha: (0.20 + audioLevel * 0.34) * rippleWeight,
        );
      canvas.drawCircle(
        center,
        maxR * (0.76 + (audioLevel * 0.03)),
        _strokePaint,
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
      _shaderPaint
        ..strokeWidth = 2.6
        ..shader = SweepGradient(
          transform: GradientRotation(t * 1.6),
          colors: <Color>[
            Colors.transparent,
            ringColor.withValues(alpha: 0.35 * procWeight),
            ringColor.withValues(alpha: procWeight),
          ],
          stops: const <double>[0.0, 0.55, 1.0],
        ).createShader(outerRect);
      canvas.drawCircle(center, maxR * 0.94, _shaderPaint);

      final Rect innerRect = Rect.fromCircle(center: center, radius: maxR * 0.85);
      _shaderPaint
        ..strokeWidth = 1.5
        ..shader = SweepGradient(
          transform: GradientRotation(-t * 1.2),
          colors: <Color>[
            Colors.transparent,
            ringColor.withValues(alpha: 0.22 * procWeight),
            ringColor.withValues(alpha: 0.65 * procWeight),
          ],
          stops: const <double>[0.1, 0.65, 1.0],
        ).createShader(innerRect);
      canvas.drawCircle(center, maxR * 0.85, _shaderPaint);
    }

    // Completed: golden lock halo ring expanding softly on settle
    if (state == VoiceOrbState.completed) {
      final double settleScale = 0.88 + (0.04 * stateTransition);
      _strokePaint
        ..strokeWidth = 2.0
        ..color = ringColor.withValues(alpha: 0.72 * stateTransition);
      canvas.drawCircle(center, maxR * settleScale, _strokePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _VoiceRingsPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.stateTransition != stateTransition ||
        oldDelegate.audioLevel != audioLevel ||
        oldDelegate.state != state ||
        oldDelegate.previousState != previousState ||
        oldDelegate.ringColor != ringColor ||
        oldDelegate.secondaryDotColor != secondaryDotColor;
  }
}
