import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/constants/neo_constants.dart';
import '../../core/theme/neo_colors.dart';

/// Displays the original sculpted obsidian & amber-gold (or Wabi Light
/// sandstone/gold) 3D NEO AI logo with smooth radial edge feathering and optional
/// dual-theme entrance reveal, breathing glow, and gentle levitation.
class NeoEmblemView extends StatefulWidget {
  const NeoEmblemView({
    super.key,
    this.size = 112,
    this.glowIntensity = 0.28,
    this.showBorder = false,
    this.featherEdges = false,
    this.imageScale = 1.0,
    this.animateEntrance = false,
    this.animatePulse = false,
    this.levitate = false,
  });

  final double size;
  final double glowIntensity;
  final bool showBorder;
  final bool featherEdges;
  final double imageScale;
  final bool animateEntrance;
  final bool animatePulse;
  final bool levitate;

  @override
  State<NeoEmblemView> createState() => _NeoEmblemViewState();
}

class _NeoEmblemViewState extends State<NeoEmblemView>
    with TickerProviderStateMixin {
  late final AnimationController _entranceController;
  late final AnimationController _pulseController;

  bool get _needsLoop => widget.animatePulse || widget.levitate;

  @override
  void initState() {
    super.initState();
    _entranceController = AnimationController(
      vsync: this,
      value: widget.animateEntrance ? 0.0 : 1.0,
      duration: const Duration(milliseconds: 540),
    );
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3800),
    );
    if (widget.animateEntrance) {
      _entranceController.forward();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion) {
      _entranceController.value = 1.0;
      _pulseController.stop();
    } else if (_needsLoop && !_pulseController.isAnimating) {
      _pulseController.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _entranceController.dispose();
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color ringColor = NeoColors.accentTextFor(context);
    final String assetPath = isDark
        ? NeoConstants.emblemAssetPath
        : NeoConstants.emblemLightAssetPath;

    Widget artwork = Image.asset(
      assetPath,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.high,
      errorBuilder: (_, _, _) => Icon(
        Icons.diamond_rounded,
        size: widget.size * 0.45,
        color: ringColor,
      ),
    );

    final double effectiveScale =
        widget.imageScale != 1.0
            ? widget.imageScale
            : (widget.showBorder ? 1.14 : 1.0);
    if (effectiveScale != 1.0) {
      artwork = Transform.scale(
        scale: effectiveScale,
        child: artwork,
      );
    }

    if (widget.showBorder) {
      artwork = Padding(
        padding: EdgeInsets.all(widget.size * 0.08),
        child: artwork,
      );
    }

    if (widget.featherEdges) {
      artwork = ShaderMask(
        shaderCallback: (Rect bounds) {
          return const RadialGradient(
            colors: <Color>[
              Colors.white,
              Colors.white,
              Colors.transparent,
            ],
            stops: <double>[0.0, 0.62, 0.96],
          ).createShader(bounds);
        },
        blendMode: BlendMode.dstIn,
        child: artwork,
      );
    }

    final Animation<double> entranceEase = CurvedAnimation(
      parent: _entranceController,
      curve: Curves.easeOutCubic,
    );

    final Color auraColor =
        isDark ? NeoColors.accentAmber : NeoColors.lightPrimary;

    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[entranceEase, _pulseController]),
      builder: (BuildContext context, Widget? child) {
        final double enter = entranceEase.value;
        final double breath =
            _needsLoop ? math.sin(_pulseController.value * math.pi) : 0.0;
        final double dy = widget.levitate ? (-4.0 * breath) : 0.0;
        final double scalePulse =
            widget.animatePulse ? (1.0 + (0.022 * breath)) : 1.0;
        final double scaleEnter = 0.90 + (0.10 * enter);
        final double tiltX = (1.0 - enter) * (10 * math.pi / 180);

        final double baseAlpha =
            isDark ? widget.glowIntensity : widget.glowIntensity * 0.52;
        final double dynamicAlpha = widget.animatePulse
            ? (baseAlpha * (0.78 + (0.34 * breath))).clamp(0.0, 1.0)
            : baseAlpha;

        final Matrix4 transform = Matrix4.identity()
          ..setEntry(3, 2, 0.0012)
          ..rotateX(tiltX)
          ..scaleByDouble(scaleEnter * scalePulse, scaleEnter * scalePulse, 1.0, 1.0);

        return Opacity(
          opacity: enter,
          child: Transform.translate(
            offset: Offset(0, dy),
            child: Transform(
              alignment: Alignment.center,
              transform: transform,
              child: Container(
                width: widget.size,
                height: widget.size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.showBorder
                      ? (isDark
                          ? const Color(0xFF141215).withValues(alpha: 0.72)
                          : NeoColors.lightSurfaceContainer
                              .withValues(alpha: 0.65))
                      : Colors.transparent,
                  border: widget.showBorder
                      ? Border.all(
                          color: isDark
                              ? NeoColors.accentAmber.withValues(alpha: 0.52)
                              : NeoColors.lightOutlineVariant
                                  .withValues(alpha: 0.75),
                          width: isDark ? 1.5 : 1,
                        )
                      : null,
                  gradient: dynamicAlpha > 0 && !widget.showBorder
                      ? RadialGradient(
                          colors: <Color>[
                            auraColor.withValues(alpha: dynamicAlpha * 0.68),
                            auraColor.withValues(alpha: dynamicAlpha * 0.22),
                            Colors.transparent,
                          ],
                          stops: const <double>[0.0, 0.55, 0.92],
                        )
                      : null,
                  boxShadow: dynamicAlpha > 0 && widget.showBorder
                      ? <BoxShadow>[
                          BoxShadow(
                            color: auraColor.withValues(alpha: dynamicAlpha),
                            blurRadius: widget.size * 0.34,
                            spreadRadius: widget.size * 0.02,
                          ),
                        ]
                      : null,
                ),
                clipBehavior:
                    widget.showBorder ? Clip.antiAlias : Clip.none,
                child: child,
              ),
            ),
          ),
        );
      },
      child: artwork,
    );
  }
}
