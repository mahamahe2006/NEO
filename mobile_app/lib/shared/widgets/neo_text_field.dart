import 'package:flutter/material.dart';

import '../../core/constants/neo_constants.dart';
import '../../core/theme/neo_colors.dart';

/// Rounded labeled text input matching the Stitch Login & Sign Up fields.
class NeoTextField extends StatelessWidget {
  const NeoTextField({
    super.key,
    required this.label,
    required this.hintText,
    required this.prefixIcon,
    required this.controller,
    this.focusNode,
    this.keyboardType,
    this.textInputAction,
    this.textCapitalization = TextCapitalization.none,
    this.autofillHints,
    this.enabled = true,
    this.obscureText = false,
    this.errorText,
    this.showValidBadge = false,
    this.suffixWidget,
    this.onChanged,
    this.onSubmitted,
  });

  final String label;
  final String hintText;
  final IconData prefixIcon;
  final TextEditingController controller;
  final FocusNode? focusNode;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final TextCapitalization textCapitalization;
  final Iterable<String>? autofillHints;
  final bool enabled;
  final bool obscureText;
  final String? errorText;
  final bool showValidBadge;
  final Widget? suffixWidget;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final NeoSemanticColors colors = NeoColors.of(context);
    final TextTheme textTheme = Theme.of(context).textTheme;
    final bool hasError = errorText != null && errorText!.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          style: textTheme.labelMedium?.copyWith(
            color: hasError ? colors.error : colors.textSecondary,
          ),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: controller,
          focusNode: focusNode,
          enabled: enabled,
          keyboardType: keyboardType,
          textInputAction: textInputAction,
          textCapitalization: textCapitalization,
          autofillHints: autofillHints,
          obscureText: obscureText,
          onChanged: onChanged,
          onSubmitted: onSubmitted,
          style: textTheme.bodyLarge,
          decoration: InputDecoration(
            hintText: hintText,
            enabledBorder: hasError
                ? OutlineInputBorder(
                    borderRadius: BorderRadius.circular(NeoRadii.md),
                    borderSide: BorderSide(color: colors.error),
                  )
                : null,
            focusedBorder: hasError
                ? OutlineInputBorder(
                    borderRadius: BorderRadius.circular(NeoRadii.md),
                    borderSide: BorderSide(
                      color: colors.error,
                      width: NeoMetrics.focusedStroke,
                    ),
                  )
                : null,
            prefixIcon: Icon(
              prefixIcon,
              size: 20,
              color: hasError ? colors.error : colors.textSecondary,
            ),
            suffixIcon: suffixWidget ??
                (showValidBadge
                    ? Icon(
                        Icons.check_circle_rounded,
                        size: 18,
                        color: colors.success,
                      )
                    : null),
          ),
        ),
        if (hasError) ...<Widget>[
          const SizedBox(height: 5),
          Text(
            errorText!,
            style: textTheme.labelMedium?.copyWith(
              color: colors.error,
            ),
          ),
        ],
      ],
    );
  }
}
