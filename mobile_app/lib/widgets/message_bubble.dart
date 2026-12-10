import 'package:flutter/material.dart';

import '../models/conversation.dart';

/// Chat message bubble supporting user prompts, NEO AI replies, and error notices,
/// with Copy and Regenerate/Retry actions.
class MessageBubble extends StatelessWidget {
  const MessageBubble({
    super.key,
    required this.message,
    required this.onCopy,
    this.onRegenerate,
  });

  final ChatMessage message;
  final VoidCallback onCopy;
  final VoidCallback? onRegenerate;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final bool isUser = message.role == MessageRole.user;
    final bool isAssistant = message.role == MessageRole.assistant;
    final bool isErrorNotice = message.role == MessageRole.systemNotice;

    final Color bubbleColor;
    final Color borderColor;
    if (isUser) {
      bubbleColor = colorScheme.primary.withValues(alpha: 0.18);
      borderColor = colorScheme.primary.withValues(alpha: 0.42);
    } else if (isAssistant) {
      bubbleColor = colorScheme.surfaceContainerHighest.withValues(alpha: 0.55);
      borderColor = colorScheme.primary.withValues(alpha: 0.24);
    } else {
      bubbleColor = colorScheme.errorContainer.withValues(alpha: 0.28);
      borderColor = colorScheme.error.withValues(alpha: 0.4);
    }

    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.82,
        ),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 6),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
          decoration: BoxDecoration(
            color: bubbleColor,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(18),
              topRight: const Radius.circular(18),
              bottomLeft: Radius.circular(isUser ? 18 : 6),
              bottomRight: Radius.circular(isUser ? 6 : 18),
            ),
            border: Border.all(color: borderColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              if (!isUser) ...<Widget>[
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      isAssistant
                          ? Icons.auto_awesome_rounded
                          : Icons.error_outline_rounded,
                      size: 15,
                      color: isAssistant
                          ? colorScheme.primary
                          : colorScheme.error,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      isAssistant ? 'NEO AI' : 'Error Notice',
                      style: textTheme.labelMedium?.copyWith(
                        color: isAssistant
                            ? colorScheme.primary
                            : colorScheme.error,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
              ],
              Text(
                message.content,
                style: textTheme.bodyLarge?.copyWith(
                  color: colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  _BubbleActionButton(
                    icon: Icons.copy_rounded,
                    label: 'Copy',
                    onTap: onCopy,
                  ),
                  if (!isUser && onRegenerate != null) ...<Widget>[
                    const SizedBox(width: 8),
                    _BubbleActionButton(
                      icon: Icons.refresh_rounded,
                      label: isErrorNotice ? 'Retry' : 'Regenerate',
                      onTap: onRegenerate!,
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BubbleActionButton extends StatelessWidget {
  const _BubbleActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 14, color: colorScheme.onSurfaceVariant),
            const SizedBox(width: 4),
            Text(
              label,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
