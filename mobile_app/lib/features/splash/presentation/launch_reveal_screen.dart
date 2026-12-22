import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/neo_constants.dart';
import '../../../core/routes/app_routes.dart';
import '../../../core/theme/neo_colors.dart';
import '../../../services/authentication/auth_service.dart';
import '../../../services/authentication/secure_storage_service.dart';
import '../../../services/startup/startup_state_service.dart';
import '../../../shared/widgets/neo_motion.dart';
import 'splash_amber_screen.dart';

/// Stage 1 Startup Experience (0.0 – 2.0 Seconds, Every App Launch):
/// - Matches the Android native `#FAF4EC` cream pre-splash + circular golden
///   NEO symbol (`neo_launch_logo.png`) seamlessly with zero flash.
/// - Warms startup preferences and device session restoration in parallel while
///   displaying the 2s reveal, then always opens [SplashAmberScreen] (`/splash`)
///   so tapping or dragging the orb routes straight to `/chat` when signed in
///   (even days later via silent refresh) or `/welcome` when signed out.
class LaunchRevealScreen extends ConsumerStatefulWidget {
  const LaunchRevealScreen({super.key});

  @override
  ConsumerState<LaunchRevealScreen> createState() => _LaunchRevealScreenState();
}

class _LaunchRevealScreenState extends ConsumerState<LaunchRevealScreen>
    with SingleTickerProviderStateMixin {
  static const Duration _totalLaunchDuration = NeoMotion.logoReveal;
  static const Color _ambientGold = Color(0xFFD8A13B);

  late final AnimationController _launchController;
  late final Animation<double> _ambientOpacity;
  late final Animation<double> _logoRevealOpacity;
  late final Animation<double> _logoRevealScale;
  late final Animation<double> _lightSweepProgress;
  late final Animation<double> _exitOpacity;

  Timer? _reducedMotionTimer;

  bool _precacheStarted = false;
  bool _sequenceStarted = false;
  bool _hasNavigated = false;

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

    _ambientOpacity = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _launchController,
        curve: const Interval(0.00, 0.25, curve: Curves.easeOut),
      ),
    );

    final CurvedAnimation revealCurve = CurvedAnimation(
      parent: _launchController,
      curve: const Interval(0.00, 0.52, curve: NeoMotion.entranceCurve),
    );
    _logoRevealOpacity = Tween<double>(begin: 0.94, end: 1.0).animate(
      revealCurve,
    );
    _logoRevealScale = Tween<double>(begin: 0.955, end: 1.0).animate(
      revealCurve,
    );

    _lightSweepProgress = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _launchController,
        curve: const Interval(0.52, 0.82, curve: Curves.easeInOutSine),
      ),
    );

    _exitOpacity = Tween<double>(begin: 1.0, end: 0.0).animate(
      CurvedAnimation(
        parent: _launchController,
        curve: const Interval(0.82, 1.00, curve: NeoMotion.exitCurve),
      ),
    );

    _warmupStartupState();
  }

  void _warmupStartupState() {
    unawaited(() async {
      try {
        final StartupStateNotifier startup = ref.read(
          startupStateProvider.notifier,
        );
        final AuthSessionNotifier authNotifier = ref.read(
          authSessionProvider.notifier,
        );
        final SecureStorageService storage = ref.read(secureStorageProvider);

        final Future<StartupSessionState> prefsFuture = startup.ensureLoaded();
        final PersistedAuthSession? saved = await storage.readFullSession();
        await prefsFuture;

        if (!ref.read(authSessionProvider).isAuthenticated &&
            saved != null &&
            (saved.token.isNotEmpty || saved.refreshToken.isNotEmpty)) {
          await authNotifier.restoreAndValidateSession().catchError(
            (_) => const AuthSessionValidationResult(
              status: SessionValidationStatus.networkUnavailable,
              message: 'Unable to verify your session. Please sign in.',
              hasSavedSession: true,
            ),
          );
        }
      } catch (_) {
        // SplashAmberScreen completes session resolution if warmup errors.
      }
    }());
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
          _completeLaunchNavigation,
        );
      } else {
        _launchController.forward();
      }
    }
  }

  @override
  void dispose() {
    _reducedMotionTimer?.cancel();
    _launchController.removeStatusListener(_onLaunchAnimationStatus);
    _launchController.dispose();
    super.dispose();
  }

  void _onLaunchAnimationStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      _completeLaunchNavigation();
    }
  }

  void _completeLaunchNavigation() {
    if (!mounted || _hasNavigated) {
      return;
    }
    _hasNavigated = true;

    final GoRouter? router = GoRouter.maybeOf(context);
    if (router != null) {
      router.go(AppRoutes.splashAmber);
      return;
    }

    Navigator.of(context).pushReplacement<void, void>(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 280),
        pageBuilder: (_, _, _) => const SplashAmberScreen(),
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
                final double exitFade = _exitOpacity.value;
                final double glowAlpha =
                    0.16 * _ambientOpacity.value * exitFade;
                final double sweepT = _lightSweepProgress.value;
                final bool showSweep = sweepT > 0.001 && sweepT < 0.999;

                return Opacity(
                  opacity: (_logoRevealOpacity.value * exitFade).clamp(
                    0.0,
                    1.0,
                  ),
                  child: Transform.scale(
                    scale: _logoRevealScale.value,
                    child: Semantics(
                      label: 'NEO AI logo',
                      image: true,
                      child: SizedBox(
                        width: logoSize * 1.48,
                        height: logoSize * 1.48,
                        child: Stack(
                          alignment: Alignment.center,
                          children: <Widget>[
                            DecoratedBox(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: RadialGradient(
                                  colors: <Color>[
                                    _ambientGold.withValues(alpha: glowAlpha),
                                    _ambientGold.withValues(
                                      alpha: glowAlpha * 0.28,
                                    ),
                                    Colors.transparent,
                                  ],
                                  stops: const <double>[0.0, 0.56, 0.95],
                                ),
                              ),
                              child: SizedBox.square(dimension: logoSize * 1.48),
                            ),
                            SizedBox(
                              width: logoSize,
                              height: logoSize,
                              child: Stack(
                                alignment: Alignment.center,
                                children: <Widget>[
                                  logoChild!,
                                  if (showSweep)
                                    ClipOval(
                                      child: IgnorePointer(
                                        child: Transform.translate(
                                          offset: Offset(
                                            (sweepT * 2.4 - 1.2) * logoSize,
                                            0,
                                          ),
                                          child: Transform.rotate(
                                            angle: 0.35,
                                            child: Container(
                                              width: logoSize * 0.38,
                                              height: logoSize * 1.4,
                                              decoration: BoxDecoration(
                                                gradient: LinearGradient(
                                                  colors: <Color>[
                                                    Colors.transparent,
                                                    Colors.white.withValues(
                                                      alpha: 0.24 * exitFade,
                                                    ),
                                                    _ambientGold.withValues(
                                                      alpha: 0.16 * exitFade,
                                                    ),
                                                    Colors.transparent,
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
              child: Image.asset(
                NeoConstants.launchLogoAssetPath,
                width: logoSize,
                height: logoSize,
                fit: BoxFit.contain,
                filterQuality: FilterQuality.high,
                errorBuilder: (_, _, _) => Icon(
                  Icons.auto_awesome_rounded,
                  size: logoSize * 0.52,
                  color: _ambientGold,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
