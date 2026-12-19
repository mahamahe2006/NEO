import 'package:flutter/material.dart';

import '../../../core/constants/neo_constants.dart';
import '../../../core/theme/neo_colors.dart';

/// Clean, human-friendly voice transcript card:
/// - Streams live recognized words while listening ("I'm listening...")
/// - Shows a simple tappable message preview ("I heard you say...") with a subtle
///   3-second "Sending in X seconds..." indicator, "Speak again", and "Send"
/// - Tapping the preview opens a lightweight inline editor with "Save" and "Cancel"
class VoiceTranscriptReviewCard extends StatelessWidget {
  const VoiceTranscriptReviewCard({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.isListening,
    required this.isPaused,
    required this.isReviewing,
    required this.isEditing,
    required this.isAutoSendActive,
    required this.autoSendAnimation,
    required this.hasText,
    required this.onStartEditing,
    required this.onSaveEditing,
    required this.onCancelEditing,
    required this.onSend,
    required this.onResumeSpeaking,
    required this.onRerecord,
    required this.onClear,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool isListening;
  final bool isPaused;
  final bool isReviewing;
  final bool isEditing;
  final bool isAutoSendActive;
  final Animation<double> autoSendAnimation;
  final bool hasText;
  final VoidCallback onStartEditing;
  final VoidCallback onSaveEditing;
  final VoidCallback onCancelEditing;
  final VoidCallback onSend;
  final VoidCallback onResumeSpeaking;
  final VoidCallback onRerecord;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final NeoSemanticColors colors = NeoColors.of(context);
    final TextTheme textTheme = Theme.of(context).textTheme;

    final String headerLabel = isListening
        ? 'Live transcript'
        : isEditing
            ? 'Edit what NEO AI heard'
            : isPaused
                ? 'Paused'
                : 'I heard you say...';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(NeoSpacing.lg),
      decoration: BoxDecoration(
        color: colors.surfaceLow,
        borderRadius: BorderRadius.circular(NeoRadii.lg),
        border: Border.all(
          color: (isListening || isEditing)
              ? colors.primary.withValues(alpha: NeoMetrics.borderAlphaDefault)
              : colors.divider,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                isListening
                    ? Icons.graphic_eq_rounded
                    : isEditing
                        ? Icons.edit_rounded
                        : Icons.chat_bubble_outline_rounded,
                size: 16,
                color: colors.primaryText,
              ),
              const SizedBox(width: NeoSpacing.sm),
              Expanded(
                child: Text(
                  headerLabel,
                  style: textTheme.labelMedium?.copyWith(
                    color: colors.primaryText,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (!isListening && !isEditing && hasText)
                Text(
                  'Tap text to edit',
                  style: textTheme.labelSmall?.copyWith(
                    color: colors.textTertiary,
                  ),
                ),
            ],
          ),
          const SizedBox(height: NeoSpacing.md),
          if (isListening)
            AnimatedBuilder(
              animation: controller,
              builder: (BuildContext context, _) {
                final String liveWords = controller.text.trim();
                return Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: NeoSpacing.md,
                    vertical: NeoSpacing.md,
                  ),
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(NeoRadii.md),
                  ),
                  child: Text(
                    liveWords.isEmpty ? 'Speak naturally...' : liveWords,
                    style: textTheme.bodyLarge?.copyWith(
                      color: liveWords.isEmpty
                          ? colors.textSecondary
                          : colors.textPrimary,
                      fontStyle: liveWords.isEmpty
                          ? FontStyle.italic
                          : FontStyle.normal,
                    ),
                  ),
                );
              },
            )
          else if (isEditing) ...<Widget>[
            TextFormField(
              key: const ValueKey<String>('voice_transcript_editor'),
              controller: controller,
              focusNode: focusNode,
              autofocus: true,
              minLines: 1,
              maxLines: 4,
              textInputAction: TextInputAction.send,
              onFieldSubmitted: (_) {
                if (controller.text.trim().isNotEmpty) {
                  onSend();
                }
              },
              style: textTheme.bodyLarge,
              decoration: InputDecoration(
                hintText: 'Type what you meant to say...',
                suffixIcon: hasText
                    ? IconButton(
                        tooltip: 'Clear text',
                        onPressed: onClear,
                        icon: Icon(
                          Icons.close_rounded,
                          size: 18,
                          color: colors.textSecondary,
                        ),
                      )
                    : null,
              ),
            ),
            const SizedBox(height: NeoSpacing.md),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: <Widget>[
                OutlinedButton(
                  onPressed: onCancelEditing,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 40),
                    padding: const EdgeInsets.symmetric(
                      horizontal: NeoSpacing.lg,
                      vertical: NeoSpacing.sm,
                    ),
                  ),
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: NeoSpacing.sm),
                FilledButton(
                  onPressed: hasText ? onSaveEditing : null,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 40),
                    padding: const EdgeInsets.symmetric(
                      horizontal: NeoSpacing.lg,
                      vertical: NeoSpacing.sm,
                    ),
                  ),
                  child: const Text('Save'),
                ),
              ],
            ),
          ] else ...<Widget>[
            Material(
              color: colors.surface,
              borderRadius: BorderRadius.circular(NeoRadii.md),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: const ValueKey<String>('voice_transcript_preview'),
                onTap: onStartEditing,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: NeoSpacing.md,
                    vertical: NeoSpacing.md,
                  ),
                  child: AnimatedBuilder(
                    animation: controller,
                    builder: (BuildContext context, _) {
                      final String previewText = controller.text.trim();
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              previewText,
                              style: textTheme.bodyLarge?.copyWith(
                                color: colors.textPrimary,
                              ),
                            ),
                          ),
                          const SizedBox(width: NeoSpacing.sm),
                          Icon(
                            Icons.edit_outlined,
                            size: 16,
                            color: colors.textTertiary,
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
            if (isAutoSendActive) ...<Widget>[
              const SizedBox(height: NeoSpacing.sm),
              AnimatedBuilder(
                animation: autoSendAnimation,
                builder: (BuildContext context, _) {
                  final int remainingSec =
                      (3 * (1.0 - autoSendAnimation.value)).ceil().clamp(1, 3);
                  final String unit =
                      remainingSec == 1 ? 'second' : 'seconds';
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(NeoRadii.pill),
                        child: LinearProgressIndicator(
                          value: (1.0 - autoSendAnimation.value).clamp(0.0, 1.0),
                          minHeight: 2.5,
                          backgroundColor: colors.divider,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            colors.primary,
                          ),
                        ),
                      ),
                      const SizedBox(height: NeoSpacing.xs),
                      Text(
                        'Sending in $remainingSec $unit...',
                        style: textTheme.labelSmall?.copyWith(
                          color: colors.textTertiary,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ],
            const SizedBox(height: NeoSpacing.md),
            Wrap(
              spacing: NeoSpacing.sm,
              runSpacing: NeoSpacing.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                if (isPaused)
                  OutlinedButton.icon(
                    onPressed: onResumeSpeaking,
                    icon: Icon(
                      Icons.mic_rounded,
                      size: 16,
                      color: colors.primaryText,
                    ),
                    label: Text(
                      'Resume',
                      style: TextStyle(color: colors.primaryText),
                    ),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 40),
                      padding: const EdgeInsets.symmetric(
                        horizontal: NeoSpacing.md,
                        vertical: NeoSpacing.sm,
                      ),
                    ),
                  ),
                OutlinedButton.icon(
                  onPressed: onRerecord,
                  icon: Icon(
                    Icons.mic_rounded,
                    size: 16,
                    color: colors.textSecondary,
                  ),
                  label: const Text('Speak again'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 40),
                    padding: const EdgeInsets.symmetric(
                      horizontal: NeoSpacing.md,
                      vertical: NeoSpacing.sm,
                    ),
                  ),
                ),
                FilledButton.icon(
                  onPressed: hasText ? onSend : null,
                  icon: const Icon(Icons.arrow_upward_rounded, size: 17),
                  label: const Text('Send'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 40),
                    padding: const EdgeInsets.symmetric(
                      horizontal: NeoSpacing.lg,
                      vertical: NeoSpacing.sm,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
