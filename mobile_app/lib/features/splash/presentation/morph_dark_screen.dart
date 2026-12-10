import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/neo_constants.dart';
import '../../../core/routes/app_routes.dart';
import '../../../shared/widgets/neo_brand_pill.dart';
import '../../../shared/widgets/neo_emblem_view.dart';
import '../../../shared/widgets/neo_pill_button.dart';
import '../../../shared/widgets/neo_scaffold_frame.dart';
import '../widgets/liquid_orb_cta.dart';

/// NEO AI Morph Dark screen: orbital capability stage + refractive obsidian lens.
class MorphDarkScreen extends StatefulWidget {
  const MorphDarkScreen({super.key});

  @override
  State<MorphDarkScreen> createState() => _MorphDarkScreenState();
}

class _MorphDarkScreenState extends State<MorphDarkScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _orbitController;
  String _selectedFeature = 'chat';

  static const Map<String, String> _whispers = <String, String>{
    'chat': 'Ready to think and create with you',
    'voice': 'Hands-free natural voice conversations',
    'instant': 'Fast answers powered by NEO AI & Qwen 2.5',
  };

  @override
  void initState() {
    super.initState();
    _orbitController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 18),
    )..repeat();
  }

  @override
  void dispose() {
    _orbitController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;

    return NeoScaffoldFrame(
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          return SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: <Widget>[
                      Flexible(
                        child: NeoHeaderChipButton(
                          label: '← Intro',
                          onPressed: () => context.go(AppRoutes.splashAmber),
                        ),
                      ),
                      const SizedBox(width: 6),
                      const NeoBrandPill(),
                      const SizedBox(width: 6),
                      Flexible(
                        child: NeoHeaderChipButton(
                          label: 'Next →',
                          onPressed: () => context.go(AppRoutes.welcome),
                        ),
                      ),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: NeoConstants.gutterMd,
                    ),
                    child: Column(
                      children: <Widget>[
                        SizedBox(
                          width: 300,
                          height: 300,
                          child: Stack(
                            alignment: Alignment.center,
                            children: <Widget>[
                              AnimatedBuilder(
                                animation: _orbitController,
                                builder: (BuildContext context, Widget? _) {
                                  return Transform.rotate(
                                    angle: _orbitController.value * 2 * math.pi,
                                    child: Container(
                                      width: 280,
                                      height: 280,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: colorScheme.primary
                                              .withValues(alpha: 0.32),
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                              Container(
                                width: 236,
                                height: 236,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: colorScheme.outlineVariant
                                        .withValues(alpha: 0.45),
                                  ),
                                ),
                              ),
                              LiquidOrbCta(
                                size: 210,
                                morphContour: true,
                                onTap: () => context.go(AppRoutes.welcome),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    const NeoEmblemView(
                                      size: 62,
                                      glowIntensity: 0.25,
                                      showBorder: true,
                                    ),
                                    const SizedBox(height: 10),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: colorScheme.surfaceContainerLowest
                                            .withValues(alpha: 0.85),
                                        borderRadius:
                                            BorderRadius.circular(999),
                                        border: Border.all(
                                          color: colorScheme.primary
                                              .withValues(alpha: 0.35),
                                        ),
                                      ),
                                      child: Text.rich(
                                        TextSpan(
                                          text: 'Meet ',
                                          style: textTheme.headlineSmall,
                                          children: <InlineSpan>[
                                            TextSpan(
                                              text: 'NEO AI',
                                              style: textTheme.headlineSmall
                                                  ?.copyWith(
                                                fontStyle: FontStyle.italic,
                                                color: colorScheme.primary,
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
                                top: 6,
                                left: 10,
                                child: _MorphFeatureChip(
                                  icon: Icons.auto_awesome_rounded,
                                  label: 'Smart Chat',
                                  selected: _selectedFeature == 'chat',
                                  onTap: () => setState(
                                    () => _selectedFeature = 'chat',
                                  ),
                                ),
                              ),
                              Positioned(
                                top: 24,
                                right: 4,
                                child: _MorphFeatureChip(
                                  icon: Icons.mic_rounded,
                                  label: 'Voice',
                                  selected: _selectedFeature == 'voice',
                                  onTap: () => setState(
                                    () => _selectedFeature = 'voice',
                                  ),
                                ),
                              ),
                              Positioned(
                                bottom: 10,
                                right: 14,
                                child: _MorphFeatureChip(
                                  icon: Icons.bolt_rounded,
                                  label: 'Instant',
                                  selected: _selectedFeature == 'instant',
                                  onTap: () => setState(
                                    () => _selectedFeature = 'instant',
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: NeoConstants.gutterMd),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.surface,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: colorScheme.outlineVariant
                                  .withValues(alpha: 0.6),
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
                        ),
                      ],
                    ),
                  ),
                  Column(
                    children: <Widget>[
                      NeoPrimaryPillButton(
                        label: 'Tap glass lens to expand',
                        trailingIcon: Icons.arrow_forward_rounded,
                        height: 48,
                        onPressed: () => context.go(AppRoutes.welcome),
                      ),
                      const SizedBox(height: 12),
                      const _StepDots(activeIndex: 1),
                    ],
                  ),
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
