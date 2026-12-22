import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/neo_constants.dart';
import '../../../core/routes/app_routes.dart';
import '../../../core/theme/neo_colors.dart';
import '../../../core/theme/neo_typography.dart';
import '../../../services/authentication/auth_service.dart';
import '../../../services/authentication/secure_storage_service.dart';
import '../../../services/startup/startup_state_service.dart';
import '../../../shared/widgets/neo_motion.dart';
import 'splash_amber_screen.dart';

/// 2.0-second NEOERA Launch Screen (Every App Launch):
/// - Continues seamlessly from the Android native `#FAF4EC` cream canvas with
///   zero white flash or duplicate pre-logo.
/// - Phase 1 (0.00–0.25s): Warm cream + subtle champagne-gold ambient aura.
/// - Phase 2 (0.25–1.35s): Directional draw-on silhouette + 3D metallic facet
///   reveal of the exact sculpted 3D golden N emblem (`neo_emblem_light.png`),
///   finished with a subtle champagne-gold specular sheen across opaque pixels.
/// - Phase 3 (1.35–1.75s): `NEOERA` wordmark fades & glides gently beneath N.
/// - Phase 4 (1.75–2.00s): Holds briefly, then cross-fades cleanly into
///   [SplashAmberScreen] (`/splash`) while auth warmup completes in parallel.
class LaunchRevealScreen extends ConsumerStatefulWidget {
  const LaunchRevealScreen({super.key});

  @override
  ConsumerState<LaunchRevealScreen> createState() => _LaunchRevealScreenState();
}

class _LaunchRevealScreenState extends ConsumerState<LaunchRevealScreen>
    with SingleTickerProviderStateMixin {
  static const Duration _totalLaunchDuration = NeoMotion.logoReveal;
  static const Color _champagneGold = Color(0xFFD8A852);
  static const Color _warmBronze = Color(0xFF995408);

  late final AnimationController _launchController;
  late final Animation<double> _ambientOpacity;
  late final Animation<double> _silhouetteDrawProgress;
  late final Animation<double> _silhouetteFadeOut;
  late final Animation<double> _emblemDrawProgress;
  late final Animation<double> _emblemBodyOpacity;
  late final Animation<double> _emblemSettleScale;
  late final Animation<double> _lightSweepProgress;
  late final Animation<double> _wordmarkOpacity;
  late final Animation<double> _wordmarkRise;
  late final Animation<double> _exitOpacity;

  Timer? _reducedMotionTimer;
  bool _precacheStarted = false;
  bool _sequenceStarted = false;
  bool _hasNavigated = false;
  bool _reducedMotionStatic = false;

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

    // Phase 1: 0.00s – 0.25s (0.000 – 0.125)
    _ambientOpacity = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _launchController,
        curve: const Interval(0.000, 0.125, curve: Curves.easeOut),
      ),
    );

    // Phase 2A: Delicate silhouette trace lead-in (0.20s – 0.72s -> 0.100 – 0.360)
    _silhouetteDrawProgress = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _launchController,
        curve: const Interval(0.100, 0.360, curve: Curves.easeOutCubic),
      ),
    );
    _silhouetteFadeOut = Tween<double>(begin: 1.0, end: 0.0).animate(
      CurvedAnimation(
        parent: _launchController,
        curve: const Interval(0.320, 0.520, curve: Curves.easeOut),
      ),
    );

    // Phase 2B: Full 3D N metallic body reveal (0.25s – 1.05s -> 0.125 – 0.525)
    _emblemDrawProgress = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _launchController,
        curve: const Interval(0.125, 0.525, curve: Curves.easeInOutCubic),
      ),
    );
    _emblemBodyOpacity = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _launchController,
        curve: const Interval(0.125, 0.420, curve: Curves.easeOut),
      ),
    );
    _emblemSettleScale = Tween<double>(begin: 0.962, end: 1.0).animate(
      CurvedAnimation(
        parent: _launchController,
        curve: const Interval(0.125, 0.620, curve: NeoMotion.entranceCurve),
      ),
    );

    // Phase 2C: Subtle specular metallic light sweep (1.05s – 1.35s -> 0.525 – 0.675)
    _lightSweepProgress = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _launchController,
        curve: const Interval(0.525, 0.675, curve: Curves.easeInOutSine),
      ),
    );

    // Phase 3: NEOERA wordmark reveal (1.35s – 1.75s -> 0.675 – 0.875)
    final CurvedAnimation wordmarkCurve = CurvedAnimation(
      parent: _launchController,
      curve: const Interval(0.675, 0.875, curve: NeoMotion.entranceCurve),
    );
    _wordmarkOpacity = Tween<double>(begin: 0.0, end: 1.0).animate(
      wordmarkCurve,
    );
    _wordmarkRise = Tween<double>(begin: 10.0, end: 0.0).animate(
      wordmarkCurve,
    );

    // Phase 4: Brief hold (1.75s – 1.86s), then smooth exit fade (1.86s – 2.00s)
    _exitOpacity = Tween<double>(begin: 1.0, end: 0.0).animate(
      CurvedAnimation(
        parent: _launchController,
        curve: const Interval(0.930, 1.000, curve: NeoMotion.exitCurve),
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
          const AssetImage(NeoConstants.emblemLightAssetPath),
          context,
        ),
      );
    }

    if (!_sequenceStarted) {
      _sequenceStarted = true;
      if (MediaQuery.disableAnimationsOf(context)) {
        _reducedMotionStatic = true;
        _launchController.value = 0.89;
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
    final bool isLarge = screenSize.shortestSide >= 600;
    final double emblemSize = isLarge
        ? 228.0
        : (screenSize.width * 0.48).clamp(168.0, 208.0);
    final double auraDiameter = emblemSize * 1.56;

    return Scaffold(
      backgroundColor: NeoColors.lightBackground,
      body: ColoredBox(
        color: NeoColors.lightBackground,
        child: SafeArea(
          child: Center(
            child: Padding(
              // Subtle optical lift so emblem + NEOERA feel poised above dead center.
              padding: EdgeInsets.only(bottom: isLarge ? 24.0 : 18.0),
              child: AnimatedBuilder(
                animation: _launchController,
                builder: (BuildContext context, Widget? staticEmblem) {
                  final double exitFade = _reducedMotionStatic
                      ? 1.0
                      : _exitOpacity.value;
                  final double ambientAlpha = _reducedMotionStatic
                      ? 0.14
                      : 0.15 * _ambientOpacity.value * exitFade;

                  final double drawT = _reducedMotionStatic
                      ? 1.0
                      : _emblemDrawProgress.value;
                  final double bodyOpacity = _reducedMotionStatic
                      ? 1.0
                      : _emblemBodyOpacity.value;
                  final double settleScale = _reducedMotionStatic
                      ? 1.0
                      : _emblemSettleScale.value;

                  final double silT = _reducedMotionStatic
                      ? 0.0
                      : _silhouetteDrawProgress.value;
                  final double silAlpha = _reducedMotionStatic
                      ? 0.0
                      : (0.28 *
                                _silhouetteDrawProgress.value *
                                _silhouetteFadeOut.value)
                            .clamp(0.0, 0.28);

                  final double sweepT = _reducedMotionStatic
                      ? 0.0
                      : _lightSweepProgress.value;
                  final double wordOpacity = _reducedMotionStatic
                      ? 1.0
                      : _wordmarkOpacity.value;
                  final double wordOffsetY = _reducedMotionStatic
                      ? 0.0
                      : _wordmarkRise.value;

                  return Opacity(
                    opacity: exitFade.clamp(0.0, 1.0),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Semantics(
                          label: 'NEOERA logo',
                          image: true,
                          child: SizedBox(
                            width: auraDiameter,
                            height: emblemSize * 1.16,
                            child: Stack(
                              alignment: Alignment.center,
                              children: <Widget>[
                                // Phase 1: Soft champagne-gold ambient aura
                                IgnorePointer(
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      gradient: RadialGradient(
                                        colors: <Color>[
                                          _champagneGold.withValues(
                                            alpha: ambientAlpha,
                                          ),
                                          _champagneGold.withValues(
                                            alpha: ambientAlpha * 0.30,
                                          ),
                                          Colors.transparent,
                                        ],
                                        stops: const <double>[0.0, 0.54, 0.94],
                                      ),
                                    ),
                                    child: SizedBox.square(
                                      dimension: auraDiameter,
                                    ),
                                  ),
                                ),
                                Transform.scale(
                                  scale: settleScale,
                                  child: SizedBox(
                                    width: emblemSize,
                                    height: emblemSize,
                                    child: Stack(
                                      alignment: Alignment.center,
                                      children: <Widget>[
                                        // Phase 2A: Delicate warm bronze silhouette trace
                                        if (silAlpha > 0.005)
                                          Opacity(
                                            opacity: silAlpha,
                                            child: _DirectionalStrokeMask(
                                              progress: silT,
                                              featherWidth: 0.34,
                                              child: ColorFiltered(
                                                colorFilter:
                                                    const ColorFilter.mode(
                                                      Color(0xFFC59342),
                                                      BlendMode.srcIn,
                                                    ),
                                                child: staticEmblem,
                                              ),
                                            ),
                                          ),
                                        // Phase 2B & 2C: Original 3D N directional facet reveal + non-nested sheen
                                        Opacity(
                                          opacity: bodyOpacity.clamp(0.0, 1.0),
                                          child: drawT < 0.999
                                              ? _DirectionalStrokeMask(
                                                  progress: drawT,
                                                  featherWidth: 0.26,
                                                  child: staticEmblem!,
                                                )
                                              : _MetallicLightSweepMask(
                                                  progress: sweepT,
                                                  child: staticEmblem!,
                                                ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        SizedBox(height: isLarge ? 26.0 : 20.0),
                        // Phase 3: NEOERA wordmark fade-in + subtle upward settle
                        Opacity(
                          opacity: wordOpacity.clamp(0.0, 1.0),
                          child: Transform.translate(
                            offset: Offset(0, wordOffsetY),
                            child: Text(
                              'NEOERA',
                              textAlign: TextAlign.center,
                              style: NeoTypography.displayFont(
                                TextStyle(
                                  fontSize: isLarge ? 24.0 : 20.0,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: isLarge ? 7.5 : 6.2,
                                  height: 1.2,
                                  color: _warmBronze,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
                child: Image.asset(
                  NeoConstants.emblemLightAssetPath,
                  width: emblemSize,
                  height: emblemSize,
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.high,
                  errorBuilder: (_, _, _) => Icon(
                    Icons.auto_awesome_rounded,
                    size: emblemSize * 0.45,
                    color: _champagneGold,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Soft diagonal stroke-following alpha mask (`BlendMode.dstIn`) that reveals
/// the untouched 3D N raster artwork from its left upright base through the
/// diagonal backbone to the right metallic tip without stretching or clipping boxes.
class _DirectionalStrokeMask extends StatelessWidget {
  const _DirectionalStrokeMask({
    required this.progress,
    required this.featherWidth,
    required this.child,
  });

  final double progress;
  final double featherWidth;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final double p = progress.clamp(0.0, 1.0);
    if (p >= 0.999) {
      return child;
    }
    if (p <= 0.001) {
      return Opacity(opacity: 0.0, child: child);
    }

    // Sweeps along the structural flow of the N (bottom-left -> peak -> right edge)
    // with strictly increasing stops for Skia/Impeller stability.
    final double edge = (p * (1.0 + featherWidth)).clamp(0.04, 1.0 + featherWidth);
    final double solidStop = (edge - featherWidth).clamp(0.0, 0.94);
    final double fadeStop = edge.clamp(solidStop + 0.04, 1.0);
    final double midStop = ((solidStop + fadeStop) * 0.5).clamp(
      solidStop + 0.01,
      fadeStop - 0.01,
    );

    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (Rect bounds) {
        if (solidStop <= 0.005) {
          return LinearGradient(
            begin: const Alignment(-1.0, 0.35),
            end: const Alignment(1.0, -0.35),
            colors: const <Color>[
              Colors.white,
              Color(0x88FFFFFF),
              Colors.transparent,
            ],
            stops: <double>[0.0, midStop, fadeStop],
          ).createShader(bounds);
        }
        return LinearGradient(
          begin: const Alignment(-1.0, 0.35),
          end: const Alignment(1.0, -0.35),
          colors: const <Color>[
            Colors.white,
            Colors.white,
            Color(0x88FFFFFF),
            Colors.transparent,
          ],
          stops: <double>[0.0, solidStop, midStop, fadeStop],
        ).createShader(bounds);
      },
      child: child,
    );
  }
}

/// Champagne-gold metallic sheen clipped exclusively to the opaque pixels of
/// the 3D N artwork (`BlendMode.srcATop`) so no rectangular highlight box ever appears.
class _MetallicLightSweepMask extends StatelessWidget {
  const _MetallicLightSweepMask({required this.progress, required this.child});

  final double progress;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final double t = progress.clamp(0.0, 1.0);
    if (t <= 0.001 || t >= 0.999) {
      return child;
    }

    final double center = -0.35 + (t * 1.70);
    return ShaderMask(
      blendMode: BlendMode.srcATop,
      shaderCallback: (Rect bounds) {
        return LinearGradient(
          begin: Alignment(center - 0.34, -0.65),
          end: Alignment(center + 0.34, 0.65),
          colors: <Color>[
            Colors.transparent,
            const Color(0xFFFFF8E8).withValues(alpha: 0.24),
            const Color(0xFFD8A852).withValues(alpha: 0.16),
            Colors.transparent,
          ],
          stops: const <double>[0.0, 0.44, 0.58, 1.0],
        ).createShader(bounds);
      },
      child: child,
    );
  }
}
