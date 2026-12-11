import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/neo_constants.dart';
import '../../../core/routes/app_routes.dart';
import '../../../core/theme/neo_colors.dart';
import '../../../shared/widgets/neo_brand_pill.dart';
import '../../../shared/widgets/neo_emblem_view.dart';
import '../../../shared/widgets/neo_pill_button.dart';
import '../../../shared/widgets/neo_scaffold_frame.dart';
import '../widgets/liquid_orb_cta.dart';

/// NEO AI Welcome screen (Obsidian Dark & Wabi Light): top 3D glass orbs
/// cluster, emblem, encrypted workspace badge, Try voice demo CTA, and auth.
class WelcomeDarkScreen extends StatelessWidget {
  const WelcomeDarkScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color accentText = NeoColors.accentTextFor(context);

    return NeoScaffoldFrame(
      useWarmLightGradient: true,
      padding: const EdgeInsets.only(bottom: NeoConstants.gutterLg),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          return SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  SizedBox(
                    height: 224,
                    child: Stack(
                      children: <Widget>[
                        const Positioned.fill(
                          child: ObsidianOrbCluster(height: 224),
                        ),
                        Positioned(
                          top: 18,
                          left: 20,
                          right: 20,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: <Widget>[
                              Flexible(
                                child: NeoHeaderChipButton(
                                  label: '← Morph',
                                  onPressed: () => context.go(AppRoutes.morph),
                                ),
                              ),
                              const SizedBox(width: 6),
                              const NeoBrandPill(),
                              const SizedBox(width: 6),
                              Flexible(
                                child: NeoHeaderChipButton(
                                  label: 'Replay ↺',
                                  onPressed: () =>
                                      context.go(AppRoutes.splashAmber),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: NeoConstants.pageMargin,
                    ),
                    child: Column(
                      children: <Widget>[
                        const NeoEmblemView(
                          size: 64,
                          glowIntensity: 0.25,
                          showBorder: true,
                        ),
                        const SizedBox(height: 12),
                        Text.rich(
                          TextSpan(
                            text: 'Meet ',
                            style:
                                textTheme.displaySmall?.copyWith(fontSize: 36),
                            children: <InlineSpan>[
                              TextSpan(
                                text: 'NEO AI.',
                                style: textTheme.displaySmall?.copyWith(
                                  fontSize: 36,
                                  fontStyle: isDark
                                      ? FontStyle.normal
                                      : FontStyle.normal,
                                  fontWeight: FontWeight.w500,
                                  color: isDark
                                      ? accentText
                                      : colorScheme.onSurface,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Your personal intelligence\nplatform',
                          textAlign: TextAlign.center,
                          style: textTheme.bodyLarge?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 13,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.surface,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: colorScheme.outlineVariant
                                  .withValues(alpha: 0.7),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Icon(
                                Icons.lock_rounded,
                                size: 13,
                                color: accentText,
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  'Private & encrypted workspace',
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.labelMedium,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: NeoConstants.pageMargin,
                    ),
                    child: Column(
                      children: <Widget>[
                        TextButton(
                          onPressed: () => context.go(AppRoutes.voiceOrb),
                          child: Text(
                            'Try voice demo →',
                            style: textTheme.labelLarge?.copyWith(
                              fontSize: 14,
                              color: accentText,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        if (isDark)
                          NeoPrimaryPillButton(
                            label: 'Continue with Google',
                            height: 56,
                            leadingIcon: const GoogleLogoMark(
                              size: 20,
                              monochromeDark: true,
                            ),
                            onPressed: () => context.go(AppRoutes.chat),
                          )
                        else
                          NeoSecondaryPillButton(
                            label: 'Continue with Google',
                            height: 56,
                            leadingIcon: const GoogleLogoMark(size: 20),
                            onPressed: () => context.go(AppRoutes.chat),
                          ),
                        const SizedBox(height: 10),
                        if (isDark)
                          NeoSecondaryPillButton(
                            label: 'Continue with Apple',
                            leadingIcon: Icon(
                              Icons.apple_rounded,
                              size: 22,
                              color: colorScheme.onSurface,
                            ),
                            height: 56,
                            onPressed: () => context.go(AppRoutes.chat),
                          )
                        else
                          NeoSecondaryPillButton(
                            label: 'Continue with Apple',
                            backgroundColor: const Color(0xFF1E1B18),
                            foregroundColor: Colors.white,
                            borderColor: const Color(0xFF1E1B18),
                            leadingIcon: const Icon(
                              Icons.apple_rounded,
                              size: 22,
                              color: Colors.white,
                            ),
                            height: 56,
                            onPressed: () => context.go(AppRoutes.chat),
                          ),
                        const SizedBox(height: 12),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: List<Widget>.generate(3, (int i) {
                            final bool active = i == 2;
                            return Container(
                              width: active ? 20 : 6,
                              height: 6,
                              margin: const EdgeInsets.symmetric(horizontal: 3),
                              decoration: BoxDecoration(
                                color: active
                                    ? colorScheme.primary
                                    : colorScheme.onSurface
                                        .withValues(alpha: 0.25),
                                borderRadius: BorderRadius.circular(99),
                              ),
                            );
                          }),
                        ),
                      ],
                    ),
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
