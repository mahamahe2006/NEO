import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/neo_constants.dart';
import '../../core/routes/app_routes.dart';

/// Signature centered "NEO AI" diamond pill badge from the Stitch design.
class NeoBrandPill extends StatelessWidget {
  const NeoBrandPill({super.key});

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.65),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          NeoMonogramIcon(
            size: 15,
            primaryColor: colorScheme.primary,
            secondaryColor: colorScheme.onSurface,
          ),
          const SizedBox(width: 7),
          Text(
            NeoConstants.appName,
            style: textTheme.labelMedium?.copyWith(
              color: colorScheme.onSurface,
              letterSpacing: 1.6,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// Circular 44px architectural icon button matching Stitch header buttons.
class NeoCircleIconButton extends StatelessWidget {
  const NeoCircleIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.iconColor,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: colorScheme.surface,
      shape: CircleBorder(
        side: BorderSide(
          color: colorScheme.outlineVariant.withValues(alpha: 0.55),
        ),
      ),
      child: InkWell(
        onTap: onPressed,
        customBorder: const CircleBorder(),
        child: Tooltip(
          message: tooltip,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Icon(
              icon,
              size: 19,
              color: iconColor ?? colorScheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}

/// Compact rounded pill navigation chip used in Morph/Welcome headers.
class NeoHeaderChipButton extends StatelessWidget {
  const NeoHeaderChipButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.leadingIcon,
    this.trailingIcon,
  });

  final String label;
  final VoidCallback onPressed;
  final IconData? leadingIcon;
  final IconData? trailingIcon;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final Color iconColor = colorScheme.onSurfaceVariant;
    return Material(
      color: colorScheme.surface,
      shape: StadiumBorder(
        side: BorderSide(
          color: colorScheme.outlineVariant.withValues(alpha: 0.6),
        ),
      ),
      child: InkWell(
        onTap: onPressed,
        customBorder: const StadiumBorder(),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (leadingIcon != null) ...<Widget>[
                Icon(leadingIcon, size: 14, color: iconColor),
                const SizedBox(width: 4),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: iconColor,
                      ),
                ),
              ),
              if (trailingIcon != null) ...<Widget>[
                const SizedBox(width: 4),
                Icon(trailingIcon, size: 14, color: iconColor),
              ],
            ],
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

/// Shared 44px top navigation header with back button and centered NEO AI pill.
class NeoBackHeader extends StatelessWidget {
  const NeoBackHeader({
    super.key,
    this.fallbackRoute = AppRoutes.welcome,
    this.onBack,
  });

  final String fallbackRoute;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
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
          const NeoBrandPill(),
        ],
      ),
    );
  }
}
