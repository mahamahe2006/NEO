import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/neo_constants.dart';
import '../../core/routes/app_routes.dart';
import '../../core/theme/neo_colors.dart';
import 'neo_motion.dart';

/// Compact centered "NEO AI" monogram mark using tonal surface separation.
/// Tapping navigates back to the main Splash page when outside Splash.
class NeoBrandPill extends StatelessWidget {
  const NeoBrandPill({
    super.key,
    this.showBorder = false,
    this.navigateToSplashOnTap = true,
    this.onTap,
  });

  final bool showBorder;
  final bool navigateToSplashOnTap;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final NeoSemanticColors colors = NeoColors.of(context);
    final TextTheme textTheme = Theme.of(context).textTheme;
    final GoRouter? router = GoRouter.maybeOf(context);
    final bool isAlreadyOnSplash =
        router?.routeInformationProvider.value.uri.path == AppRoutes.splashAmber;
    final VoidCallback? effectiveOnTap = onTap ??
        (navigateToSplashOnTap && router != null && !isAlreadyOnSplash
            ? () {
                HapticFeedback.selectionClick();
                router.go(AppRoutes.splashAmber);
              }
            : null);

    final OutlinedBorder shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(NeoRadii.pill),
      side: showBorder
          ? BorderSide(
              color: colors.border.withValues(alpha: NeoMetrics.borderAlphaSubtle),
            )
          : BorderSide.none,
    );

    final Widget pill = NeoTactileScale(
      enabled: effectiveOnTap != null,
      child: Material(
        color: colors.surfaceLow,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: effectiveOnTap,
          customBorder: shape,
          hoverColor: colors.textPrimary.withValues(alpha: NeoMetrics.hoverTintAlpha),
          splashColor: colors.textPrimary.withValues(alpha: NeoMetrics.pressTintAlpha),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: NeoSpacing.md,
              vertical: 5,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                NeoMonogramIcon(
                  size: 22,
                  primaryColor: colors.primary,
                  secondaryColor: colors.textPrimary,
                ),
                const SizedBox(width: 7),
                Text(
                  NeoConstants.appName,
                  style: textTheme.labelMedium?.copyWith(
                    color: colors.textPrimary,
                    letterSpacing: 1.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (effectiveOnTap == null) {
      return pill;
    }
    return Tooltip(
      message: 'Go to Splash page',
      child: pill,
    );
  }
}

/// Borderless-by-default 44px icon button with quiet tonal hover & press feedback.
class NeoCircleIconButton extends StatelessWidget {
  const NeoCircleIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.iconColor,
    this.backgroundColor,
    this.showBorder = false,
    this.size = NeoMetrics.iconButtonSize,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final Color? iconColor;
  final Color? backgroundColor;
  final bool showBorder;
  final double size;

  @override
  Widget build(BuildContext context) {
    final NeoSemanticColors colors = NeoColors.of(context);
    final Color effectiveBg = backgroundColor ?? Colors.transparent;
    final Color effectiveFg = onPressed == null
        ? colors.disabled
        : (iconColor ?? colors.textPrimary);

    return NeoTactileScale(
      enabled: onPressed != null,
      pressedScale: NeoMotion.iconTapScale,
      child: Material(
        color: effectiveBg,
        shape: CircleBorder(
          side: showBorder
              ? BorderSide(
                  color: colors.border.withValues(alpha: NeoMetrics.borderAlphaDefault),
                )
              : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          customBorder: const CircleBorder(),
          hoverColor: colors.textPrimary.withValues(alpha: NeoMetrics.hoverTintAlpha),
          splashColor: colors.textPrimary.withValues(alpha: NeoMetrics.pressTintAlpha),
          child: Tooltip(
            message: tooltip,
            child: SizedBox(
              width: size,
              height: size,
              child: AnimatedSwitcher(
                duration: NeoMotion.effectiveDuration(
                  context,
                  NeoMotion.iconTransition,
                ),
                switchInCurve: NeoMotion.entranceCurve,
                switchOutCurve: NeoMotion.exitCurve,
                child: Icon(
                  icon,
                  key: ValueKey<int>(icon.codePoint),
                  size: 20,
                  color: effectiveFg,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Quiet navigation action chip used in headers without noisy borders.
class NeoHeaderChipButton extends StatelessWidget {
  const NeoHeaderChipButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.leadingIcon,
    this.trailingIcon,
    this.showBorder = false,
  });

  final String label;
  final VoidCallback onPressed;
  final IconData? leadingIcon;
  final IconData? trailingIcon;
  final bool showBorder;

  @override
  Widget build(BuildContext context) {
    final NeoSemanticColors colors = NeoColors.of(context);
    final Color fg = colors.textSecondary;
    final OutlinedBorder shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(NeoRadii.pill),
      side: showBorder
          ? BorderSide(
              color: colors.border.withValues(alpha: NeoMetrics.borderAlphaSubtle),
            )
          : BorderSide.none,
    );

    return Material(
      color: showBorder ? colors.surfaceLow : Colors.transparent,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        customBorder: shape,
        hoverColor: colors.textPrimary.withValues(alpha: NeoMetrics.hoverTintAlpha),
        splashColor: colors.textPrimary.withValues(alpha: NeoMetrics.pressTintAlpha),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: NeoMetrics.minTouchTarget),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: NeoSpacing.md,
              vertical: NeoSpacing.sm,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (leadingIcon != null) ...<Widget>[
                  Icon(leadingIcon, size: 15, color: fg),
                  const SizedBox(width: NeoSpacing.xs),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          color: fg,
                        ),
                  ),
                ),
                if (trailingIcon != null) ...<Widget>[
                  const SizedBox(width: NeoSpacing.xs),
                  Icon(trailingIcon, size: 15, color: fg),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Theme-aware sculpted 3D NEO AI brand mark for pills, chips, and compact headers.
class NeoMonogramIcon extends StatelessWidget {
  const NeoMonogramIcon({
    super.key,
    this.size = 20,
    this.primaryColor,
    this.secondaryColor,
  });

  final double size;
  final Color? primaryColor;
  final Color? secondaryColor;

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final String assetPath = isDark
        ? NeoConstants.emblemAssetPath
        : NeoConstants.emblemLightAssetPath;
    final Color fallbackColor =
        primaryColor ?? Theme.of(context).colorScheme.primary;

    return SizedBox(
      width: size,
      height: size,
      child: Center(
        child: Transform.scale(
          scale: 1.18,
          child: Image.asset(
            assetPath,
            width: size,
            height: size,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.high,
            errorBuilder: (_, _, _) => Icon(
              Icons.diamond_rounded,
              size: size * 0.85,
              color: fallbackColor,
            ),
          ),
        ),
      ),
    );
  }
}

/// Shared 44px top navigation header with quiet back icon and centered brand/title.
class NeoBackHeader extends StatelessWidget {
  const NeoBackHeader({
    super.key,
    this.fallbackRoute = AppRoutes.welcome,
    this.onBack,
    this.title,
    this.showBrandPill = true,
    this.trailing,
  });

  final String fallbackRoute;
  final VoidCallback? onBack;
  final String? title;
  final bool showBrandPill;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: NeoMetrics.iconButtonSize,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          Align(
            alignment: Alignment.centerLeft,
            child: NeoCircleIconButton(
              icon: Icons.arrow_back_rounded,
              tooltip: 'Go back',
              onPressed: onBack ??
                  () {
                    if (context.canPop()) {
                      context.pop();
                    } else {
                      context.go(fallbackRoute);
                    }
                  },
            ),
          ),
          if (title != null)
            Text(
              title!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium,
            )
          else if (showBrandPill)
            const NeoBrandPill(),
          if (trailing != null)
            Align(
              alignment: Alignment.centerRight,
              child: trailing!,
            ),
        ],
      ),
    );
  }
}
