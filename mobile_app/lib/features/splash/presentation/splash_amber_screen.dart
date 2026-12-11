import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/neo_constants.dart';
import '../../../core/routes/app_routes.dart';
import '../../../core/theme/neo_colors.dart';
import '../../../core/theme/theme_provider.dart';
import '../../../shared/widgets/neo_brand_pill.dart';
import '../../../shared/widgets/neo_scaffold_frame.dart';
import '../widgets/liquid_orb_cta.dart';

/// Screen 1: Exact Stitch `splash_neo_ai_amber` with all animations:
/// - `fadeSlideUp` (420ms, 120ms delay) on header and footer
/// - `logoReveal3D` (700ms perspective X/Y rotation + scale) on sculpted emblem
/// - `goldenBreathe` (4.2s infinite glow pulse) around emblem
/// - `domeFloat` (4.2s) & `ringRipple` (2.4s) on bottom interactive liquid orb
/// - `handleSplashContinue` ("Entering workspace..." + 320ms fade -> Morph Dark)
class SplashAmberScreen extends ConsumerStatefulWidget {
  const SplashAmberScreen({super.key});

  @override
  ConsumerState<SplashAmberScreen> createState() => _SplashAmberScreenState();
}

class _SplashAmberScreenState extends ConsumerState<SplashAmberScreen>
    with TickerProviderStateMixin {
  late final AnimationController _logo3dController;
  late final AnimationController _enterUpController;
  late final AnimationController _breatheController;

  bool _enteringWorkspace = false;
  Timer? _enterDelayTimer;
  Timer? _navTimer;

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

    _logo3dController.forward();
    _enterDelayTimer = Timer(const Duration(milliseconds: 120), () {
      if (mounted) {
        _enterUpController.forward();
      }
    });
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
    _logo3dController.dispose();
    _enterUpController.dispose();
    _breatheController.dispose();
    super.dispose();
  }

  void _handleOrbTap() {
    if (_enteringWorkspace) {
      return;
    }
    setState(() => _enteringWorkspace = true);
    _navTimer = Timer(const Duration(milliseconds: 320), () {
      if (mounted) {
        context.go(AppRoutes.morph);
      }
    });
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
        padding: const EdgeInsets.symmetric(
          horizontal: 20,
          vertical: 18,
        ),
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            return SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    // Animated Header (`animate-enter-up`)
                    AnimatedBuilder(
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
                        children: <Widget>[
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: <Widget>[
                                const SizedBox(width: 40),
                                const NeoBrandPill(),
                                _ThemeLightbulbButton(
                                  isDark: themeMode == ThemeMode.dark,
                                  onTap: () => ref
                                      .read(themeModeProvider.notifier)
                                      .toggle(),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: NeoConstants.gutterMd),
                          Text.rich(
                            TextSpan(
                              text: 'Your Personal\n',
                              style: textTheme.displaySmall,
                              children: <InlineSpan>[
                                TextSpan(
                                  text: 'Intelligence\n',
                                  style: textTheme.displaySmall?.copyWith(
                                    fontStyle: FontStyle.italic,
                                    fontWeight: FontWeight.w500,
                                    color: accentText,
                                  ),
                                ),
                                const TextSpan(text: 'Built for Clarity'),
                              ],
                            ),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: NeoConstants.gutterSm),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 280),
                            child: Text(
                              isDark
                                  ? 'Voice, smart chat, and daily decisions in one calm obsidian workspace.'
                                  : 'Voice, smart chat, and daily decisions in one calm workspace.',
                              textAlign: TextAlign.center,
                              style: textTheme.bodyLarge?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Centerpiece Emblem (`logoReveal3D` + `goldenBreathe` + transparent radial `.orb-blend`)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: NeoConstants.gutterMd,
                      ),
                      child: AnimatedBuilder(
                        animation: Listenable.merge(
                          <Listenable>[logoCurve, _breatheController],
                        ),
                        builder: (BuildContext context, Widget? child) {
                          final double v = logoCurve.value;
                          final double rotX = (12 * math.pi / 180) * (1 - v);
                          final double rotY = (-8 * math.pi / 180) * (1 - v);
                          final double scale = 0.88 + (0.12 * v);
                          final double breathe = _breatheController.value;
                          final double glowAlpha =
                              isDark ? 0.08 + (0.10 * breathe) : 0.0;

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
                                width: 192,
                                height: 192,
                                child: Stack(
                                  alignment: Alignment.center,
                                  children: <Widget>[
                                    if (isDark)
                                      Container(
                                        width: 192,
                                        height: 192,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          gradient: RadialGradient(
                                            colors: <Color>[
                                              NeoColors.accentAmber
                                                  .withValues(alpha: glowAlpha),
                                              Colors.transparent,
                                            ],
                                            stops: const <double>[0.0, 0.72],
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
                        child: ClipOval(
                          child: SizedBox(
                            width: 184,
                            height: 184,
                            child: Transform.scale(
                              scale: 1.1,
                              child: Image.asset(
                                isDark
                                    ? NeoConstants.emblemAssetPath
                                    : NeoConstants.emblemLightAssetPath,
                                fit: BoxFit.cover,
                                filterQuality: FilterQuality.high,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),

                    // Bottom Interactive Orb Bubble (`animate-enter-up` + `domeFloat` + `ringRipple`)
                    AnimatedBuilder(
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
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Column(
                          children: <Widget>[
                            LiquidOrbCta(
                              size: 124,
                              onTap: _handleOrbTap,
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
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _ThemeLightbulbButton extends StatelessWidget {
  const _ThemeLightbulbButton({
    required this.isDark,
    required this.onTap,
  });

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
              isDark ? Icons.lightbulb_rounded : Icons.lightbulb_outline_rounded,
              size: 19,
              color: isDark ? colorScheme.primary : colorScheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}
