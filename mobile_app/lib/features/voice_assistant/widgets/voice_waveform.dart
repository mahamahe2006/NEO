import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'voice_orb_stage.dart';

/// Audio-reactive 11-bar center-weighted golden acoustic equalizer rendered at
/// 60fps via CustomPaint with smooth intensity easing across voice states.
class VoiceWaveform extends StatefulWidget {
  const VoiceWaveform({
    super.key,
    required this.state,
  });

  final VoiceOrbState state;

  @override
  State<VoiceWaveform> createState() => _VoiceWaveformState();
}

class _VoiceWaveformState extends State<VoiceWaveform>
    with TickerProviderStateMixin {
  late final AnimationController _waveController;
  late final AnimationController _intensityController;

  bool _isActiveState(VoiceOrbState s) =>
      s == VoiceOrbState.listening ||
      s == VoiceOrbState.processing ||
      s == VoiceOrbState.speaking;

  @override
  void initState() {
    super.initState();
    _waveController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1150),
    );
    _intensityController = AnimationController(
      vsync: this,
      value: _isActiveState(widget.state) ? 1.0 : 0.0,
      duration: const Duration(milliseconds: 320),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _waveController.stop();
      _intensityController.value = _isActiveState(widget.state) ? 1.0 : 0.0;
    } else if (!_waveController.isAnimating) {
      _waveController.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant VoiceWaveform oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state != widget.state) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _intensityController.value = _isActiveState(widget.state) ? 1.0 : 0.0;
      } else if (_isActiveState(widget.state)) {
        _intensityController.forward();
      } else {
        _intensityController.reverse();
      }
    }
  }

  @override
  void dispose() {
    _waveController.dispose();
    _intensityController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final Animation<double> intensityEase = CurvedAnimation(
      parent: _intensityController,
      curve: Curves.easeOutCubic,
    );

    return SizedBox(
      width: 148,
      height: 44,
      child: AnimatedBuilder(
        animation: Listenable.merge(
          <Listenable>[_waveController, intensityEase],
        ),
        builder: (BuildContext context, Widget? _) {
          return CustomPaint(
            painter: _EqualizerPainter(
              phase: _waveController.value,
              intensity: intensityEase.value,
              state: widget.state,
              barColor: colorScheme.primary,
            ),
          );
        },
      ),
    );
  }
}

class _EqualizerPainter extends CustomPainter {
  const _EqualizerPainter({
    required this.phase,
    required this.intensity,
    required this.state,
    required this.barColor,
  });

  final double phase;
  final double intensity;
  final VoiceOrbState state;
  final Color barColor;

  static const int _barCount = 11;
  static const List<double> _gaussianWeights = <double>[
    0.34,
    0.46,
    0.62,
    0.78,
    0.92,
    1.0,
    0.92,
    0.78,
    0.62,
    0.46,
    0.34,
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final double barWidth = 4.5;
    final double spacing =
        (size.width - (_barCount * barWidth)) / (_barCount - 1);
    final double centerY = size.height / 2;
    final double t = phase * 2 * math.pi;

    for (int i = 0; i < _barCount; i++) {
      final double weight = _gaussianWeights[i];
      final double idleHeight = 6.0 + (12.0 * weight);

      final double activeWave;
      if (state == VoiceOrbState.speaking) {
        activeWave = (math.sin(t * 2.0 + (i * 0.68)) * 0.6 +
                math.sin(t * 3.7 - (i * 0.45)) * 0.4 +
                1.0) /
            2.0;
      } else if (state == VoiceOrbState.processing) {
        activeWave = (math.sin(t * 1.4 - (i * 0.55)) + 1.0) / 2.0;
      } else {
        activeWave = (math.sin(t * 1.3 + (i * 0.72)) + 1.0) / 2.0;
      }

      final double maxAmplitude = state == VoiceOrbState.speaking ? 34.0 : 28.0;
      final double activeHeight = 8.0 + (activeWave * maxAmplitude * weight);
      final double h = idleHeight + ((activeHeight - idleHeight) * intensity);

      final double left = i * (barWidth + spacing);
      final RRect rect = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(left + barWidth / 2, centerY),
          width: barWidth,
          height: h.clamp(6.0, size.height),
        ),
        const Radius.circular(999),
      );

      final double alpha = 0.42 + (0.58 * intensity * (0.65 + 0.35 * weight));
      canvas.drawRRect(
        rect,
        Paint()..color = barColor.withValues(alpha: alpha.clamp(0.0, 1.0)),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _EqualizerPainter oldDelegate) {
    return oldDelegate.phase != phase ||
        oldDelegate.intensity != intensity ||
        oldDelegate.state != state ||
        oldDelegate.barColor != barColor;
  }
}
