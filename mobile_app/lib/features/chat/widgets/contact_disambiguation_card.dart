import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/neo_colors.dart';
import '../../../services/neo_action_handler.dart';

/// Interactive Obsidian & Amber contact picker cards rendered inside Chat bubbles
/// or the Voice Orb transcript panel when a contact query matches 2+ entries.
class ContactDisambiguationCard extends StatelessWidget {
  const ContactDisambiguationCard({
    super.key,
    required this.selection,
    this.selectedContactName,
    this.isCancelled = false,
    this.onSelectContact,
    this.onCancel,
  });

  final PendingContactSelection selection;
  final String? selectedContactName;
  final bool isCancelled;
  final ValueChanged<NeoContactCandidate>? onSelectContact;
  final VoidCallback? onCancel;

  bool get _isResolved => selectedContactName != null || isCancelled;

  IconData _actionIcon() {
    switch (selection.actionType) {
      case NeoDeviceActionType.call:
        return Icons.call_rounded;
      case NeoDeviceActionType.meeting:
      case NeoDeviceActionType.reminder:
        return Icons.event_rounded;
      case NeoDeviceActionType.gmeet:
        return Icons.videocam_rounded;
      case NeoDeviceActionType.alarm:
        return Icons.alarm_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color accent = isDark ? NeoColors.accentAmber : colorScheme.primary;
    final Color surfaceCard = isDark
        ? NeoColors.darkSurfaceContainer
        : colorScheme.surfaceContainerLow;

    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? NeoColors.darkSurfaceLow : colorScheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: accent.withValues(alpha: _isResolved ? 0.28 : 0.52),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                Icons.contacts_outlined,
                size: 16,
                color: accent,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  isCancelled
                      ? 'Contact selection cancelled'
                      : selectedContactName != null
                          ? 'Selected: $selectedContactName'
                          : 'Choose contact for "${selection.queryName}"',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: _isResolved
                        ? colorScheme.onSurfaceVariant
                        : colorScheme.onSurface,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ...selection.matches.asMap().entries.map(
            (MapEntry<int, NeoContactCandidate> entry) {
              final int index = entry.key;
              final NeoContactCandidate candidate = entry.value;
              final bool isChosen = selectedContactName == candidate.displayName;
              final bool canTap = !_isResolved && onSelectContact != null;

              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Material(
                  color: isChosen
                      ? accent.withValues(alpha: isDark ? 0.16 : 0.12)
                      : surfaceCard,
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: canTap
                        ? () {
                            HapticFeedback.selectionClick();
                            onSelectContact!(candidate);
                          }
                        : null,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: isChosen
                              ? accent
                              : accent.withValues(
                                  alpha: _isResolved ? 0.15 : 0.42,
                                ),
                        ),
                      ),
                      child: Row(
                        children: <Widget>[
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: accent.withValues(alpha: 0.16),
                              border: Border.all(
                                color: accent.withValues(alpha: 0.45),
                              ),
                            ),
                            child: Icon(
                              Icons.person_outline_rounded,
                              size: 18,
                              color: accent,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Text(
                                  '${index + 1}. ${candidate.displayName}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: _isResolved && !isChosen
                                        ? colorScheme.onSurfaceVariant
                                        : colorScheme.onSurface,
                                  ),
                                ),
                                if (candidate.primaryDetail.isNotEmpty)
                                  Text(
                                    candidate.primaryDetail,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: textTheme.bodySmall?.copyWith(
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Icon(
                            isChosen ? Icons.check_circle_rounded : _actionIcon(),
                            size: 18,
                            color: _isResolved && !isChosen
                                ? colorScheme.onSurfaceVariant
                                    .withValues(alpha: 0.4)
                                : accent,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
          if (!_isResolved && onCancel != null)
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: () {
                  HapticFeedback.selectionClick();
                  onCancel!();
                },
                icon: const Icon(Icons.close_rounded, size: 16),
                label: const Text('Cancel'),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  foregroundColor: colorScheme.onSurfaceVariant,
                  side: BorderSide(
                    color: colorScheme.outlineVariant.withValues(alpha: 0.7),
                  ),
                  shape: const StadiumBorder(),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
