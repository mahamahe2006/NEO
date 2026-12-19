import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/neo_constants.dart';
import '../../../core/routes/app_routes.dart';
import '../../../core/theme/neo_colors.dart';
import '../../../services/authentication/auth_service.dart';
import '../../../services/startup/startup_state_service.dart';
import '../../../shared/widgets/neo_motion.dart';
import '../../authentication/presentation/login_screen.dart';
import '../../chat/presentation/chat_screen.dart';
import 'welcome_dark_screen.dart';

/// NEO AI Single-Logo Animated App Launch (2 Seconds):
/// - Matches Android native `#FAF4EC` cream background seamlessly (zero flash).
/// - Renders ONLY the preserved circular golden NEO logo (`neo_launch_logo.png`).
/// - Choreography (2000ms total):
///   - 0.0–0.3s: Immediate cream canvas + subtle ambient golden glow.
///   - 0.3–1.2s: Smooth centered fade-in + ease-out scale (0.92 -> 1.0).
///   - 1.2–1.7s: Subtle diagonal golden light sweep clipped cleanly to emblem.
///   - 1.7–2.0s: Smooth dissolve directly into the resolved startup route.
/// - Automatically navigates strictly once via `StartupStateNotifier` rules.
class SplashAmberScreen extends ConsumerStatefulWidget {
  const SplashAmberScreen({super.key});

  @override
  ConsumerState<SplashAmberScreen> createState() => _SplashAmberScreenState();
}

class _SplashAmberScreenState extends ConsumerState<SplashAmberScreen>
    with SingleTickerProviderStateMixin {
  static const Duration _totalLaunchDuration = NeoMotion.logoReveal;
  static const Color _ambientGold = Color(0xFFD8A13B);

  late final AnimationController _launchController;
  late final Animation<double> _ambientOpacity;
  late final Animation<double> _logoRevealOpacity;
  late final Animation<double> _logoRevealScale;
  late final Animation<double> _lightSweepProgress;
  late final Animation<double> _exitOpacity;

  Timer? _validationTimeoutTimer;
  Timer? _reducedMotionTimer;
  Future<String>? _startupRouteFuture;
  String? _resolvedRoute;

  bool _precacheStarted = false;
  bool _sequenceStarted = false;
  bool _hasNavigated = false;
  bool _isWaitingForSession = false;

  @override
  void initState() {
    super.initState();
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        systemNavigationBarColor: NeoColors.lightBackground,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
    );

    _launchController = AnimationController(
      vsync: this,
      duration: _totalLaunchDuration,
    )..addStatusListener(_onLaunchAnimationStatus);

    // 0.0–0.3s (0.00–0.15): Immediate cream canvas + warm ambient golden glow
    _ambientOpacity = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _launchController,
        curve: const Interval(0.00, 0.25, curve: Curves.easeOut),
      ),
    );

    // 0.0–1.05s (0.00–0.52): Seamless handoff from native pre-splash symbol -> crisp 1.0
    final CurvedAnimation revealCurve = CurvedAnimation(
      parent: _launchController,
      curve: const Interval(0.00, 0.52, curve: NeoMotion.entranceCurve),
    );
    _logoRevealOpacity = Tween<double>(
      begin: 0.94,
      end: 1.0,
    ).animate(revealCurve);
    _logoRevealScale = Tween<double>(
      begin: 0.955,
      end: 1.0,
    ).animate(revealCurve);

    // 1.05–1.65s (0.52–0.82): Subtle golden light sweep across circular logo
    _lightSweepProgress = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _launchController,
        curve: const Interval(0.52, 0.82, curve: Curves.easeInOutSine),
      ),
    );

    // 1.65–2.0s (0.82–1.00): Gentle dissolve into destination screen
    _exitOpacity = Tween<double>(begin: 1.0, end: 0.0).animate(
      CurvedAnimation(
        parent: _launchController,
        curve: const Interval(0.82, 1.00, curve: NeoMotion.exitCurve),
      ),
    );

    _startupRouteFuture = _resolveStartupDestination();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_precacheStarted) {
      _precacheStarted = true;
      unawaited(
        precacheImage(
          const AssetImage(NeoConstants.launchLogoAssetPath),
          context,
        ),
      );
    }

    if (!_sequenceStarted) {
      _sequenceStarted = true;
      if (MediaQuery.disableAnimationsOf(context)) {
        _launchController.value = 0.65;
        _reducedMotionTimer = Timer(
          const Duration(milliseconds: 900),
          () => unawaited(_completeLaunchNavigation()),
        );
      } else {
        _launchController.forward();
      }
    }
  }

  @override
  void dispose() {
    _validationTimeoutTimer?.cancel();
    _reducedMotionTimer?.cancel();
    _launchController.removeStatusListener(_onLaunchAnimationStatus);
    _launchController.dispose();
    super.dispose();
  }

  void _onLaunchAnimationStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      unawaited(_completeLaunchNavigation());
    }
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
      _validationTimeoutTimer = Timer(const Duration(milliseconds: 4500), () {
        if (!completer.isCompleted) {
          completer.complete(
            const AuthSessionValidationResult(
              status: SessionValidationStatus.networkUnavailable,
              message: 'Could not reach server to restore your session. Check your connection and retry.',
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

      final AuthSessionValidationResult validation = await completer.future;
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

  Future<void> _completeLaunchNavigation() async {
    if (!mounted || _hasNavigated) {
      return;
    }
    String? target = _resolvedRoute;
    if (target == null) {
      if (mounted && !_isWaitingForSession) {
        setState(() => _isWaitingForSession = true);
      }
      target =
          await (_startupRouteFuture ??
              Future<String>.value(AppRoutes.welcome));
    }
    if (!mounted || _hasNavigated) {
      return;
    }
    _hasNavigated = true;

    final GoRouter? router = GoRouter.maybeOf(context);
    if (router != null) {
      router.go(target);
      return;
    }

    final Widget fallbackScreen = switch (target) {
      AppRoutes.chat => const ChatScreen(),
      AppRoutes.login => const LoginScreen(),
      _ => const WelcomeDarkScreen(),
    };
    Navigator.of(context).pushReplacement<void, void>(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 280),
        pageBuilder: (_, _, _) => fallbackScreen,
        transitionsBuilder: (_, Animation<double> anim, _, Widget child) =>
            FadeTransition(opacity: anim, child: child),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final Size screenSize = MediaQuery.sizeOf(context);
    final double logoSize = screenSize.shortestSide >= 600 ? 164.0 : 136.0;

    return Scaffold(
      backgroundColor: NeoColors.lightBackground,
      body: ColoredBox(
        color: NeoColors.lightBackground,
        child: SafeArea(
          child: Center(
            child: AnimatedBuilder(
              animation: _launchController,
              builder: (BuildContext context, Widget? logoChild) {
                final double exitFade = _isWaitingForSession
                    ? 0.96
                    : _exitOpacity.value;
                final double glowAlpha =
                    0.16 * _ambientOpacity.value * exitFade;
                final double sweepT = _lightSweepProgress.value;
                final bool sweepActive = sweepT > 0.01 && sweepT < 0.99;

                return Opacity(
                  opacity: exitFade,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Stack(
                        alignment: Alignment.center,
                        children: <Widget>[
                          // Subtle ambient golden radial warmth (zero particles/spinners)
                          Container(
                            width: logoSize * 2.15,
                            height: logoSize * 2.15,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: RadialGradient(
                                colors: <Color>[
                                  _ambientGold.withValues(alpha: glowAlpha),
                                  _ambientGold.withValues(
                                    alpha: glowAlpha * 0.35,
                                  ),
                                  Colors.transparent,
                                ],
                                stops: const <double>[0.0, 0.48, 1.0],
                              ),
                            ),
                          ),
                          FadeTransition(
                            opacity: _logoRevealOpacity,
                            child: ScaleTransition(
                              scale: _logoRevealScale,
                              child: ClipOval(
                                child: sweepActive
                                    ? ShaderMask(
                                        blendMode: BlendMode.srcATop,
                                        shaderCallback: (Rect bounds) {
                                          final double slide =
                                              -1.2 + (2.4 * sweepT);
                                          return LinearGradient(
                                            begin: Alignment(
                                              slide - 0.42,
                                              -1.0,
                                            ),
                                            end: Alignment(slide + 0.42, 1.0),
                                            colors: <Color>[
                                              Colors.transparent,
                                              const Color(0xFFFFF4D2)
                                                  .withValues(alpha: 0.36),
                                              Colors.transparent,
                                            ],
                                            stops: const <double>[
                                              0.0,
                                              0.5,
                                              1.0,
                                            ],
                                          ).createShader(bounds);
                                        },
                                        child: logoChild,
                                      )
                                    : logoChild,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (_isWaitingForSession) ...<Widget>[
                        const SizedBox(height: 16),
                        Text(
                          'Restoring your session...',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: const Color(0xFF7B664B),
                                letterSpacing: 0.2,
                              ),
                        ),
                      ],
                    ],
                  ),
                );
              },
              child: Image.asset(
                NeoConstants.launchLogoAssetPath,
                width: logoSize,
                height: logoSize,
                fit: BoxFit.contain,
                filterQuality: FilterQuality.high,
                semanticLabel: 'NEO AI logo',
              ),
            ),
          ),
        ),
      ),
    );
  }
}
