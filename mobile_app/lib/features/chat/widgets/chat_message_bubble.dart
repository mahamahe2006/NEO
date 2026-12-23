import 'package:flutter/material.dart';

import '../../../core/theme/neo_colors.dart';
import '../../../services/api/chat_api_service.dart';
import '../../../services/neo_action_handler.dart';
import '../../../shared/widgets/neo_action_card.dart';
import '../../../shared/widgets/neo_emblem_view.dart';
import '../../../shared/widgets/neo_motion.dart';
import '../models/chat_models.dart';
import 'contact_disambiguation_card.dart';
import 'neo_markdown_text.dart';

/// Animated NEO AI user or assistant chat message bubble supporting Dark Obsidian
/// and Wabi Light themes, file/image attachments, Copy / Read Aloud / Regenerate actions,
/// tunnel reconnect, and automation cards.
class ChatMessageBubble extends StatelessWidget {
  const ChatMessageBubble({
    super.key,
    required this.message,
    this.isStreaming = false,
    this.onCopy,
    this.onSpeak,
    this.onRegenerate,
    this.onFixTunnel,
    this.onApproveAction,
    this.onRejectAction,
    this.onOpenActionAgain,
    this.onOpenAccessibilitySettings,
    this.onSelectContact,
    this.onCancelContactSelection,
  });

  final ChatMessage message;
  final bool isStreaming;
  final VoidCallback? onCopy;
  final VoidCallback? onSpeak;
  final VoidCallback? onRegenerate;
  final VoidCallback? onFixTunnel;
  final VoidCallback? onApproveAction;
  final VoidCallback? onRejectAction;
  final VoidCallback? onOpenActionAgain;
  final VoidCallback? onOpenAccessibilitySettings;
  final ValueChanged<NeoContactCandidate>? onSelectContact;
  final VoidCallback? onCancelContactSelection;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color accentText = NeoColors.accentTextFor(context);
    final String displayText = message.isUser || message.isNotice
        ? message.content
        : ChatApiService.cleanMarkdownReply(message.content);

    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
    return TweenAnimationBuilder<double>(
      key: ValueKey<int>(message.id),
      tween: Tween<double>(begin: reduceMotion ? 1.0 : 0.0, end: 1.0),
      duration: NeoMotion.effectiveDuration(context, NeoMotion.stateChange),
      curve: NeoMotion.entranceCurve,
      builder: (BuildContext context, double progress, Widget? child) {
        return Opacity(
          opacity: progress,
          child: Transform.translate(
            offset: Offset(
              0,
              reduceMotion ? 0 : NeoMotion.microOffsetY * (1 - progress),
            ),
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
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    if (message.attachments.isNotEmpty) ...<Widget>[
                      _BubbleAttachmentList(
                        attachments: message.attachments,
                        isDark: isDark,
                      ),
                      if (message.content.trim().isNotEmpty)
                        const SizedBox(height: 8),
                    ],
                    if (message.content.trim().isNotEmpty)
                      SelectableText(
                        message.content,
                        style: textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurface,
                          height: 1.4,
                        ),
                      ),
                  ],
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
                          child: message.isNotice
                              ? SelectableText(
                                  displayText,
                                  style: textTheme.bodyMedium?.copyWith(
                                    color: colorScheme.error,
                                    height: 1.45,
                                  ),
                                )
                              : NeoMarkdownText(
                                  data: displayText,
                                  baseStyle: textTheme.bodyMedium?.copyWith(
                                    color: colorScheme.onSurface,
                                    height: 1.48,
                                  ),
                                ),
                        ),
                      ),
                    ],
                  ),
                  if (!message.isNotice &&
                      !isStreaming &&
                      (onCopy != null || onSpeak != null || onRegenerate != null))
                    Padding(
                      padding: const EdgeInsets.only(left: 42, top: 4),
                      child: Wrap(
                        spacing: 4,
                        runSpacing: 2,
                        children: <Widget>[
                          if (onCopy != null)
                            _BubbleActionIcon(
                              icon: Icons.copy_rounded,
                              tooltip: 'Copy response',
                              onPressed: onCopy!,
                            ),
                          if (onSpeak != null)
                            _BubbleActionIcon(
                              icon: Icons.volume_up_outlined,
                              tooltip: 'Read aloud',
                              onPressed: onSpeak!,
                            ),
                          if (onRegenerate != null)
                            _BubbleActionIcon(
                              icon: Icons.refresh_rounded,
                              tooltip: 'Regenerate response',
                              onPressed: onRegenerate!,
                            ),
                        ],
                      ),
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
                  if (message.contactDisambiguation != null)
                    Padding(
                      padding: const EdgeInsets.only(left: 42),
                      child: ContactDisambiguationCard(
                        selection: message.contactDisambiguation!,
                        selectedContactName: message.selectedContactName,
                        isCancelled: message.disambiguationCancelled,
                        onSelectContact: onSelectContact,
                        onCancel: onCancelContactSelection,
                      ),
                    ),
                  if (message.action != null &&
                      message.contactDisambiguation == null)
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

class _BubbleActionIcon extends StatelessWidget {
  const _BubbleActionIcon({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    return IconButton(
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
      padding: const EdgeInsets.all(6),
      icon: Icon(
        icon,
        size: 16.5,
        color: colorScheme.onSurfaceVariant,
      ),
      onPressed: onPressed,
    );
  }
}

class _BubbleAttachmentList extends StatelessWidget {
  const _BubbleAttachmentList({
    required this.attachments,
    required this.isDark,
  });

  final List<ChatAttachment> attachments;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final Color accent = isDark ? NeoColors.accentAmber : colorScheme.primary;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: attachments.map((ChatAttachment item) {
        if (item.isImage && item.bytes != null) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: 220,
                  maxHeight: 160,
                ),
                child: Image.memory(
                  item.bytes!,
                  fit: BoxFit.cover,
                ),
              ),
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: isDark
                  ? NeoColors.darkSurfaceContainer
                  : colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: accent.withValues(alpha: 0.45),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  item.isImage ? '🖼️' : '📄',
                  style: const TextStyle(fontSize: 13),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    item.formattedSize.isEmpty
                        ? item.name
                        : '${item.name} (${item.formattedSize})',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.labelMedium?.copyWith(
                      color: colorScheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }
}
