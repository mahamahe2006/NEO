import 'package:flutter/material.dart';

import '../../../core/theme/neo_colors.dart';
import '../../../services/api/chat_api_service.dart';
import '../../../shared/widgets/neo_action_card.dart';
import '../../../shared/widgets/neo_emblem_view.dart';
import '../models/chat_models.dart';

/// Animated NEO AI user or assistant chat message bubble supporting Dark Obsidian
/// and Wabi Light themes, manual TTS playback, tunnel reconnect, and automation cards.
class ChatMessageBubble extends StatelessWidget {
  const ChatMessageBubble({
    super.key,
    required this.message,
    this.onSpeak,
    this.onFixTunnel,
    this.onApproveAction,
    this.onRejectAction,
    this.onOpenActionAgain,
    this.onOpenAccessibilitySettings,
  });

  final ChatMessage message;
  final VoidCallback? onSpeak;
  final VoidCallback? onFixTunnel;
  final VoidCallback? onApproveAction;
  final VoidCallback? onRejectAction;
  final VoidCallback? onOpenActionAgain;
  final VoidCallback? onOpenAccessibilitySettings;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final Color accentText = NeoColors.accentTextFor(context);
    final String displayText = message.isUser || message.isNotice
        ? message.content
        : ChatApiService.cleanDisplayReply(
            message.spokenReply ?? message.content,
          );

    return TweenAnimationBuilder<double>(
      key: ValueKey<int>(message.id),
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      builder: (BuildContext context, double progress, Widget? child) {
        return Opacity(
          opacity: progress,
          child: Transform.translate(
            offset: Offset(0, 8 * (1 - progress)),
            child: child,
          ),
        );
      },
      child: message.isUser
          ? Align(
              alignment: Alignment.centerRight,
              child: Container(
                margin: const EdgeInsets.only(bottom: 14),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 11,
                ),
                constraints: const BoxConstraints(maxWidth: 296),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHigh,
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(22),
                    topRight: Radius.circular(22),
                    bottomLeft: Radius.circular(22),
                    bottomRight: Radius.circular(6),
                  ),
                  border: Border.all(
                    color: accentText.withValues(alpha: 0.65),
                  ),
                ),
                child: SelectableText(
                  message.content,
                  style: textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurface,
                    height: 1.4,
                  ),
                ),
              ),
            )
          : Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const NeoEmblemView(
                        size: 32,
                        glowIntensity: 0.1,
                        showBorder: true,
                      ),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 11,
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.surface,
                            borderRadius: const BorderRadius.only(
                              topLeft: Radius.circular(6),
                              topRight: Radius.circular(22),
                              bottomRight: Radius.circular(22),
                              bottomLeft: Radius.circular(22),
                            ),
                            border: Border.all(
                              color: message.isNotice
                                  ? colorScheme.error.withValues(alpha: 0.45)
                                  : colorScheme.outlineVariant
                                      .withValues(alpha: 0.6),
                            ),
                          ),
                          child: SelectableText(
                            displayText,
                            style: textTheme.bodyMedium?.copyWith(
                              color: message.isNotice
                                  ? colorScheme.error
                                  : colorScheme.onSurface,
                              height: 1.45,
                            ),
                          ),
                        ),
                      ),
                      if (!message.isNotice && onSpeak != null)
                        IconButton(
                          tooltip: 'Speak reply',
                          visualDensity: VisualDensity.compact,
                          icon: Icon(
                            Icons.volume_up_outlined,
                            size: 18,
                            color: colorScheme.onSurfaceVariant,
                          ),
                          onPressed: onSpeak,
                        ),
                    ],
                  ),
                  if (message.isTunnelError && onFixTunnel != null)
                    Padding(
                      padding: const EdgeInsets.only(left: 42, top: 8),
                      child: OutlinedButton.icon(
                        onPressed: onFixTunnel,
                        icon: const Icon(Icons.link_rounded, size: 16),
                        label: const Text('Fix AI Tunnel URL'),
                      ),
                    ),
                  if (message.action != null)
                    Padding(
                      padding: const EdgeInsets.only(left: 42),
                      child: NeoActionCard(
                        action: message.action!,
                        statusMessage: message.actionStatus,
                        isApproved: message.actionApproved,
                        isRejected: message.actionRejected,
                        isRunning: false,
                        needsAccessibilitySetup: message.needsAccessibility,
                        onApprove: onApproveAction,
                        onReject: onRejectAction,
                        onOpenAgain: onOpenActionAgain,
                        onOpenAccessibilitySettings:
                            onOpenAccessibilitySettings,
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}
