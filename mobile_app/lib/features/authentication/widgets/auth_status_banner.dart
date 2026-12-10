import 'package:flutter/material.dart';

import '../../../core/theme/neo_colors.dart';

/// Friendly inline error or success status banner for Login and Sign Up.
class AuthStatusBanner extends StatelessWidget {
  const AuthStatusBanner({
    super.key,
    required this.message,
    required this.isError,
  });

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final Color fg = isError ? colorScheme.error : NeoColors.success;
    final Color bg = isError
        ? colorScheme.errorContainer.withValues(alpha: 0.35)
        : NeoColors.success.withValues(alpha: 0.12);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: fg.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: <Widget>[
          Icon(
            isError ? Icons.info_outline_rounded : Icons.check_circle_outline_rounded,
            size: 18,
            color: fg,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: fg),
            ),
          ),
        ],
      ),
    );
  }
}
