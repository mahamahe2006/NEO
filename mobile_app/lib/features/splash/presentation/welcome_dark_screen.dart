import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/neo_constants.dart';
import '../../../core/routes/app_routes.dart';
import '../../../shared/widgets/neo_brand_pill.dart';
import '../../../shared/widgets/neo_emblem_view.dart';
import '../../../shared/widgets/neo_pill_button.dart';
import '../../../shared/widgets/neo_scaffold_frame.dart';
import '../widgets/liquid_orb_cta.dart';

/// NEO AI Welcome Dark screen: floating obsidian orbs cluster, emblem,
/// encrypted workspace badge, and Google / Apple / Voice entry actions.
class WelcomeDarkScreen extends StatelessWidget {
  const WelcomeDarkScreen({super.key});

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
                  Column(
                    children: <Widget>[
                      Row(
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
                      const SizedBox(height: NeoConstants.gutterSm),
                      const ObsidianOrbCluster(height: 168),
                    ],
                  ),
                  Column(
                    children: <Widget>[
                      const NeoEmblemView(
                        size: 68,
                        glowIntensity: 0.25,
                        showBorder: true,
                      ),
                      const SizedBox(height: 10),
                      Text.rich(
                        TextSpan(
                          text: 'Meet ',
                          style: textTheme.displaySmall?.copyWith(fontSize: 32),
                          children: <InlineSpan>[
                            TextSpan(
                              text: 'NEO AI.',
                              style: textTheme.displaySmall?.copyWith(
                                fontSize: 32,
                                fontStyle: FontStyle.italic,
                                fontWeight: FontWeight.w500,
                                color: colorScheme.primary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Your personal intelligence platform',
                        textAlign: TextAlign.center,
                        style: textTheme.bodyLarge?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 5,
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
                            Icon(
                              Icons.lock_rounded,
                              size: 13,
                              color: colorScheme.primary,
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
                  Column(
                    children: <Widget>[
                      NeoPrimaryPillButton(
                        label: 'Continue with Google',
                        leadingIcon: const GoogleLogoMark(
                          size: 19,
                          monochromeDark: true,
                        ),
                        onPressed: () => context.go(AppRoutes.voiceOrb),
                      ),
                      const SizedBox(height: 10),
                      NeoSecondaryPillButton(
                        label: 'Continue with Apple',
                        leadingIcon: Icon(
                          Icons.apple_rounded,
                          size: 22,
                          color: colorScheme.onSurface,
                        ),
                        height: 54,
                        onPressed: () => context.go(AppRoutes.voiceOrb),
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
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
