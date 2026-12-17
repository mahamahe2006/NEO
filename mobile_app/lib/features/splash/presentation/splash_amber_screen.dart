import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/neo_constants.dart';
import '../../../core/routes/app_routes.dart';
import '../../../core/theme/neo_colors.dart';
import '../../../core/theme/theme_provider.dart';
import '../../../services/authentication/auth_service.dart';
import '../../../services/startup/startup_state_service.dart';
import '../../../shared/widgets/neo_brand_pill.dart';
import '../../../shared/widgets/neo_emblem_view.dart';
import '../../../shared/widgets/neo_scaffold_frame.dart';
import '../../authentication/presentation/login_screen.dart';
import '../../chat/presentation/chat_screen.dart';
import '../../voice_assistant/presentation/voice_orb_screen.dart';
import '../widgets/liquid_orb_cta.dart';
import '../widgets/splash_drag_effects.dart';
import 'morph_dark_screen.dart';
import 'welcome_dark_screen.dart';

/// Screen 1: Stitch `splash_neo_ai_amber` preserving exact layout, typography,
/// theme toggle, and navigation while adding upward drag-to-edge morph ball physics:
/// - Light Mode: Champagne gold (#D4AF37 / #E6C280) tether, rim glow, & radial ripple
/// - Dark Mode: Glowing warm amber (#F59E0B / #FBBF24) tether, rim glow, & radial ripple
/// - Early release returns via damped SpringSimulation (mass: 1, stiffness: 280, damping: 22)
/// - Edge contact (orbTopEdgeY <= emblemBottomY) absorbs ball & reveals next screen
class SplashAmberScreen extends ConsumerStatefulWidget {
  const SplashAmberScreen({super.key});

  @override
  ConsumerState<SplashAmberScreen> createState() => _SplashAmberScreenState();
}

class _SplashAmberScreenState extends ConsumerState<SplashAmberScreen>
    with TickerProviderStateMixin {
  final GlobalKey _stageStackKey = GlobalKey();
  final GlobalKey _emblemKey = GlobalKey();
  final GlobalKey _orbKey = GlobalKey();
  final GlobalKey _orbAnchorKey = GlobalKey();

  late final AnimationController _logo3dController;
  late final AnimationController _enterUpController;
  late final AnimationController _breatheController;
  late final AnimationController _springController;
  late final AnimationController _tapLaunchController;
  late final AnimationController _absorbController;
  late final AnimationController _rippleController;

  bool _hasTriggered = false;
  bool _isDragging = false;
  bool _isAutoLaunching = false;

  double _dragOffsetY = 0.0;
  double _dragTouchScale = 1.0;
  double _stretchScaleX = 1.0;
  double _stretchScaleY = 1.0;
  double _maxUpwardTravel = 180.0;

  Offset? _emblemCenter;
  double? _emblemBottomEdgeY;
  Offset? _anchorCenter;
  double? _restOrbTopY;
  Offset? _liveOrbCenter;

  Timer? _enterDelayTimer;
  Timer? _navTimer;
  Timer? _autoRouteTimer;
  Timer? _validationTimeoutTimer;

  Future<String>? _startupRouteFuture;
  String? _resolvedRoute;

  bool get _enteringWorkspace => _isAutoLaunching || _hasTriggered;

  double get _dragProgress => _maxUpwardTravel > 0
      ? (-_dragOffsetY / _maxUpwardTravel).clamp(0.0, 1.0)
      : 0.0;

  @override
  void initState() {
    super.initState();
    _logo3dController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
    _enterUpController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
    _breatheController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 4200),
    );
    _springController = AnimationController.unbounded(vsync: this)
      ..addListener(_onSpringTick);
    _tapLaunchController =
        AnimationController(
            vsync: this,
            duration: const Duration(milliseconds: 850),
          )
          ..addListener(_onTapLaunchTick)
          ..addStatusListener(_onTapLaunchStatus);
    _absorbController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 550),
    );
    _rippleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1450),
    );

    _logo3dController.forward();
    _enterDelayTimer = Timer(const Duration(milliseconds: 120), () {
      if (mounted) {
        _enterUpController.forward();
      }
    });

    _startupRouteFuture = _resolveStartupDestination();
    _scheduleAutoRouteTimer();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _measureBoundingBoxes();
      }
    });
  }

  Future<String> _resolveStartupDestination() async {
    try {
      final StartupStateNotifier startup = ref.read(
        startupStateProvider.notifier,
      );
      final AuthSessionNotifier authNotifier = ref.read(
        authSessionProvider.notifier,
      );

      await startup.ensureLoaded();
      final Completer<AuthSessionValidationResult> completer =
          Completer<AuthSessionValidationResult>();
      _validationTimeoutTimer?.cancel();
      _validationTimeoutTimer = Timer(const Duration(seconds: 4), () {
        if (!completer.isCompleted) {
          completer.complete(
            const AuthSessionValidationResult(
              status: SessionValidationStatus.networkUnavailable,
              message: 'Session verification timed out. Please sign in.',
            ),
          );
        }
      });
      unawaited(
        authNotifier.restoreAndValidateSession().then((res) {
          if (!completer.isCompleted) {
            completer.complete(res);
          }
        }).catchError((_) {
          if (!completer.isCompleted) {
            completer.complete(
              const AuthSessionValidationResult(
                status: SessionValidationStatus.networkUnavailable,
                message: 'Unable to verify your session. Please sign in.',
              ),
            );
          }
        }),
      );

      final AuthSessionValidationResult validation = await completer.future;
      _validationTimeoutTimer?.cancel();
      if (!mounted) {
        return AppRoutes.welcome;
      }

      final String route = await startup.resolvePostSplashRoute(validation);
      _resolvedRoute = route;
      return route;
    } catch (_) {
      _resolvedRoute = AppRoutes.welcome;
      return AppRoutes.welcome;
    }
  }

  void _scheduleAutoRouteTimer() {
    _autoRouteTimer?.cancel();
    _autoRouteTimer = Timer(const Duration(milliseconds: 1850), () {
      unawaited(_handleAutoSplashComplete());
    });
  }

  Future<void> _handleAutoSplashComplete() async {
    if (!mounted || _hasTriggered || _isDragging || _isAutoLaunching) {
      return;
    }
    final String target =
        _resolvedRoute ??
        await (_startupRouteFuture ?? Future<String>.value(AppRoutes.morph));
    if (!mounted || _hasTriggered || _isDragging || _isAutoLaunching) {
      return;
    }
    setState(() {
      _hasTriggered = true;
    });
    _navigateToRoute(target);
  }

  void _navigateToRoute(String route) {
    if (!mounted) {
      return;
    }
    final GoRouter? router = GoRouter.maybeOf(context);
    if (router != null) {
      router.go(route);
      return;
    }
    final Widget destination = switch (route) {
      AppRoutes.chat => const ChatScreen(),
      AppRoutes.voiceOrb => const VoiceOrbScreen(),
      AppRoutes.login => const LoginScreen(),
      AppRoutes.welcome => const WelcomeDarkScreen(),
      _ => const MorphDarkScreen(),
    };
    Navigator.of(context)
        .pushReplacement(buildSplashMorphRevealRoute(destination));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _logo3dController.value = 1.0;
      _enterUpController.value = 1.0;
      _breatheController.stop();
    } else if (!_breatheController.isAnimating) {
      _breatheController.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _enterDelayTimer?.cancel();
    _navTimer?.cancel();
    _autoRouteTimer?.cancel();
    _validationTimeoutTimer?.cancel();
    _logo3dController.dispose();
    _enterUpController.dispose();
    _breatheController.dispose();
    _springController.removeListener(_onSpringTick);
    _springController.dispose();
    _tapLaunchController.removeListener(_onTapLaunchTick);
    _tapLaunchController.removeStatusListener(_onTapLaunchStatus);
    _tapLaunchController.dispose();
    _absorbController.dispose();
    _rippleController.dispose();
    super.dispose();
  }

  void _measureBoundingBoxes() {
    final RenderBox? stackBox =
        _stageStackKey.currentContext?.findRenderObject() as RenderBox?;
    final RenderBox? emblemBox =
        _emblemKey.currentContext?.findRenderObject() as RenderBox?;
    final RenderBox? orbBox =
        _orbKey.currentContext?.findRenderObject() as RenderBox?;
    final RenderBox? anchorBox =
        _orbAnchorKey.currentContext?.findRenderObject() as RenderBox?;

    if (stackBox == null || emblemBox == null || orbBox == null) {
      return;
    }

    final Offset emblemBottomLeft = emblemBox.localToGlobal(
      Offset(0, emblemBox.size.height),
      ancestor: stackBox,
    );
    final Offset emblemCenter = emblemBox.localToGlobal(
      emblemBox.size.center(Offset.zero),
      ancestor: stackBox,
    );

    final Offset orbTopLeft = orbBox.localToGlobal(
      Offset.zero,
      ancestor: stackBox,
    );
    final Offset orbCenter = orbBox.localToGlobal(
      orbBox.size.center(Offset.zero),
      ancestor: stackBox,
    );

    final Offset anchorCenter = anchorBox != null
        ? anchorBox.localToGlobal(
            anchorBox.size.center(Offset.zero),
            ancestor: stackBox,
          )
        : Offset(orbCenter.dx, orbCenter.dy - _dragOffsetY);

    final double emblemBottomY = emblemBottomLeft.dy;
    // Measure resting top edge from the un-animated anchor center so idle
    // domeFloat never skews collision travel distance.
    final double restOrbTopY = anchorBox != null
        ? anchorCenter.dy - (orbBox.size.height / 2)
        : (orbTopLeft.dy - _dragOffsetY);
    final double travel = (restOrbTopY - emblemBottomY).clamp(32.0, 1200.0);

    _emblemCenter = emblemCenter;
    _emblemBottomEdgeY = emblemBottomY;
    _anchorCenter = anchorCenter;
    _restOrbTopY = restOrbTopY;
    _liveOrbCenter = orbCenter;
    _maxUpwardTravel = travel;
  }

  void _onSpringTick() {
    if (!mounted || _hasTriggered) {
      return;
    }
    setState(() {
      _dragOffsetY = _springController.value.clamp(-_maxUpwardTravel, 0.0);
      final double norm = _dragProgress;
      _dragTouchScale = 1.0 + (0.08 * norm);
      _stretchScaleX = 1.0;
      _stretchScaleY = 1.0;
      if (_anchorCenter != null) {
        _liveOrbCenter = Offset(
          _anchorCenter!.dx,
          _anchorCenter!.dy + _dragOffsetY,
        );
      }
    });
  }

  void _onTapLaunchTick() {
    if (!mounted || _hasTriggered) {
      return;
    }
    final double t = Curves.easeInOutCubic.transform(
      _tapLaunchController.value,
    );
    final double bell = math.sin(t * math.pi);
    setState(() {
      _dragOffsetY = -_maxUpwardTravel * t;
      _dragTouchScale = 1.08;
      _stretchScaleY = 1.0 + (0.12 * bell);
      _stretchScaleX = 1.0 - (0.06 * bell);
      if (_anchorCenter != null) {
        _liveOrbCenter = Offset(
          _anchorCenter!.dx,
          _anchorCenter!.dy + _dragOffsetY,
        );
      }
    });
    _checkEdgeCollision();
  }

  void _onTapLaunchStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && mounted && !_hasTriggered) {
      _triggerEdgeContact();
    }
  }

  void _handleDragStart(DragStartDetails details) {
    if (_hasTriggered || _isAutoLaunching) {
      return;
    }
    _autoRouteTimer?.cancel();
    _springController.stop();
    _measureBoundingBoxes();
    HapticFeedback.selectionClick();
    setState(() {
      _isDragging = true;
      _dragTouchScale = 1.08;
    });
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    if (_hasTriggered || _isAutoLaunching) {
      return;
    }
    if (_emblemBottomEdgeY == null || _restOrbTopY == null) {
      _measureBoundingBoxes();
    }

    final double nextOffset = (_dragOffsetY + details.delta.dy).clamp(
      -_maxUpwardTravel,
      0.0,
    );
    final double upwardSpeed = (-details.delta.dy).clamp(0.0, 28.0) / 28.0;

    setState(() {
      _isDragging = true;
      _dragOffsetY = nextOffset;
      _dragTouchScale = 1.08;
      _stretchScaleY = 1.0 + (0.14 * upwardSpeed);
      _stretchScaleX = 1.0 - (0.08 * upwardSpeed);
      if (_anchorCenter != null) {
        _liveOrbCenter = Offset(
          _anchorCenter!.dx,
          _anchorCenter!.dy + nextOffset,
        );
      }
    });

    _checkEdgeCollision();
  }

  void _handleDragEnd(DragEndDetails details) {
    if (_hasTriggered || _isAutoLaunching) {
      return;
    }
    _checkEdgeCollision();
    if (_hasTriggered) {
      return;
    }

    setState(() {
      _isDragging = false;
      _dragTouchScale = 1.0;
      _stretchScaleX = 1.0;
      _stretchScaleY = 1.0;
    });

    final SpringSimulation spring = SpringSimulation(
      const SpringDescription(mass: 1.0, stiffness: 280.0, damping: 22.0),
      _dragOffsetY,
      0.0,
      details.velocity.pixelsPerSecond.dy,
    );
    _springController.animateWith(spring);
  }

  void _checkEdgeCollision() {
    if (_hasTriggered) {
      return;
    }
    final RenderBox? stackBox =
        _stageStackKey.currentContext?.findRenderObject() as RenderBox?;
    final RenderBox? emblemBox =
        _emblemKey.currentContext?.findRenderObject() as RenderBox?;
    final RenderBox? orbBox =
        _orbKey.currentContext?.findRenderObject() as RenderBox?;

    if (stackBox != null && emblemBox != null && orbBox != null) {
      final double orbTopEdgeY = orbBox
          .localToGlobal(Offset.zero, ancestor: stackBox)
          .dy;
      final double emblemBottomY = emblemBox
          .localToGlobal(Offset(0, emblemBox.size.height), ancestor: stackBox)
          .dy;
      if (orbTopEdgeY <= emblemBottomY) {
        _triggerEdgeContact();
        return;
      }
    }

    if (_dragOffsetY <= -_maxUpwardTravel + 0.5 && _maxUpwardTravel > 0) {
      _triggerEdgeContact();
    }
  }

  void _triggerEdgeContact() {
    if (_hasTriggered) {
      return;
    }
    _autoRouteTimer?.cancel();
    _measureBoundingBoxes();
    _springController.stop();
    _tapLaunchController.stop();

    setState(() {
      _hasTriggered = true;
      _isDragging = false;
      _isAutoLaunching = false;
      _stretchScaleX = 1.0;
      _stretchScaleY = 1.0;
    });

    HapticFeedback.heavyImpact();
    _absorbController.forward(from: 0.0);
    _rippleController.forward(from: 0.0);

    _navTimer?.cancel();
    _navTimer = Timer(const Duration(milliseconds: 950), () {
      if (!mounted) {
        return;
      }
      final String? resolved = _resolvedRoute;
      if (resolved != null) {
        _navigateToRoute(resolved);
        return;
      }
      unawaited(
        (_startupRouteFuture ?? Future<String>.value(AppRoutes.morph)).then((
          String target,
        ) {
          if (mounted) {
            _navigateToRoute(target);
          }
        }),
      );
    });
  }

  void _handleOrbTap() {
    if (_hasTriggered || _isAutoLaunching) {
      return;
    }
    _autoRouteTimer?.cancel();
    _springController.stop();
    _measureBoundingBoxes();
    HapticFeedback.selectionClick();
    setState(() {
      _isAutoLaunching = true;
      _isDragging = false;
      _dragTouchScale = 1.08;
    });
    _tapLaunchController.forward(from: 0.0);
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final ThemeMode themeMode = ref.watch(themeModeProvider);
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color accentText = NeoColors.accentTextFor(context);

    final Animation<double> logoCurve = CurvedAnimation(
      parent: _logo3dController,
      curve: const Cubic(0.2, 0.0, 0.0, 1.0),
    );
    final Animation<double> enterCurve = CurvedAnimation(
      parent: _enterUpController,
      curve: const Cubic(0.2, 0.0, 0.0, 1.0),
    );

    return AnimatedOpacity(
      opacity: _enteringWorkspace ? 0.85 : 1.0,
      duration: const Duration(milliseconds: 300),
      child: NeoScaffoldFrame(
        useWarmLightGradient: true,
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final bool isLaptop = constraints.maxWidth >= 820;

            final Widget topBar = AnimatedBuilder(
              animation: enterCurve,
              builder: (BuildContext context, Widget? child) {
                return Opacity(
                  opacity: enterCurve.value,
                  child: Transform.translate(
                    offset: Offset(0, 10 * (1 - enterCurve.value)),
                    child: child,
                  ),
                );
              },
              child: Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    const SizedBox(width: 40),
                    const NeoBrandPill(),
                    _ThemeLightbulbButton(
                      isDark: themeMode == ThemeMode.dark,
                      onTap: () {
                        ref.read(themeModeProvider.notifier).toggle();
                        _scheduleAutoRouteTimer();
                      },
                    ),
                  ],
                ),
              ),
            );

            Widget buildHeadline({required bool alignLeft}) {
              return AnimatedBuilder(
                animation: enterCurve,
                builder: (BuildContext context, Widget? child) {
                  return Opacity(
                    opacity: enterCurve.value,
                    child: Transform.translate(
                      offset: Offset(0, 10 * (1 - enterCurve.value)),
                      child: child,
                    ),
                  );
                },
                child: Column(
                  crossAxisAlignment: alignLeft
                      ? CrossAxisAlignment.start
                      : CrossAxisAlignment.center,
                  children: <Widget>[
                    Text.rich(
                      TextSpan(
                        text: 'Your Personal\n',
                        style: isLaptop
                            ? textTheme.displaySmall?.copyWith(
                                fontSize: 40,
                                height: 1.15,
                              )
                            : textTheme.displaySmall,
                        children: <InlineSpan>[
                          TextSpan(
                            text: 'Intelligence\n',
                            style:
                                (isLaptop
                                        ? textTheme.displaySmall?.copyWith(
                                            fontSize: 40,
                                            height: 1.15,
                                          )
                                        : textTheme.displaySmall)
                                    ?.copyWith(
                                      fontStyle: FontStyle.italic,
                                      fontWeight: FontWeight.w500,
                                      color: accentText,
                                    ),
                          ),
                          const TextSpan(text: 'Built for Clarity'),
                        ],
                      ),
                      textAlign: alignLeft ? TextAlign.left : TextAlign.center,
                    ),
                    const SizedBox(height: NeoConstants.gutterSm),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: isLaptop ? 380 : 280,
                      ),
                      child: Text(
                        isDark
                            ? 'Voice, smart chat, and daily decisions in one calm obsidian workspace.'
                            : 'Voice, smart chat, and daily decisions in one calm workspace.',
                        textAlign: alignLeft
                            ? TextAlign.left
                            : TextAlign.center,
                        style: textTheme.bodyLarge?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }

            final double emblemDimension = isLaptop ? 264 : 224;
            final Color auraColor = isDark
                ? const Color(0xFFF59E0B)
                : const Color(0xFFD4AF37);
            final Color rimGlowColor = isDark
                ? const Color(0xFFFBBF24)
                : const Color(0xFFE6C280);
            final double dragProgress = _dragProgress;
            final double magneticProximity = dragProgress > 0.70
                ? ((dragProgress - 0.70) / 0.30).clamp(0.0, 1.0)
                : 0.0;

            final Widget animatedEmblem = AnimatedBuilder(
              animation: Listenable.merge(<Listenable>[
                logoCurve,
                _breatheController,
                _absorbController,
              ]),
              builder: (BuildContext context, Widget? child) {
                final double v = logoCurve.value;
                final double rotX = (12 * math.pi / 180) * (1 - v);
                final double rotY = (-8 * math.pi / 180) * (1 - v);
                final double breathe = _breatheController.value;

                // Anticipation scale (1.0 -> 1.06 above 70% drag) + edge-contact
                // back-out pulse (1.06 -> 1.16 -> 1.0).
                double pulseScale = 1.0 + (0.06 * magneticProximity);
                if (_hasTriggered) {
                  final double t = _absorbController.value.clamp(0.0, 1.0);
                  if (t < 0.45) {
                    final double up = Curves.easeOutBack.transform(t / 0.45);
                    pulseScale = 1.06 + (0.10 * up);
                  } else {
                    final double settle = Curves.easeOutCubic.transform(
                      (t - 0.45) / 0.55,
                    );
                    pulseScale = 1.16 - (0.16 * settle);
                  }
                }

                final double scale =
                    (0.88 + (0.12 * v)) * (1.0 + (0.02 * breathe)) * pulseScale;
                final double glowBoost =
                    (magneticProximity * 0.24) + (_hasTriggered ? 0.30 : 0.0);
                final double glowAlpha =
                    (isDark
                            ? (0.12 + (0.14 * breathe) + glowBoost)
                            : (0.06 + (0.08 * breathe) + glowBoost))
                        .clamp(0.0, 0.72);

                final Matrix4 transform = Matrix4.identity()
                  ..setEntry(3, 2, 0.0014)
                  ..rotateX(rotX)
                  ..rotateY(rotY)
                  ..scaleByDouble(scale, scale, 1.0, 1.0);

                return Opacity(
                  opacity: v,
                  child: Transform(
                    alignment: Alignment.center,
                    transform: transform,
                    child: SizedBox(
                      width: emblemDimension,
                      height: emblemDimension,
                      child: Stack(
                        alignment: Alignment.center,
                        children: <Widget>[
                          Container(
                            width: emblemDimension,
                            height: emblemDimension,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: RadialGradient(
                                colors: <Color>[
                                  auraColor.withValues(alpha: glowAlpha),
                                  Colors.transparent,
                                ],
                                stops: const <double>[0.0, 0.74],
                              ),
                            ),
                          ),
                          child!,
                        ],
                      ),
                    ),
                  ),
                );
              },
              child: NeoEmblemView(
                key: _emblemKey,
                size: emblemDimension - 6,
                glowIntensity: 0,
                imageScale: 1.0,
              ),
            );

            final Widget orbAction = AnimatedBuilder(
              animation: Listenable.merge(<Listenable>[
                enterCurve,
                _absorbController,
              ]),
              builder: (BuildContext context, Widget? child) {
                final double absorbT = Curves.easeInOutCubic.transform(
                  _absorbController.value,
                );
                final double absorbScale = _hasTriggered
                    ? (1.0 - absorbT).clamp(0.0, 1.0)
                    : 1.0;
                final double absorbOpacity = _hasTriggered
                    ? (1.0 - absorbT).clamp(0.0, 1.0)
                    : 1.0;
                final double rimIntensity = (_isDragging || _isAutoLaunching)
                    ? (0.45 + (0.55 * dragProgress)).clamp(0.0, 1.0)
                    : 0.0;

                return Opacity(
                  opacity: enterCurve.value,
                  child: Transform.translate(
                    offset: Offset(0, 10 * (1 - enterCurve.value)),
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Column(
                        children: <Widget>[
                          LiquidOrbCta(
                            key: _orbAnchorKey,
                            ballKey: _orbKey,
                            size: isLaptop ? 132 : 124,
                            dragOffsetY: _dragOffsetY,
                            ballScaleX:
                                _dragTouchScale * _stretchScaleX * absorbScale,
                            ballScaleY:
                                _dragTouchScale * _stretchScaleY * absorbScale,
                            ballOpacity: absorbOpacity,
                            rimHighlightColor: rimGlowColor,
                            rimHighlightIntensity: rimIntensity,
                            freezeIdleFloat:
                                _isDragging ||
                                _isAutoLaunching ||
                                _hasTriggered ||
                                _dragOffsetY != 0.0,
                            onTap: _handleOrbTap,
                            onVerticalDragStart: _handleDragStart,
                            onVerticalDragUpdate: _handleDragUpdate,
                            onVerticalDragEnd: _handleDragEnd,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _enteringWorkspace
                                ? 'Entering workspace...'
                                : 'Tap orb to morph',
                            style: textTheme.labelMedium,
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            );

            final double tetherOpacity = _hasTriggered
                ? (1.0 - _absorbController.value).clamp(0.0, 1.0)
                : (_isDragging || _isAutoLaunching)
                ? 1.0
                : (_dragOffsetY.abs() > 0.5 ? dragProgress : 0.0);

            return Stack(
              key: _stageStackKey,
              clipBehavior: Clip.none,
              children: <Widget>[
                SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight,
                    ),
                    child: isLaptop
                        ? Column(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: <Widget>[
                              topBar,
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 32,
                                  vertical: 24,
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: <Widget>[
                                    Expanded(
                                      flex: 6,
                                      child: buildHeadline(alignLeft: true),
                                    ),
                                    const SizedBox(width: 40),
                                    Expanded(
                                      flex: 5,
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: <Widget>[
                                          animatedEmblem,
                                          const SizedBox(height: 24),
                                          orbAction,
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 12),
                            ],
                          )
                        : Column(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: <Widget>[
                              Column(
                                children: <Widget>[
                                  topBar,
                                  const SizedBox(height: NeoConstants.gutterMd),
                                  buildHeadline(alignLeft: false),
                                ],
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: NeoConstants.gutterMd,
                                ),
                                child: animatedEmblem,
                              ),
                              orbAction,
                            ],
                          ),
                  ),
                ),
                Positioned.fill(
                  child: IgnorePointer(
                    child: AnimatedBuilder(
                      animation: Listenable.merge(<Listenable>[
                        _absorbController,
                        _rippleController,
                      ]),
                      builder: (BuildContext context, _) {
                        return CustomPaint(
                          painter: SplashTetherAndRipplePainter(
                            isDark: isDark,
                            tetherOpacity: tetherOpacity,
                            dragProgress: dragProgress,
                            orbCenter: _liveOrbCenter,
                            anchorCenter: _anchorCenter,
                            emblemCenter: _emblemCenter,
                            emblemBottomEdgeY: _emblemBottomEdgeY,
                            rippleProgress: _rippleController.value,
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ThemeLightbulbButton extends StatelessWidget {
  const _ThemeLightbulbButton({required this.isDark, required this.onTap});

  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: colorScheme.surface,
      shape: CircleBorder(
        side: BorderSide(
          color: isDark
              ? colorScheme.primary.withValues(alpha: 0.6)
              : colorScheme.outlineVariant,
        ),
      ),
      elevation: 0,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Tooltip(
          message: isDark ? 'Switch to Light Theme' : 'Switch to Dark Theme',
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: isDark
                  ? <BoxShadow>[
                      BoxShadow(
                        color: NeoColors.accentAmber.withValues(alpha: 0.38),
                        blurRadius: 18,
                      ),
                    ]
                  : null,
            ),
            child: Icon(
              isDark
                  ? Icons.lightbulb_rounded
                  : Icons.lightbulb_outline_rounded,
              size: 19,
              color: isDark ? colorScheme.primary : colorScheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}
