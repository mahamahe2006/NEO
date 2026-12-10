import 'package:flutter/material.dart';

import '../../../core/theme/neo_colors.dart';
import '../../../core/utils/validators.dart';

/// Real-time 4-segment password strength indicator + 3-item checklist
/// (`8+ chars`, `Uppercase`, `Number`) matching the Stitch Sign Up design.
class PasswordStrengthMeter extends StatelessWidget {
  const PasswordStrengthMeter({
    super.key,
    required this.strength,
  });

  final PasswordStrengthResult strength;

  Color _activeColor(ColorScheme colorScheme) {
    return switch (strength.score) {
      0 || 1 => colorScheme.error,
      2 => NeoColors.warning,
      3 => colorScheme.primary,
      _ => NeoColors.success,
    };
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final Color activeColor = _activeColor(colorScheme);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Row(
                children: List<Widget>.generate(4, (int i) {
                  final bool filled = i < strength.score;
                  return Expanded(
                    child: Container(
                      height: 4,
                      margin: EdgeInsets.only(right: i == 3 ? 0 : 4),
                      decoration: BoxDecoration(
                        color: filled ? activeColor : colorScheme.outlineVariant,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  );
                }),
              ),
            ),
            const SizedBox(width: 10),
            Text(
              strength.label,
              style: textTheme.labelMedium?.copyWith(
                color: strength.score == 0
                    ? colorScheme.onSurfaceVariant
                    : activeColor,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 12,
          runSpacing: 4,
          children: <Widget>[
            _RequirementItem(label: '8+ chars', met: strength.hasMinLength),
            _RequirementItem(label: 'Uppercase', met: strength.hasUppercase),
            _RequirementItem(label: 'Number', met: strength.hasNumber),
          ],
        ),
      ],
    );
  }
}

class _RequirementItem extends StatelessWidget {
  const _RequirementItem({
    required this.label,
    required this.met,
  });

  final String label;
  final bool met;

  @override
  Widget build(BuildContext context) {
    final Color color =
        met ? NeoColors.success : Theme.of(context).colorScheme.onSurfaceVariant;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(
          met ? Icons.check_circle_rounded : Icons.radio_button_unchecked,
          size: 14,
          color: color,
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(color: color),
        ),
      ],
    );
  }
}
