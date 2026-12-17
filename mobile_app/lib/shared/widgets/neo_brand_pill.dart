import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/neo_constants.dart';
import '../../core/routes/app_routes.dart';
import '../../core/theme/neo_colors.dart';

/// Compact centered "NEO AI" monogram mark using tonal surface separation.
class NeoBrandPill extends StatelessWidget {
  const NeoBrandPill({
    super.key,
    this.showBorder = false,
  });

  final bool showBorder;

  @override
  Widget build(BuildContext context) {
    final NeoSemanticColors colors = NeoColors.of(context);
    final TextTheme textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: NeoSpacing.md + 2,
        vertical: 7,
      ),
      decoration: BoxDecoration(
        color: colors.surfaceLow,
        borderRadius: BorderRadius.circular(NeoRadii.pill),
        border: showBorder
            ? Border.all(
                color: colors.border.withValues(alpha: NeoMetrics.borderAlphaSubtle),
              )
            : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          NeoMonogramIcon(
            size: 15,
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

    return Material(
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
            child: Icon(
              icon,
              size: 20,
              color: effectiveFg,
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

/// Faceted geometric NEO AI monogram mark rendered cleanly as crisp vector geometry.
class NeoMonogramIcon extends StatelessWidget {
  const NeoMonogramIcon({
    super.key,
    this.size = 16,
    required this.primaryColor,
    required this.secondaryColor,
  });

  final double size;
  final Color primaryColor;
  final Color secondaryColor;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _NeoMonogramPainter(
        primaryColor: primaryColor,
        secondaryColor: secondaryColor,
      ),
    );
  }
}

class _NeoMonogramPainter extends CustomPainter {
  const _NeoMonogramPainter({
    required this.primaryColor,
    required this.secondaryColor,
  });

  final Color primaryColor;
  final Color secondaryColor;

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;

    final Path outerPrism = Path()
      ..moveTo(w * 0.14, h * 0.82)
      ..lineTo(w * 0.44, h * 0.16)
      ..lineTo(w * 0.62, h * 0.50)
      ..lineTo(w * 0.86, h * 0.16)
      ..lineTo(w * 0.86, h * 0.84)
      ..lineTo(w * 0.66, h * 0.56)
      ..lineTo(w * 0.50, h * 0.84)
      ..lineTo(w * 0.34, h * 0.56)
      ..close();

    canvas.drawPath(
      outerPrism,
      Paint()
        ..color = secondaryColor.withValues(alpha: 0.16)
        ..style = PaintingStyle.fill,
    );

    final Paint strokePaint = Paint()
      ..color = primaryColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.45
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(outerPrism, strokePaint);

    // Inner amber facet spark
    final Path innerDiamond = Path()
      ..moveTo(w * 0.50, h * 0.36)
      ..lineTo(w * 0.61, h * 0.52)
      ..lineTo(w * 0.50, h * 0.68)
      ..lineTo(w * 0.39, h * 0.52)
      ..close();
    canvas.drawPath(
      innerDiamond,
      Paint()
        ..color = primaryColor
        ..style = PaintingStyle.fill,
    );
  }

  @override
  bool shouldRepaint(covariant _NeoMonogramPainter oldDelegate) =>
      oldDelegate.primaryColor != primaryColor ||
      oldDelegate.secondaryColor != secondaryColor;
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
