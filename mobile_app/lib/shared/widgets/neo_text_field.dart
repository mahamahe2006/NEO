import 'package:flutter/material.dart';

import '../../core/theme/neo_colors.dart';

/// Rounded labeled text input matching the Stitch Login & Sign Up fields.
class NeoTextField extends StatelessWidget {
  const NeoTextField({
    super.key,
    required this.label,
    required this.hintText,
    required this.prefixIcon,
    required this.controller,
    this.keyboardType,
    this.textInputAction,
    this.obscureText = false,
    this.errorText,
    this.showValidBadge = false,
    this.suffixWidget,
    this.onChanged,
  });

  final String label;
  final String hintText;
  final IconData prefixIcon;
  final TextEditingController controller;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final bool obscureText;
  final String? errorText;
  final bool showValidBadge;
  final Widget? suffixWidget;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          style: textTheme.labelMedium?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: controller,
          keyboardType: keyboardType,
          textInputAction: textInputAction,
          obscureText: obscureText,
          onChanged: onChanged,
          style: textTheme.bodyLarge,
          decoration: InputDecoration(
            hintText: hintText,
            prefixIcon: Icon(
              prefixIcon,
              size: 20,
              color: colorScheme.onSurfaceVariant,
            ),
            suffixIcon: suffixWidget ??
                (showValidBadge
                    ? const Icon(
                        Icons.check_circle_rounded,
                        size: 18,
                        color: NeoColors.success,
                      )
                    : null),
          ),
        ),
        if (errorText != null) ...<Widget>[
          const SizedBox(height: 5),
          Text(
            errorText!,
            style: textTheme.labelMedium?.copyWith(
              color: colorScheme.error,
            ),
          ),
        ],
      ],
    );
  }
}
