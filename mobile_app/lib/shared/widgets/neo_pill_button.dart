import 'package:flutter/material.dart';

import '../../core/theme/neo_colors.dart';
import 'neo_motion.dart';

/// Primary warm amber-gold pill button with unified tactile feedback and smooth loading swap.
class NeoPrimaryPillButton extends StatelessWidget {
  const NeoPrimaryPillButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.isLoading = false,
    this.leadingIcon,
    this.trailingIcon,
    this.height = 54,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool isLoading;
  final Widget? leadingIcon;
  final IconData? trailingIcon;
  final double height;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;

    return NeoTactileScale(
      enabled: !isLoading && onPressed != null,
      child: SizedBox(
        width: double.infinity,
        height: height,
        child: FilledButton(
          onPressed: isLoading ? null : onPressed,
          style: FilledButton.styleFrom(
            backgroundColor: colorScheme.primary,
            foregroundColor: colorScheme.onPrimary,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            shape: const StadiumBorder(),
          ),
          child: AnimatedSwitcher(
            duration: NeoMotion.effectiveDuration(context, NeoMotion.stateChange),
            switchInCurve: NeoMotion.entranceCurve,
            switchOutCurve: NeoMotion.exitCurve,
            child: isLoading
                ? SizedBox(
                    key: const ValueKey<String>('loading'),
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: colorScheme.onPrimary,
                    ),
                  )
                : Row(
                    key: ValueKey<String>(label),
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      if (leadingIcon != null) ...<Widget>[
                        leadingIcon!,
                        const SizedBox(width: 8),
                      ],
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            label,
                            maxLines: 1,
                            style: textTheme.labelLarge?.copyWith(
                              color: colorScheme.onPrimary,
                            ),
                          ),
                        ),
                      ),
                      if (trailingIcon != null) ...<Widget>[
                        const SizedBox(width: 6),
                        Icon(
                          trailingIcon,
                          size: 18,
                          color: colorScheme.onPrimary,
                        ),
                      ],
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// Secondary obsidian pill button with unified tactile press feedback.
class NeoSecondaryPillButton extends StatelessWidget {
  const NeoSecondaryPillButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.leadingIcon,
    this.height = 50,
    this.backgroundColor,
    this.foregroundColor,
    this.borderColor,
  });

  final String label;
  final VoidCallback? onPressed;
  final Widget? leadingIcon;
  final double height;
  final Color? backgroundColor;
  final Color? foregroundColor;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final Color effectiveBg =
        backgroundColor ?? colorScheme.surfaceContainerLow;
    final Color effectiveFg = foregroundColor ?? colorScheme.onSurface;
    final Color effectiveBorder = borderColor ??
        colorScheme.outlineVariant.withValues(alpha: 0.65);

    return NeoTactileScale(
      enabled: onPressed != null,
      child: SizedBox(
        width: double.infinity,
        height: height,
        child: OutlinedButton(
          onPressed: onPressed,
          style: OutlinedButton.styleFrom(
            backgroundColor: effectiveBg,
            foregroundColor: effectiveFg,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            side: BorderSide(color: effectiveBorder),
            shape: const StadiumBorder(),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (leadingIcon != null) ...<Widget>[
                leadingIcon!,
                const SizedBox(width: 8),
              ],
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: textTheme.labelLarge?.copyWith(
                      color: effectiveFg,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Painted multicolor Google "G" mark matching the Stitch social auth buttons.
class GoogleLogoMark extends StatelessWidget {
  const GoogleLogoMark({super.key, this.size = 20, this.monochromeDark = false});

  final double size;
  final bool monochromeDark;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _GoogleGPainter(monochromeDark: monochromeDark),
    );
  }
}

class _GoogleGPainter extends CustomPainter {
  const _GoogleGPainter({required this.monochromeDark});
  final bool monochromeDark;

  @override
  void paint(Canvas canvas, Size size) {
    final double stroke = size.width * 0.2;
    final Rect rect = Rect.fromCircle(
      center: Offset(size.width / 2, size.height / 2),
      radius: (size.width / 2) - stroke / 2,
    );

    if (monochromeDark) {
      final Paint p = Paint()
        ..color = NeoColors.darkOnPrimary
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.butt;
      canvas.drawArc(rect, -0.35, 5.55, false, p);
      canvas.drawLine(
        Offset(size.width * 0.52, size.height / 2),
        Offset(size.width * 0.94, size.height / 2),
        p,
      );
      return;
    }

    Paint arcPaint(Color c) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt;

    canvas.drawArc(rect, -0.55, 1.35, false, arcPaint(const Color(0xFF4285F4)));
    canvas.drawArc(rect, 0.78, 1.65, false, arcPaint(const Color(0xFF34A853)));
    canvas.drawArc(rect, 2.42, 1.35, false, arcPaint(const Color(0xFFFBBC05)));
    canvas.drawArc(rect, 3.76, 1.55, false, arcPaint(const Color(0xFFEA4335)));
    canvas.drawLine(
      Offset(size.width * 0.52, size.height / 2),
      Offset(size.width * 0.94, size.height / 2),
      arcPaint(const Color(0xFF4285F4)),
    );
  }

  @override
  bool shouldRepaint(covariant _GoogleGPainter oldDelegate) =>
      oldDelegate.monochromeDark != monochromeDark;
}
