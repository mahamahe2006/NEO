import 'package:flutter/material.dart';

import '../../../core/theme/neo_colors.dart';
import '../../../shared/widgets/neo_emblem_view.dart';
import '../models/chat_models.dart';

/// Animated NEO AI user or assistant chat message bubble supporting Dark Obsidian
/// and Wabi Light themes.
class ChatMessageBubble extends StatelessWidget {
  const ChatMessageBubble({
    super.key,
    required this.message,
  });

  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final Color accentText = NeoColors.accentTextFor(context);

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
              child: Row(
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
                        message.content,
                        style: textTheme.bodyMedium?.copyWith(
                          color: message.isNotice
                              ? colorScheme.error
                              : colorScheme.onSurface,
                          height: 1.45,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}
