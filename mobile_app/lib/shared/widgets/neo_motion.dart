import 'dart:async';

import 'package:flutter/material.dart';

/// Centralized NEO AI Motion Design System tokens & helpers.
/// Every animation across startup, navigation, voice, chat, and interactive
/// controls shares these calibrated durations, curves, and distances while
/// strictly respecting `MediaQuery.disableAnimationsOf(context)`.
class NeoMotion {
  NeoMotion._();

  // Calibrated durations
  static const Duration tapFeedback = Duration(milliseconds: 110);
  static const Duration iconTransition = Duration(milliseconds: 150);
  static const Duration stateChange = Duration(milliseconds: 160);
  static const Duration overlay = Duration(milliseconds: 175);
  static const Duration cardExpand = Duration(milliseconds: 210);
  static const Duration routeEnter = Duration(milliseconds: 220);
  static const Duration routeExit = Duration(milliseconds: 180);
  static const Duration sheetEnter = Duration(milliseconds: 240);
  static const Duration sheetExit = Duration(milliseconds: 180);
  static const Duration dialogEnter = Duration(milliseconds: 190);
  static const Duration themeSwitch = Duration(milliseconds: 200);
  static const Duration logoReveal = Duration(milliseconds: 2000);

  // Calibrated curves (restrained, purposeful, zero exaggerated bounce)
  static const Curve entranceCurve = Curves.easeOutCubic;
  static const Curve screenCurve = Curves.easeInOutCubic;
  static const Curve microCurve = Curves.easeOut;
  static const Curve exitCurve = Curves.easeIn;

  // Restrained spatial displacement & tactile scales
  static const double microOffsetY = 4.0;
  static const double entranceOffsetY = 10.0;
  static const double routeSlideFraction = 0.035;
  static const double tapScale = 0.975;
  static const double iconTapScale = 0.93;

  /// Shared modal sheet entrance/exit style respecting motion consistency.
  static const AnimationStyle sheetAnimationStyle = AnimationStyle(
    duration: sheetEnter,
    reverseDuration: sheetExit,
    curve: entranceCurve,
    reverseCurve: exitCurve,
  );

  /// Returns `Duration.zero` when system reduced-motion is enabled.
  static Duration effectiveDuration(BuildContext context, Duration base) {
    return MediaQuery.disableAnimationsOf(context) ? Duration.zero : base;
  }
}

/// Reusable tactile press-down feedback wrapper (`110ms`, `0.975` scale) that
/// respects disabled state and `MediaQuery.disableAnimations`.
class NeoTactileScale extends StatefulWidget {
  const NeoTactileScale({
    super.key,
    required this.child,
    this.enabled = true,
    this.pressedScale = NeoMotion.tapScale,
  });

  final Widget child;
  final bool enabled;
  final double pressedScale;

  @override
  State<NeoTactileScale> createState() => _NeoTactileScaleState();
}

class _NeoTactileScaleState extends State<NeoTactileScale> {
  bool _pressed = false;

  void _setPressed(bool next) {
    if (_pressed != next && mounted) {
      setState(() => _pressed = next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
    final Duration duration =
        reduceMotion ? Duration.zero : NeoMotion.tapFeedback;
    final double scale =
        (!reduceMotion && widget.enabled && _pressed) ? widget.pressedScale : 1.0;

    return Listener(
      onPointerDown: (_) {
        if (widget.enabled && !reduceMotion) {
          _setPressed(true);
        }
      },
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: AnimatedScale(
        scale: scale,
        duration: duration,
        curve: _pressed ? NeoMotion.microCurve : NeoMotion.entranceCurve,
        child: widget.child,
      ),
    );
  }
}

/// Staggered entrance animation (fade + restrained 10px upward settle) that
/// uses [NeoMotion] tokens and skips motion cleanly in reduced-motion mode.
class NeoEntranceFadeSlide extends StatefulWidget {
  const NeoEntranceFadeSlide({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.duration = NeoMotion.cardExpand,
    this.offsetY = NeoMotion.entranceOffsetY,
  });

  final Widget child;
  final Duration delay;
  final Duration duration;
  final double offsetY;

  @override
  State<NeoEntranceFadeSlide> createState() => _NeoEntranceFadeSlideState();
}

class _NeoEntranceFadeSlideState extends State<NeoEntranceFadeSlide>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  Timer? _delayTimer;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _delayTimer?.cancel();
      _controller.value = 1.0;
      _started = true;
      return;
    }
    if (!_started) {
      _started = true;
      if (widget.delay == Duration.zero) {
        _controller.forward();
      } else {
        _delayTimer = Timer(widget.delay, () {
          if (mounted && !_controller.isCompleted) {
            _controller.forward();
          }
        });
      }
    }
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Animation<double> curve = CurvedAnimation(
      parent: _controller,
      curve: NeoMotion.entranceCurve,
    );

    return AnimatedBuilder(
      animation: curve,
      builder: (BuildContext context, Widget? child) {
        return Opacity(
          opacity: curve.value,
          child: Transform.translate(
            offset: Offset(0, widget.offsetY * (1.0 - curve.value)),
            child: child,
          ),
        );
      },
      child: widget.child,
    );
  }
}
