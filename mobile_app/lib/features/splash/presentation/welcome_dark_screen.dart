import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/neo_constants.dart';
import '../../../core/routes/app_routes.dart';
import '../../../core/theme/neo_colors.dart';
import '../../../services/authentication/auth_service.dart';
import '../../../services/startup/startup_state_service.dart';
import '../../../shared/widgets/neo_brand_pill.dart';
import '../../../shared/widgets/neo_emblem_view.dart';
import '../../../shared/widgets/neo_motion.dart';
import '../../../shared/widgets/neo_pill_button.dart';
import '../../../shared/widgets/neo_scaffold_frame.dart';
import '../widgets/liquid_orb_cta.dart';

/// NEO AI Welcome screen (Obsidian Dark & Wabi Light): first-launch onboarding
/// entry offering Sign In, Sign Up, and direct Guest-mode Try Voice Demo.
class WelcomeDarkScreen extends ConsumerStatefulWidget {
  const WelcomeDarkScreen({super.key});

  @override
  ConsumerState<WelcomeDarkScreen> createState() => _WelcomeDarkScreenState();
}

class _WelcomeDarkScreenState extends ConsumerState<WelcomeDarkScreen> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _enterVoiceDemo(BuildContext context, WidgetRef ref) async {
    await ref.read(startupStateProvider.notifier).enterGuestMode();
    if (!context.mounted) {
      return;
    }
    context.go(AppRoutes.voiceOrb);
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color accentText = NeoColors.accentTextFor(context);
    final StartupSessionState startupState = ref.watch(startupStateProvider);
    final bool showBackToMorph = startupState.enteredFromFirstLaunchMorph;

    return NeoScaffoldFrame(
      useWarmLightGradient: true,
      padding: const EdgeInsets.only(bottom: NeoConstants.gutterLg),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final bool isLaptop = constraints.maxWidth >= 820;

          final Widget headerChips = Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              if (showBackToMorph)
                NeoCircleIconButton(
                  icon: Icons.arrow_back_rounded,
                  tooltip: 'Back',
                  onPressed: () {
                    if (context.canPop()) {
                      context.pop();
                    } else {
                      context.go(AppRoutes.morph);
                    }
                  },
                )
              else
                const SizedBox(width: 44, height: 44),
              const SizedBox(width: 44),
            ],
          );

          final Widget heroIdentity = NeoEntranceFadeSlide(
            delay: const Duration(milliseconds: 50),
            child: Column(
              children: <Widget>[
                NeoEmblemView(
                  size: isLaptop ? 168 : 132,
                  imageScale: 1.0,
                  glowIntensity: 0.28,
                  showBorder: false,
                  featherEdges: false,
                  animateEntrance: true,
                  animatePulse: true,
                  levitate: true,
                ),
                const SizedBox(height: 10),
                Text.rich(
                  TextSpan(
                    text: 'Meet ',
                    style: textTheme.displaySmall?.copyWith(
                      fontSize: isLaptop ? 42 : 36,
                    ),
                    children: <InlineSpan>[
                      TextSpan(
                        text: 'NEO AI.',
                        style: textTheme.displaySmall?.copyWith(
                          fontSize: isLaptop ? 42 : 36,
                          fontWeight: FontWeight.w500,
                          color: isDark ? accentText : colorScheme.onSurface,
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
                      color: colorScheme.outlineVariant.withValues(alpha: 0.7),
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
          );

          final Widget authActions = NeoEntranceFadeSlide(
            delay: const Duration(milliseconds: 140),
            child: Column(
              children: <Widget>[
                if (startupState.startupNotice != null &&
                    startupState.startupNotice!.isNotEmpty) ...<Widget>[
                  _WelcomeStartupNoticeBanner(
                    message: startupState.startupNotice!,
                    showRetry: startupState.canRetrySessionRestore,
                  ),
                  const SizedBox(height: 12),
                ],
                NeoPrimaryPillButton(
                  label: 'Sign In',
                  height: 54,
                  leadingIcon: Icon(
                    Icons.login_rounded,
                    size: 19,
                    color: colorScheme.onPrimary,
                  ),
                  onPressed: () => context.push(AppRoutes.login),
                ),
                const SizedBox(height: 10),
                NeoSecondaryPillButton(
                  label: 'Sign Up',
                  height: 52,
                  leadingIcon: Icon(
                    Icons.person_add_alt_1_rounded,
                    size: 19,
                    color: colorScheme.onSurface,
                  ),
                  onPressed: () => context.push(AppRoutes.signup),
                ),
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: () => _enterVoiceDemo(context, ref),
                  icon: Icon(
                    Icons.mic_rounded,
                    size: 18,
                    color: accentText,
                  ),
                  label: Text(
                    'Try Voice Demo',
                    style: textTheme.labelLarge?.copyWith(
                      fontSize: 14,
                      color: accentText,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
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
                            : colorScheme.onSurface.withValues(alpha: 0.25),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    );
                  }),
                ),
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
                        Padding(
                          padding: const EdgeInsets.fromLTRB(24, 18, 24, 0),
                          child: headerChips,
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 32,
                            vertical: 20,
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: <Widget>[
                              Expanded(
                                flex: 6,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    const ObsidianOrbCluster(height: 190),
                                    const SizedBox(height: 8),
                                    heroIdentity,
                                  ],
                                ),
                              ),
                              const SizedBox(width: 40),
                              Expanded(
                                flex: 5,
                                child: ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(maxWidth: 380),
                                  child: Container(
                                    padding: const EdgeInsets.all(24),
                                    decoration: BoxDecoration(
                                      color: colorScheme.surface
                                          .withValues(alpha: isDark ? 0.7 : 0.85),
                                      borderRadius: BorderRadius.circular(
                                        NeoConstants.radiusXl,
                                      ),
                                      border: Border.all(
                                        color: colorScheme.outlineVariant
                                            .withValues(alpha: 0.55),
                                      ),
                                    ),
                                    child: authActions,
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
                        SizedBox(
                          height: 184,
                          child: Stack(
                            children: <Widget>[
                              const Positioned.fill(
                                child: ObsidianOrbCluster(height: 184),
                              ),
                              Positioned(
                                top: 18,
                                left: 20,
                                right: 20,
                                child: headerChips,
                              ),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: NeoConstants.pageMargin,
                          ),
                          child: heroIdentity,
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: NeoConstants.pageMargin,
                          ),
                          child: authActions,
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

class _WelcomeStartupNoticeBanner extends ConsumerStatefulWidget {
  const _WelcomeStartupNoticeBanner({
    required this.message,
    required this.showRetry,
  });

  final String message;
  final bool showRetry;

  @override
  ConsumerState<_WelcomeStartupNoticeBanner> createState() =>
      _WelcomeStartupNoticeBannerState();
}

class _WelcomeStartupNoticeBannerState
    extends ConsumerState<_WelcomeStartupNoticeBanner> {
  bool _isRetrying = false;

  Future<void> _retryRestore() async {
    if (_isRetrying) {
      return;
    }
    setState(() => _isRetrying = true);
    final GoRouter router = GoRouter.of(context);
    final AuthSessionNotifier authNotifier =
        ref.read(authSessionProvider.notifier);
    final StartupStateNotifier startupNotifier =
        ref.read(startupStateProvider.notifier);
    final AuthSessionValidationResult result =
        await authNotifier.restoreAndValidateSession(force: true);
    if (result.status == SessionValidationStatus.authenticated) {
      await startupNotifier.onAuthenticated();
      router.go(AppRoutes.chat);
      return;
    }
    await startupNotifier.resolvePostSplashRoute(
      result,
      firstLaunchIncludesMorph: false,
    );
    if (mounted) {
      setState(() => _isRetrying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(NeoConstants.radiusMd),
        border: Border.all(
          color: colorScheme.error.withValues(alpha: 0.45),
        ),
      ),
      child: Row(
        children: <Widget>[
          Icon(
            widget.showRetry
                ? Icons.wifi_off_rounded
                : Icons.lock_clock_rounded,
            size: 18,
            color: colorScheme.error,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              widget.message,
              style: textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurface,
              ),
            ),
          ),
          if (widget.showRetry) ...<Widget>[
            const SizedBox(width: 8),
            TextButton(
              onPressed: _isRetrying ? null : _retryRestore,
              child: _isRetrying
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Retry'),
            ),
          ],
        ],
      ),
    );
  }
}
