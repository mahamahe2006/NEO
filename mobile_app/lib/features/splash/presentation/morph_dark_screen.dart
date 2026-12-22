import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/neo_constants.dart';
import '../../../core/routes/app_routes.dart';
import '../../../core/theme/neo_colors.dart';
import '../../../services/neo_permission_manager.dart';
import '../../../services/startup/startup_state_service.dart';
import '../../../shared/widgets/neo_brand_pill.dart';
import '../../../shared/widgets/neo_emblem_view.dart';
import '../../../shared/widgets/neo_motion.dart';
import '../../../shared/widgets/neo_pill_button.dart';
import '../../../shared/widgets/neo_scaffold_frame.dart';
import '../widgets/liquid_orb_cta.dart';

/// NEO AI Morph Dark screen: orbital capability stage + refractive obsidian lens.
class MorphDarkScreen extends ConsumerStatefulWidget {
  const MorphDarkScreen({super.key});

  @override
  ConsumerState<MorphDarkScreen> createState() => _MorphDarkScreenState();
}

class _MorphDarkScreenState extends ConsumerState<MorphDarkScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _orbitController;
  final ScrollController _scrollController = ScrollController();
  String _selectedFeature = 'chat';

  static const Map<String, String> _whispers = <String, String>{
    'chat': 'Ready to think and create with you',
    'voice': 'Hands-free natural voice conversations',
    'instant': 'Fast answers powered by NEO AI & Qwen 3',
  };

  @override
  void initState() {
    super.initState();
    _orbitController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 18),
    )..repeat();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(
          ref
              .read(neoPermissionManagerProvider)
              .ensureStartupPermissionsRequested(),
        );
      }
    });
  }

  @override
  void dispose() {
    _orbitController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _goToWelcome() async {
    await ref
        .read(startupStateProvider.notifier)
        .markOnboardingCompleted(fromFirstLaunchMorph: true);
    if (!mounted) {
      return;
    }
    context.go(AppRoutes.welcome);
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color accentText = NeoColors.accentTextFor(context);

    return NeoScaffoldFrame(
      useWarmLightGradient: true,
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final bool isLaptop = constraints.maxWidth >= 820;

          final Widget headerRow = Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              NeoCircleIconButton(
                icon: Icons.arrow_back_rounded,
                tooltip: 'Back',
                onPressed: () {
                  if (context.canPop()) {
                    context.pop();
                  } else {
                    context.go(AppRoutes.splashAmber);
                  }
                },
              ),
              const NeoBrandPill(),
              Flexible(
                child: NeoHeaderChipButton(
                  label: 'Next',
                  trailingIcon: Icons.arrow_forward_rounded,
                  onPressed: _goToWelcome,
                ),
              ),
            ],
          );

          final double stageDimension = isLaptop ? 356 : 316;
          final double orbSize = isLaptop ? 256 : 228;
          final double emblemSize = isLaptop ? 98 : 86;

          final Widget orbitalStage = FittedBox(
            fit: BoxFit.scaleDown,
            child: SizedBox(
              width: stageDimension,
              height: stageDimension,
              child: Stack(
                alignment: Alignment.center,
                children: <Widget>[
                  AnimatedBuilder(
                    animation: _orbitController,
                    builder: (BuildContext context, Widget? _) {
                      return Transform.rotate(
                        angle: _orbitController.value * 2 * math.pi,
                        child: CustomPaint(
                          size: Size.square(stageDimension - 28),
                          painter: _DashedCirclePainter(
                            color: colorScheme.primary.withValues(alpha: 0.34),
                          ),
                        ),
                      );
                    },
                  ),
                  Container(
                    width: orbSize + 18,
                    height: orbSize + 18,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color:
                            colorScheme.outlineVariant.withValues(alpha: 0.4),
                      ),
                    ),
                  ),
                  LiquidOrbCta(
                    size: orbSize,
                    morphContour: true,
                    showRippleRing: false,
                    onTap: _goToWelcome,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        NeoEmblemView(
                          size: emblemSize,
                          imageScale: 1.0,
                          glowIntensity: 0.22,
                          showBorder: false,
                          featherEdges: false,
                          animatePulse: true,
                        ),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.surfaceContainerLowest
                                .withValues(alpha: 0.92),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color:
                                  colorScheme.primary.withValues(alpha: 0.38),
                            ),
                            boxShadow: <BoxShadow>[
                              BoxShadow(
                                color: isDark
                                    ? Colors.black.withValues(alpha: 0.65)
                                    : const Color(0xFF1E1B18)
                                        .withValues(alpha: 0.14),
                                blurRadius: 18,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: Text.rich(
                            TextSpan(
                              text: 'Meet ',
                              style: textTheme.headlineSmall,
                              children: <InlineSpan>[
                                TextSpan(
                                  text: 'NEO AI',
                                  style: textTheme.headlineSmall?.copyWith(
                                    fontStyle: FontStyle.italic,
                                    color: accentText,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Positioned(
                    top: 10,
                    left: 6,
                    child: AnimatedBuilder(
                      animation: _orbitController,
                      builder: (BuildContext context, Widget? child) {
                        final double dy = 4.0 *
                            math.sin(_orbitController.value * 2 * math.pi * 6);
                        return Transform.translate(
                          offset: Offset(0, dy),
                          child: child,
                        );
                      },
                      child: _MorphFeatureChip(
                        icon: Icons.auto_awesome_rounded,
                        label: 'Smart Chat',
                        selected: _selectedFeature == 'chat',
                        onTap: () => setState(() => _selectedFeature = 'chat'),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 32,
                    right: 4,
                    child: AnimatedBuilder(
                      animation: _orbitController,
                      builder: (BuildContext context, Widget? child) {
                        final double dy = 4.0 *
                            math.sin(
                              (_orbitController.value * 2 * math.pi * 5) + 1.2,
                            );
                        return Transform.translate(
                          offset: Offset(0, dy),
                          child: child,
                        );
                      },
                      child: _MorphFeatureChip(
                        icon: Icons.mic_rounded,
                        label: 'Voice',
                        selected: _selectedFeature == 'voice',
                        onTap: () => setState(() => _selectedFeature = 'voice'),
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: 14,
                    right: 14,
                    child: AnimatedBuilder(
                      animation: _orbitController,
                      builder: (BuildContext context, Widget? child) {
                        final double dy = 4.0 *
                            math.sin(
                              (_orbitController.value * 2 * math.pi * 5.5) +
                                  2.4,
                            );
                        return Transform.translate(
                          offset: Offset(0, dy),
                          child: child,
                        );
                      },
                      child: _MorphFeatureChip(
                        icon: Icons.bolt_rounded,
                        label: 'Instant',
                        selected: _selectedFeature == 'instant',
                        onTap: () =>
                            setState(() => _selectedFeature = 'instant'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );

          final Widget whisperPill = Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 10,
            ),
            decoration: BoxDecoration(
              color: colorScheme.surface,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: colorScheme.outlineVariant.withValues(alpha: 0.6),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: colorScheme.primary,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    _whispers[_selectedFeature] ?? '',
                    style: textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
          );

          final Widget footerActions = NeoEntranceFadeSlide(
            delay: const Duration(milliseconds: 110),
            child: Column(
              children: <Widget>[
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 264),
                  child: NeoPrimaryPillButton(
                    label: 'Tap glass lens to expand',
                    trailingIcon: Icons.arrow_forward_rounded,
                    height: 50,
                    onPressed: _goToWelcome,
                  ),
                ),
                const SizedBox(height: 12),
                const _StepDots(activeIndex: 1),
              ],
            ),
          );

          return SingleChildScrollView(
            controller: _scrollController,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: isLaptop
                  ? Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: <Widget>[
                        headerRow,
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 24,
                            vertical: 20,
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: <Widget>[
                              Expanded(
                                flex: 6,
                                child: Center(child: orbitalStage),
                              ),
                              const SizedBox(width: 32),
                              Expanded(
                                flex: 5,
                                child: ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(maxWidth: 380),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: <Widget>[
                                      Text.rich(
                                        TextSpan(
                                          text: 'Adaptive\n',
                                          style: textTheme.displaySmall
                                              ?.copyWith(fontSize: 34),
                                          children: <InlineSpan>[
                                            TextSpan(
                                              text: 'Intelligence Core',
                                              style: textTheme.displaySmall
                                                  ?.copyWith(
                                                fontSize: 34,
                                                fontStyle: FontStyle.italic,
                                                color: accentText,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(height: 12),
                                      whisperPill,
                                      const SizedBox(height: 24),
                                      footerActions,
                                    ],
                                  ),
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
                        headerRow,
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: NeoConstants.gutterMd,
                          ),
                          child: Column(
                            children: <Widget>[
                              orbitalStage,
                              const SizedBox(height: NeoConstants.gutterMd),
                              whisperPill,
                            ],
                          ),
                        ),
                        footerActions,
                      ],
                    ),
            ),
          );
        },
      ),
    );
  }
}

class _MorphFeatureChip extends StatelessWidget {
  const _MorphFeatureChip({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: selected ? colorScheme.surfaceContainerHigh : colorScheme.surface,
      shape: StadiumBorder(
        side: BorderSide(
          color: selected
              ? colorScheme.primary.withValues(alpha: 0.7)
              : colorScheme.outlineVariant.withValues(alpha: 0.65),
        ),
      ),
      child: InkWell(
        onTap: onTap,
        customBorder: const StadiumBorder(),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 14, color: colorScheme.primary),
              const SizedBox(width: 5),
              Text(
                label,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: colorScheme.onSurface,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DashedCirclePainter extends CustomPainter {
  const _DashedCirclePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = Offset(size.width / 2, size.height / 2);
    final double radius = size.shortestSide / 2;
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    const int segments = 68;
    const double arcSpan = (2 * math.pi) / segments;
    for (int i = 0; i < segments; i++) {
      final double start = i * arcSpan;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        start,
        arcSpan * 0.45,
        false,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _DashedCirclePainter oldDelegate) =>
      oldDelegate.color != color;
}

class _StepDots extends StatelessWidget {
  const _StepDots({required this.activeIndex});
  final int activeIndex;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List<Widget>.generate(3, (int i) {
        final bool active = i == activeIndex;
        return Container(
          width: active ? 20 : 6,
          height: 6,
          margin: const EdgeInsets.symmetric(horizontal: 3),
          decoration: BoxDecoration(
            color: active
                ? colorScheme.primary
                : colorScheme.onSurface.withValues(alpha: 0.25),
            borderRadius: BorderRadius.circular(99),
          ),
        );
      }),
    );
  }
}
