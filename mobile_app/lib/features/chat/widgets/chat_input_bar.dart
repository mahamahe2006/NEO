import 'package:flutter/material.dart';

/// Unified rounded message composer bar with text input, inline voice mic button,
/// and amber send button.
class ChatInputBar extends StatelessWidget {
  const ChatInputBar({
    super.key,
    required this.controller,
    required this.isSending,
    this.isListening = false,
    required this.onSend,
    required this.onVoicePressed,
  });

  final TextEditingController controller;
  final bool isSending;
  final bool isListening;
  final VoidCallback onSend;
  final VoidCallback onVoicePressed;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
          decoration: BoxDecoration(
            color: colorScheme.surface,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: isListening
                  ? colorScheme.primary.withValues(alpha: 0.85)
                  : colorScheme.outlineVariant.withValues(alpha: 0.7),
            ),
          ),
          child: Row(
            children: <Widget>[
              IconButton(
                tooltip: isListening ? 'Stop voice input' : 'Voice input',
                onPressed: isSending ? null : onVoicePressed,
                icon: Icon(
                  isListening ? Icons.stop_rounded : Icons.mic_none_rounded,
                  size: 22,
                  color: isListening
                      ? colorScheme.error
                      : colorScheme.onSurfaceVariant,
                ),
              ),
              Expanded(
                child: TextField(
                  controller: controller,
                  enabled: !isSending,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => onSend(),
                  style: textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurface,
                  ),
                  decoration: InputDecoration(
                    hintText: isListening ? 'Listening...' : 'Message NEO AI...',
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                  ),
                ),
              ),
              Material(
                color: isSending
                    ? colorScheme.primary.withValues(alpha: 0.5)
                    : colorScheme.primary,
                shape: const CircleBorder(),
                child: InkWell(
                  onTap: isSending ? null : onSend,
                  customBorder: const CircleBorder(),
                  child: Tooltip(
                    message: 'Send message',
                    child: SizedBox(
                      width: 42,
                      height: 42,
                      child: Icon(
                        Icons.arrow_upward_rounded,
                        size: 20,
                        color: colorScheme.onPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
