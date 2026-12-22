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
import '../../../services/authentication/secure_storage_service.dart';
import '../../../services/startup/startup_state_service.dart';
import '../../../shared/widgets/neo_brand_pill.dart';
import '../../../shared/widgets/neo_emblem_view.dart';
import '../../../shared/widgets/neo_motion.dart';
import '../../../shared/widgets/neo_scaffold_frame.dart';
import '../../authentication/presentation/login_screen.dart';
import '../../chat/presentation/chat_screen.dart';
import '../../voice_assistant/presentation/voice_orb_screen.dart';
import '../widgets/liquid_orb_cta.dart';
import '../widgets/splash_drag_effects.dart';
import 'morph_dark_screen.dart';
import 'welcome_dark_screen.dart';

/// Isolated 60/120fps physics & gesture notifier for the Splash orb so dragging
/// or tapping the orb animates ONLY the orb and tether/ripple overlay without
/// triggering full-screen `setState` rebuilds.
class _OrbMotionState extends ChangeNotifier {
  double dragOffsetY = 0.0;
  double touchScale = 1.0;
  double stretchX = 1.0;
  double stretchY = 1.0;
  Offset? liveOrbCenter;

  void update({
    double? dragOffsetY,
    double? touchScale,
    double? stretchX,
    double? stretchY,
    Offset? liveOrbCenter,
  }) {
    if (dragOffsetY != null) this.dragOffsetY = dragOffsetY;
    if (touchScale != null) this.touchScale = touchScale;
    if (stretchX != null) this.stretchX = stretchX;
    if (stretchY != null) this.stretchY = stretchY;
    if (liveOrbCenter != null) this.liveOrbCenter = liveOrbCenter;
    notifyListeners();
  }
}

/// Interactive Splash Screen (with sculpted 3D "N" emblem + bottom liquid morph ball):
/// Shown automatically after the 2-second [LaunchRevealScreen] on every launch,
/// and reachable directly by tapping the centered `NEO AI` brand pill.
/// - Tapping the orb launches a silky 520ms curved glide directly into the
///   emblem center, seamlessly dissolving into ChatScreen or WelcomeDarkScreen.
/// - Dragging upward lets the user pull the orb magnetically to the emblem,
///   snapping back gently via SpringSimulation if released early.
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
  final ScrollController _scrollController = ScrollController();
  late final _OrbMotionState _orbMotion;

  final ValueNotifier<bool> _enteringNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _triggeredNotifier = ValueNotifier<bool>(false);
  bool _isDragging = false;
  bool _isAutoLaunching = false;
  bool _hasTriggered = false;

  double _edgeTravelDistance = 180.0;
  double _centerTravelDistance = 260.0;

  Offset? _emblemCenter;
  double? _emblemBottomEdgeY;
  Offset? _anchorCenter;
  double? _restOrbTopY;

  Timer? _enterDelayTimer;
  Timer? _navTimer;
  Timer? _validationTimeoutTimer;

  Future<String>? _startupRouteFuture;
  String? _resolvedRoute;

  double get _dragProgress => _edgeTravelDistance > 0
      ? (-_orbMotion.dragOffsetY / _edgeTravelDistance).clamp(0.0, 1.0)
      : 0.0;

  @override
  void initState() {
    super.initState();
    _orbMotion = _OrbMotionState();
    _logo3dController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 560),
    );
    _enterUpController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 360),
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
            duration: const Duration(milliseconds: 520),
          )
          ..addListener(_onTapLaunchTick)
          ..addStatusListener(_onTapLaunchStatus);
    _absorbController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 460),
    );
    _rippleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 620),
    );

    _logo3dController.forward();
    _enterDelayTimer = Timer(const Duration(milliseconds: 80), () {
      if (mounted) {
        _enterUpController.forward();
      }
    });

    _startupRouteFuture = _resolveStartupDestination();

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
      final AuthSession currentAuth = ref.read(authSessionProvider);

      if (currentAuth.isAuthenticated) {
        await startup.ensureLoaded();
        final String route = await startup.resolvePostSplashRoute(
          AuthSessionValidationResult(
            status: SessionValidationStatus.authenticated,
            user: currentAuth.user,
            token: currentAuth.token,
            hasSavedSession: true,
          ),
          firstLaunchIncludesMorph: false,
        );
        _resolvedRoute = route;
        return route;
      }

      final Future<StartupSessionState> loadPrefsFuture = startup.ensureLoaded();
      if (!authNotifier.hasValidationInFlightOrDone) {
        final PersistedAuthSession? saved = await ref
            .read(secureStorageProvider)
            .readFullSession();
        if (saved == null ||
            (saved.token.isEmpty && saved.refreshToken.isEmpty)) {
          await loadPrefsFuture;
          if (!mounted) {
            return AppRoutes.welcome;
          }
          final String route = await startup.resolvePostSplashRoute(
            const AuthSessionValidationResult(
              status: SessionValidationStatus.unauthenticated,
            ),
            firstLaunchIncludesMorph: false,
          );
          _resolvedRoute = route;
          return route;
        }
      }

      final Completer<AuthSessionValidationResult> completer =
          Completer<AuthSessionValidationResult>();
      _validationTimeoutTimer?.cancel();
      // Allow up to 10s for cold LAN / Wi-Fi DB connection & multi-day refresh
      // token rotation so signed-in users never falsely drop to Welcome.
      _validationTimeoutTimer = Timer(const Duration(milliseconds: 10000), () {
        if (!completer.isCompleted) {
          completer.complete(
            const AuthSessionValidationResult(
              status: SessionValidationStatus.networkUnavailable,
              message:
                  'Could not reach server to restore your session. Check your connection and retry.',
              hasSavedSession: true,
            ),
          );
        }
      });

      unawaited(
        authNotifier
            .restoreAndValidateSession()
            .then((res) {
              if (!completer.isCompleted) {
                completer.complete(res);
              }
            })
            .catchError((_) {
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

      final List<dynamic> startupResults = await Future.wait<dynamic>(
        <Future<dynamic>>[loadPrefsFuture, completer.future],
      );
      final AuthSessionValidationResult validation =
          startupResults[1] as AuthSessionValidationResult;
      _validationTimeoutTimer?.cancel();
      if (!mounted) {
        return AppRoutes.welcome;
      }

      final String route = await startup.resolvePostSplashRoute(
        validation,
        firstLaunchIncludesMorph: false,
      );
      _resolvedRoute = route;
      return route;
    } catch (_) {
      _resolvedRoute = AppRoutes.welcome;
      return AppRoutes.welcome;
    }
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
    _scrollController.dispose();
    _orbMotion.dispose();
    _enteringNotifier.dispose();
    _triggeredNotifier.dispose();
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
        : Offset(orbCenter.dx, orbCenter.dy - _orbMotion.dragOffsetY);

    final double emblemBottomY = emblemBottomLeft.dy;
    final double restOrbTopY = anchorBox != null
        ? anchorCenter.dy - (orbBox.size.height / 2)
        : (orbTopLeft.dy - _orbMotion.dragOffsetY);
    final double edgeTravel = (restOrbTopY - emblemBottomY).clamp(32.0, 1200.0);
    final double centerTravel =
        (anchorCenter.dy - emblemCenter.dy).clamp(edgeTravel, 1200.0);

    _emblemCenter = emblemCenter;
    _emblemBottomEdgeY = emblemBottomY;
    _anchorCenter = anchorCenter;
    _restOrbTopY = restOrbTopY;
    _edgeTravelDistance = edgeTravel;
    _centerTravelDistance = centerTravel;
    _orbMotion.liveOrbCenter ??= orbCenter;
  }

  void _onSpringTick() {
    if (!mounted || _hasTriggered) {
      return;
    }
    final double nextOffset =
        _springController.value.clamp(-_edgeTravelDistance, 0.0);
    final double norm =
        _edgeTravelDistance > 0 ? (-nextOffset / _edgeTravelDistance).clamp(0.0, 1.0) : 0.0;
    _orbMotion.update(
      dragOffsetY: nextOffset,
      touchScale: 1.0 + (0.06 * norm),
      stretchX: 1.0,
      stretchY: 1.0,
      liveOrbCenter: _anchorCenter != null
          ? Offset(_anchorCenter!.dx, _anchorCenter!.dy + nextOffset)
          : null,
    );
  }

  void _onTapLaunchTick() {
    if (!mounted || _hasTriggered) {
      return;
    }
    final double t = const Cubic(0.22, 1.0, 0.36, 1.0).transform(
      _tapLaunchController.value.clamp(0.0, 1.0),
    );
    final double bell = math.sin(t * math.pi);
    final double nextOffset = -_centerTravelDistance * t;
    // Gently tighten orb scale as it approaches and merges into the N center.
    final double arrivalShrink =
        t > 0.65 ? 1.0 - (((t - 0.65) / 0.35) * 0.42) : 1.0;

    _orbMotion.update(
      dragOffsetY: nextOffset,
      touchScale: (1.06 * arrivalShrink),
      stretchY: 1.0 + (0.10 * bell),
      stretchX: 1.0 - (0.05 * bell),
      liveOrbCenter: _anchorCenter != null
          ? Offset(_anchorCenter!.dx, _anchorCenter!.dy + nextOffset)
          : null,
    );

    // Begin emblem resonance seamlessly right as orb meets the emblem heart.
    if (t >= 0.88 && !_hasTriggered) {
      _triggerEdgeContact();
    }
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
    _springController.stop();
    _measureBoundingBoxes();
    HapticFeedback.selectionClick();
    _isDragging = true;
    _orbMotion.update(touchScale: 1.06);
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    if (_hasTriggered || _isAutoLaunching) {
      return;
    }
    if (_emblemBottomEdgeY == null || _restOrbTopY == null) {
      _measureBoundingBoxes();
    }

    final double nextOffset = (_orbMotion.dragOffsetY + details.delta.dy).clamp(
      -_edgeTravelDistance,
      0.0,
    );
    final double upwardSpeed = (-details.delta.dy).clamp(0.0, 28.0) / 28.0;

    _isDragging = true;
    _orbMotion.update(
      dragOffsetY: nextOffset,
      touchScale: 1.06,
      stretchY: 1.0 + (0.12 * upwardSpeed),
      stretchX: 1.0 - (0.06 * upwardSpeed),
      liveOrbCenter: _anchorCenter != null
          ? Offset(_anchorCenter!.dx, _anchorCenter!.dy + nextOffset)
          : null,
    );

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

    _isDragging = false;
    _orbMotion.update(touchScale: 1.0, stretchX: 1.0, stretchY: 1.0);

    final SpringSimulation spring = SpringSimulation(
      const SpringDescription(mass: 1.0, stiffness: 280.0, damping: 22.0),
      _orbMotion.dragOffsetY,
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

    if (_orbMotion.dragOffsetY <= -_edgeTravelDistance + 0.5 &&
        _edgeTravelDistance > 0) {
      _triggerEdgeContact();
    }
  }

  void _triggerEdgeContact() {
    if (_hasTriggered) {
      return;
    }
    _measureBoundingBoxes();
    _springController.stop();
    _tapLaunchController.stop();

    _hasTriggered = true;
    _isDragging = false;
    _isAutoLaunching = false;
    _triggeredNotifier.value = true;
    _enteringNotifier.value = true;
    _orbMotion.update(stretchX: 1.0, stretchY: 1.0);

    HapticFeedback.mediumImpact();
    _absorbController.forward(from: 0.0);
    _rippleController.forward(from: 0.0);

    // Hand off seamlessly once the radial wash peaks (~460ms) so Splash
    // dissolves invisibly into Welcome or Chat without an abrupt cut.
    _navTimer?.cancel();
    _navTimer = Timer(const Duration(milliseconds: 460), () {
      if (!mounted) {
        return;
      }
      final String? resolved = _resolvedRoute;
      if (resolved != null) {
        _navigateToRoute(resolved);
        return;
      }
      unawaited(
        (_startupRouteFuture ?? Future<String>.value(AppRoutes.welcome)).then((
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
    _springController.stop();
    _measureBoundingBoxes();
    HapticFeedback.selectionClick();
    if (MediaQuery.disableAnimationsOf(context)) {
      _triggerEdgeContact();
      return;
    }
    _isAutoLaunching = true;
    _enteringNotifier.value = true;
    _orbMotion.update(touchScale: 1.06);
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
      curve: NeoMotion.entranceCurve,
    );
    final Animation<double> enterCurve = CurvedAnimation(
      parent: _enterUpController,
      curve: NeoMotion.entranceCurve,
    );

    return NeoScaffoldFrame(
      useWarmLightGradient: true,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final bool isLaptop = constraints.maxWidth >= 820;

          final Widget topBar = AnimatedBuilder(
            animation: Listenable.merge(<Listenable>[
              enterCurve,
              _absorbController,
            ]),
            builder: (BuildContext context, Widget? child) {
              final double fadeOut = _hasTriggered
                  ? (1.0 - (_absorbController.value * 1.4)).clamp(0.0, 1.0)
                  : 1.0;
              return Opacity(
                opacity: enterCurve.value * fadeOut,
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
                  const NeoBrandPill(navigateToSplashOnTap: false),
                  _ThemeLightbulbButton(
                    isDark: themeMode == ThemeMode.dark,
                    onTap: () {
                      ref.read(themeModeProvider.notifier).toggle();
                    },
                  ),
                ],
              ),
            ),
          );

          Widget buildHeadline({required bool alignLeft}) {
            return AnimatedBuilder(
              animation: Listenable.merge(<Listenable>[
                enterCurve,
                _absorbController,
              ]),
              builder: (BuildContext context, Widget? child) {
                final double fadeOut = _hasTriggered
                    ? (1.0 - (_absorbController.value * 1.5)).clamp(0.0, 1.0)
                    : 1.0;
                return Opacity(
                  opacity: enterCurve.value * fadeOut,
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

          final Widget animatedEmblem = RepaintBoundary(
            child: AnimatedBuilder(
              animation: Listenable.merge(<Listenable>[
                logoCurve,
                _breatheController,
                _orbMotion,
                _absorbController,
              ]),
              builder: (BuildContext context, Widget? child) {
                final double v = logoCurve.value;
                final double rotX = (10 * math.pi / 180) * (1 - v);
                final double rotY = (-6 * math.pi / 180) * (1 - v);
                final double breathe = _breatheController.value;
                final double dp = _dragProgress;
                final double magneticProximity = dp > 0.65
                    ? ((dp - 0.65) / 0.35).clamp(0.0, 1.0)
                    : 0.0;

                double pulseScale = 1.0 + (0.05 * magneticProximity);
                double dissolveOpacity = v;
                if (_hasTriggered) {
                  final double t = _absorbController.value.clamp(0.0, 1.0);
                  if (t < 0.42) {
                    final double up = Curves.easeOutCubic.transform(
                      (t / 0.42).clamp(0.0, 1.0),
                    );
                    pulseScale = 1.05 + (0.06 * up);
                  } else {
                    final double settle = Curves.easeInOutCubic.transform(
                      ((t - 0.42) / 0.58).clamp(0.0, 1.0),
                    );
                    pulseScale = 1.11 - (0.08 * settle);
                    dissolveOpacity = (1.0 - settle * 0.92).clamp(0.0, 1.0);
                  }
                }

                final double scale =
                    (0.90 + (0.10 * v)) * (1.0 + (0.018 * breathe)) * pulseScale;
                final double glowBoost =
                    (magneticProximity * 0.24) + (_hasTriggered ? 0.32 : 0.0);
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
                  opacity: dissolveOpacity,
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
            ),
          );

          final Widget orbAction = RepaintBoundary(
            child: AnimatedBuilder(
              animation: Listenable.merge(<Listenable>[
                enterCurve,
                _orbMotion,
                _absorbController,
                _enteringNotifier,
              ]),
              builder: (BuildContext context, Widget? child) {
                final double absorbT = Curves.easeOutCubic.transform(
                  _absorbController.value.clamp(0.0, 1.0),
                );
                final double absorbScale = _hasTriggered
                    ? (1.0 - absorbT).clamp(0.0, 1.0)
                    : 1.0;
                final double absorbOpacity = _hasTriggered
                    ? (1.0 - absorbT * 1.25).clamp(0.0, 1.0)
                    : 1.0;
                final double dp = _dragProgress;
                final double rimIntensity = (_isDragging || _isAutoLaunching)
                    ? (0.45 + (0.55 * dp)).clamp(0.0, 1.0)
                    : 0.0;
                final double captionFade = _hasTriggered
                    ? (1.0 - absorbT * 2.2).clamp(0.0, 1.0)
                    : 1.0;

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
                            dragOffsetY: _orbMotion.dragOffsetY,
                            ballScaleX:
                                _orbMotion.touchScale *
                                _orbMotion.stretchX *
                                absorbScale,
                            ballScaleY:
                                _orbMotion.touchScale *
                                _orbMotion.stretchY *
                                absorbScale,
                            ballOpacity: absorbOpacity,
                            rimHighlightColor: rimGlowColor,
                            rimHighlightIntensity: rimIntensity,
                            freezeIdleFloat:
                                _isDragging ||
                                _isAutoLaunching ||
                                _hasTriggered ||
                                _orbMotion.dragOffsetY != 0.0,
                            onTap: _handleOrbTap,
                            onVerticalDragStart: _handleDragStart,
                            onVerticalDragUpdate: _handleDragUpdate,
                            onVerticalDragEnd: _handleDragEnd,
                          ),
                          const SizedBox(height: 8),
                          Opacity(
                            opacity: captionFade,
                            child: AnimatedSwitcher(
                              duration: NeoMotion.stateChange,
                              switchInCurve: NeoMotion.entranceCurve,
                              switchOutCurve: NeoMotion.exitCurve,
                              child: Text(
                                _enteringNotifier.value
                                    ? 'Entering workspace...'
                                    : 'Tap orb to morph',
                                key: ValueKey<bool>(_enteringNotifier.value),
                                style: textTheme.labelMedium,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          );

          return Stack(
            key: _stageStackKey,
            clipBehavior: Clip.none,
            children: <Widget>[
              SingleChildScrollView(
                controller: _scrollController,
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
                  child: RepaintBoundary(
                    child: AnimatedBuilder(
                      animation: Listenable.merge(<Listenable>[
                        _orbMotion,
                        _absorbController,
                        _rippleController,
                      ]),
                      builder: (BuildContext context, _) {
                        final double dp = _dragProgress;
                        final double tetherOpacity = _hasTriggered
                            ? (1.0 - (_absorbController.value * 1.4))
                                .clamp(0.0, 1.0)
                            : (_isDragging || _isAutoLaunching)
                            ? (1.0 - (dp * 0.25))
                            : (_orbMotion.dragOffsetY.abs() > 0.5 ? dp : 0.0);
                        return CustomPaint(
                          painter: SplashTetherAndRipplePainter(
                            isDark: isDark,
                            tetherOpacity: tetherOpacity,
                            dragProgress: dp,
                            orbCenter: _orbMotion.liveOrbCenter,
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
              ),
            ],
          );
        },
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
