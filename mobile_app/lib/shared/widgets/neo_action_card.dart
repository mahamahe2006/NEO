import 'package:flutter/material.dart';

import '../../core/theme/neo_colors.dart';
import '../../services/api/chat_api_service.dart';

/// Displays an allowlisted NEO automation card (YouTube, Maps, Reminder, Call, SMS, Webhook)
/// with automatic execution status or Approve / Cancel controls for sensitive actions.
class NeoActionCard extends StatelessWidget {
  const NeoActionCard({
    super.key,
    required this.action,
    required this.statusMessage,
    required this.isApproved,
    required this.isRejected,
    required this.isRunning,
    this.onApprove,
    this.onReject,
    this.onOpenAgain,
  });

  final AgentActionModel action;
  final String? statusMessage;
  final bool isApproved;
  final bool isRejected;
  final bool isRunning;
  final VoidCallback? onApprove;
  final VoidCallback? onReject;
  final VoidCallback? onOpenAgain;

  IconData _iconForAction(String name) {
    return switch (name) {
      'open_youtube' => Icons.play_circle_outline_rounded,
      'open_maps' => Icons.map_outlined,
      'web_search' => Icons.search_rounded,
      'create_reminder' || 'list_reminders' => Icons.alarm_rounded,
      'call_phone' => Icons.call_outlined,
      'send_sms' => Icons.sms_outlined,
      'trigger_webhook' => Icons.webhook_rounded,
      _ => Icons.open_in_new_rounded,
    };
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final Color accentText = NeoColors.accentTextFor(context);

    final bool needsDecision =
        action.requiresApproval && !isApproved && !isRejected;
    final String badgeText = isRejected
        ? 'Cancelled'
        : needsDecision
            ? 'Approval Needed'
            : (isApproved || action.executionStatus == 'succeeded')
                ? 'Ready'
                : 'Queued';

    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHigh.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: needsDecision
              ? colorScheme.primary.withValues(alpha: 0.65)
              : colorScheme.outlineVariant.withValues(alpha: 0.65),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: colorScheme.primary.withValues(alpha: 0.14),
                ),
                child: Icon(
                  _iconForAction(action.name),
                  size: 19,
                  color: accentText,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      action.title,
                      style: textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (action.subtitle.isNotEmpty)
                      Text(
                        action.subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  color: colorScheme.surface,
                  border: Border.all(
                    color: colorScheme.outlineVariant.withValues(alpha: 0.6),
                  ),
                ),
                child: Text(
                  badgeText,
                  style: textTheme.labelSmall?.copyWith(
                    color: isRejected ? colorScheme.error : accentText,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          if (action.listedItems.isNotEmpty) ...<Widget>[
            const SizedBox(height: 10),
            ...action.listedItems.take(5).map((AgentActionModel item) {
              final String taskLabel =
                  (item.payload['task'] ?? item.subtitle).toString();
              return Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  children: <Widget>[
                    Icon(
                      Icons.check_circle_outline_rounded,
                      size: 15,
                      color: accentText,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        taskLabel,
                        style: textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],
          if (statusMessage != null && statusMessage!.isNotEmpty) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              statusMessage!,
              style: textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          if (needsDecision && (onApprove != null || onReject != null)) ...<Widget>[
            const SizedBox(height: 10),
            Row(
              children: <Widget>[
                if (onApprove != null)
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: isRunning ? null : onApprove,
                      icon: const Icon(Icons.check_rounded, size: 17),
                      label: Text(isRunning ? 'Running...' : 'Approve & Run'),
                    ),
                  ),
                if (onApprove != null && onReject != null)
                  const SizedBox(width: 8),
                if (onReject != null)
                  OutlinedButton(
                    onPressed: isRunning ? null : onReject,
                    child: const Text('Cancel'),
                  ),
              ],
            ),
          ] else if (!isRejected &&
              action.actionUrl != null &&
              onOpenAgain != null) ...<Widget>[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: onOpenAgain,
                icon: const Icon(Icons.open_in_new_rounded, size: 16),
                label: const Text('Open'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
