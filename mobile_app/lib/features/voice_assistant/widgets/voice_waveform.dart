import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'voice_orb_stage.dart';

/// Audio-reactive 11-bar center-weighted golden acoustic equalizer rendered at
/// 60fps inside a RepaintBoundary with smooth amplitude interpolation and
/// calm collapse when paused or silent.
class VoiceWaveform extends StatefulWidget {
  const VoiceWaveform({
    super.key,
    required this.state,
    this.soundLevelListenable,
  });

  final VoiceOrbState state;
  final ValueListenable<double>? soundLevelListenable;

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
      duration: const Duration(milliseconds: 280),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) ||
        widget.state == VoiceOrbState.paused ||
        widget.state == VoiceOrbState.error) {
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
      final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
      if (reduceMotion) {
        _waveController.stop();
        _intensityController.value = _isActiveState(widget.state) ? 1.0 : 0.0;
      } else {
        if (_isActiveState(widget.state)) {
          if (!_waveController.isAnimating) {
            _waveController.repeat();
          }
          _intensityController.forward();
        } else {
          _intensityController.reverse();
          if (widget.state == VoiceOrbState.paused ||
              widget.state == VoiceOrbState.error) {
            _waveController.stop();
          } else if (!_waveController.isAnimating) {
            _waveController.repeat();
          }
        }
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

    final Listenable waveListenable = widget.soundLevelListenable != null
        ? Listenable.merge(<Listenable>[
            _waveController,
            intensityEase,
            widget.soundLevelListenable!,
          ])
        : Listenable.merge(<Listenable>[_waveController, intensityEase]);

    return RepaintBoundary(
      child: SizedBox(
        width: 148,
        height: 44,
        child: AnimatedBuilder(
          animation: waveListenable,
          builder: (BuildContext context, Widget? _) {
            return CustomPaint(
              painter: _EqualizerPainter(
                phase: _waveController.value,
                intensity: intensityEase.value,
                audioLevel: widget.soundLevelListenable?.value ?? 0.0,
                hasAudioStream: widget.soundLevelListenable != null,
                state: widget.state,
                barColor: colorScheme.primary,
              ),
            );
          },
        ),
      ),
    );
  }
}

class _EqualizerPainter extends CustomPainter {
  const _EqualizerPainter({
    required this.phase,
    required this.intensity,
    required this.audioLevel,
    required this.hasAudioStream,
    required this.state,
    required this.barColor,
  });

  final double phase;
  final double intensity;
  final double audioLevel;
  final bool hasAudioStream;
  final VoiceOrbState state;
  final Color barColor;
  static final Paint _barPaint = Paint();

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
      final double idleHeight = 6.0 + (8.0 * weight);

      final double activeWave;
      final double maxAmplitude;
      if (state == VoiceOrbState.speaking) {
        final double speechGain =
            hasAudioStream ? (0.45 + 0.55 * audioLevel) : 1.0;
        activeWave = ((math.sin(t * 2.0 + (i * 0.68)) * 0.6 +
                    math.sin(t * 3.7 - (i * 0.45)) * 0.4 +
                    1.0) /
                2.0) *
            speechGain;
        maxAmplitude = 34.0;
      } else if (state == VoiceOrbState.processing) {
        activeWave = (math.sin(t * 1.4 - (i * 0.55)) + 1.0) / 2.0;
        maxAmplitude = 14.0;
      } else if (state == VoiceOrbState.listening) {
        final double ripple = (math.sin(t * 1.5 + (i * 0.72)) + 1.0) / 2.0;
        final double liveDrive =
            hasAudioStream ? (0.12 + 0.88 * audioLevel) : 0.72;
        activeWave = (0.20 + 0.80 * ripple) * liveDrive;
        maxAmplitude = 30.0;
      } else {
        activeWave = 0.0;
        maxAmplitude = 0.0;
      }

      final double activeHeight = 7.0 + (activeWave * maxAmplitude * weight);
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

      final double alpha = 0.38 + (0.62 * intensity * (0.60 + 0.40 * weight));
      _barPaint.color = barColor.withValues(alpha: alpha.clamp(0.0, 1.0));
      canvas.drawRRect(rect, _barPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _EqualizerPainter oldDelegate) {
    return oldDelegate.phase != phase ||
        oldDelegate.intensity != intensity ||
        oldDelegate.audioLevel != audioLevel ||
        oldDelegate.hasAudioStream != hasAudioStream ||
        oldDelegate.state != state ||
        oldDelegate.barColor != barColor;
  }
}
