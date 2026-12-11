import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/neo_constants.dart';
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
    this.showRippleRing = true,
  });

  final VoidCallback onTap;
  final double size;
  final Widget? child;
  final bool morphContour;
  final bool showRippleRing;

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
          height: widget.morphContour ? widget.size + 16 : widget.size + 4,
          child: AnimatedBuilder(
            animation: Listenable.merge(<Listenable>[domeEase, rippleEase]),
            builder: (BuildContext context, Widget? child) {
              final double floatY =
                  widget.morphContour ? 0.0 : -6.0 * domeEase.value;
              final double domeScale = widget.morphContour
                  ? 1.0 + (0.04 * domeEase.value)
                  : 1.0 + (0.025 * domeEase.value);
              final double morphTilt =
                  widget.morphContour ? (2 * math.pi / 180) * domeEase.value : 0.0;
              final double sphereDiameter =
                  widget.morphContour ? widget.size * 0.84 : widget.size * 0.88;

              final bool isDark =
                  Theme.of(context).brightness == Brightness.dark;
              final Color ringColor = NeoColors.accentTextFor(context);
              final String orbAssetPath = isDark
                  ? NeoConstants.glassOrbAssetPath
                  : NeoConstants.glassOrbLightAssetPath;

              return Stack(
                alignment: Alignment.center,
                children: <Widget>[
                  if (widget.showRippleRing)
                    CustomPaint(
                      size: Size(
                        widget.size + 32,
                        widget.morphContour ? widget.size + 16 : widget.size + 4,
                      ),
                      painter: _RippleRingPainter(
                        rippleProgress: rippleEase.value,
                        ringColor: ringColor,
                      ),
                    ),
                  Transform.translate(
                    offset: Offset(0, floatY),
                    child: Transform.scale(
                      scale: domeScale,
                      child: Transform.rotate(
                        angle: morphTilt,
                        child: Container(
                          width: sphereDiameter,
                          height: sphereDiameter,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            boxShadow: isDark
                                ? <BoxShadow>[
                                    BoxShadow(
                                      color: NeoColors.accentAmber.withValues(
                                        alpha: 0.24 + (0.08 * domeEase.value),
                                      ),
                                      blurRadius: 24,
                                    ),
                                  ]
                                : <BoxShadow>[
                                    BoxShadow(
                                      color: const Color(0xFF995408)
                                          .withValues(alpha: 0.12),
                                      blurRadius: 20,
                                      offset: const Offset(0, 6),
                                    ),
                                  ],
                          ),
                          child: ShaderMask(
                            shaderCallback: (Rect bounds) {
                              return const RadialGradient(
                                colors: <Color>[
                                  Colors.white,
                                  Colors.white,
                                  Colors.transparent,
                                ],
                                stops: <double>[0.0, 0.78, 1.0],
                              ).createShader(bounds);
                            },
                            blendMode: BlendMode.dstIn,
                            child: ClipOval(
                              child: Transform.scale(
                                scale: 1.06,
                                child: Image.asset(
                                  orbAssetPath,
                                  fit: BoxFit.cover,
                                  filterQuality: FilterQuality.high,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (child != null)
                    Transform.translate(
                      offset: Offset(0, floatY),
                      child: child,
                    ),
                ],
              );
            },
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

class _RippleRingPainter extends CustomPainter {
  _RippleRingPainter({
    required this.rippleProgress,
    required this.ringColor,
  });

  final double rippleProgress;
  final Color ringColor;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = Offset(size.width / 2, size.height / 2);
    // Matches Stitch `w-40 h-32` with `inset-2 rounded-full` elliptical halo
    final double baseWidth = size.width - 14;
    final double baseHeight = size.height - 12;

    // Subtle resting golden hairline oval around the smoked glass sphere
    canvas.drawOval(
      Rect.fromCenter(center: center, width: baseWidth, height: baseHeight),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = ringColor.withValues(alpha: 0.45),
    );

    // Stitch ringRipple: scale(0.9 -> 1.28), opacity(0.55 -> 0.0)
    final double scale = 0.9 + (rippleProgress * 0.36);
    final double rippleAlpha = (1.0 - rippleProgress).clamp(0.0, 1.0) * 0.55;
    canvas.drawOval(
      Rect.fromCenter(
        center: center,
        width: baseWidth * scale,
        height: baseHeight * scale,
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = ringColor.withValues(alpha: rippleAlpha),
    );
  }

  @override
  bool shouldRepaint(covariant _RippleRingPainter oldDelegate) =>
      oldDelegate.rippleProgress != rippleProgress ||
      oldDelegate.ringColor != ringColor;
}

/// Floating 3D translucent glass sphere cluster from Figma Welcome (Dark & Wabi Light).
class ObsidianOrbCluster extends StatelessWidget {
  const ObsidianOrbCluster({super.key, this.height = 200});

  final double height;

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final String assetPath = isDark
        ? NeoConstants.welcomeClusterDarkAssetPath
        : NeoConstants.welcomeClusterLightAssetPath;

    return SizedBox(
      width: double.infinity,
      height: height,
      child: ShaderMask(
        shaderCallback: (Rect bounds) {
          return const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[
              Colors.white,
              Colors.white,
              Colors.transparent,
            ],
            stops: <double>[0.0, 0.76, 1.0],
          ).createShader(bounds);
        },
        blendMode: BlendMode.dstIn,
        child: Image.asset(
          assetPath,
          fit: BoxFit.cover,
          alignment: Alignment.topCenter,
          filterQuality: FilterQuality.high,
        ),
      ),
    );
  }
}
