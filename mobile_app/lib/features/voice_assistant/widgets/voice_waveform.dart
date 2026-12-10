import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'voice_orb_stage.dart';

/// Audio-reactive 7-bar golden waveform matching the Stitch Voice Orb design.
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
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  static const List<double> _idleHeights = <double>[14, 22, 12, 28, 16, 22, 14];

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 950),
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
    final bool isActive = widget.state == VoiceOrbState.listening ||
        widget.state == VoiceOrbState.processing ||
        widget.state == VoiceOrbState.speaking;

    return SizedBox(
      height: 36,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (BuildContext context, Widget? _) {
          return Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List<Widget>.generate(_idleHeights.length, (int i) {
              final double targetHeight;
              if (!isActive) {
                targetHeight = _idleHeights[i] * 0.65;
              } else {
                final double speed =
                    widget.state == VoiceOrbState.speaking ? 2.0 : 1.0;
                final double wave = (math.sin(
                          (_controller.value * 2 * math.pi * speed) + (i * 0.75),
                        ) +
                        1) /
                    2;
                final double amplitude =
                    widget.state == VoiceOrbState.speaking ? 26 : 20;
                targetHeight = 8 + (wave * amplitude);
              }

              return AnimatedContainer(
                duration: const Duration(milliseconds: 90),
                width: 4,
                height: targetHeight,
                margin: const EdgeInsets.symmetric(horizontal: 3),
                decoration: BoxDecoration(
                  color: isActive
                      ? colorScheme.primary
                      : colorScheme.primary.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(999),
                ),
              );
            }),
          );
        },
      ),
    );
  }
}
