import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../models/health_status.dart';

/// Glowing gradient emblem representing NEO AI.
class NeoBrandEmblem extends StatelessWidget {
  const NeoBrandEmblem({
    super.key,
    this.size = 52,
    this.iconSize = 26,
  });

  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: <Color>[
            AppTheme.primaryBlue,
            AppTheme.accentIndigo,
            AppTheme.accentPurple,
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(size * 0.3),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: AppTheme.primaryBlue.withValues(alpha: 0.24),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Icon(
        Icons.auto_awesome_rounded,
        color: Colors.white,
        size: iconSize,
      ),
    );
  }
}

/// Compact pill communicating current backend connection status honestly.
class ConnectionStatusPill extends StatelessWidget {
  const ConnectionStatusPill({
    super.key,
    required this.label,
    this.isConnected = false,
    this.healthState,
  });

  final String label;
  final bool isConnected;
  final BackendHealthState? healthState;

  Color _resolveTone(ColorScheme colorScheme) {
    if (healthState != null) {
      switch (healthState!) {
        case BackendHealthState.healthy:
          return const Color(0xFF34D399);
        case BackendHealthState.degraded:
        case BackendHealthState.checking:
          return const Color(0xFFFBBF24);
        case BackendHealthState.error:
        case BackendHealthState.unknown:
          return colorScheme.secondary;
      }
    }
    return isConnected ? const Color(0xFF34D399) : colorScheme.secondary;
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final Color tone = _resolveTone(colorScheme);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: tone.withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: tone,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
