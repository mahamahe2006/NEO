import 'package:flutter/material.dart';

import '../../../core/constants/neo_constants.dart';
import '../../../core/theme/neo_colors.dart';

/// Obsidian-and-Amber live speech transcript & post-utterance review card.
///
/// Streams live partial words while listening, then transitions into an editable
/// [TextFormField] with 3s auto-send progress bar, Pause/Resume speech
/// continuation, Edit focus lock, Re-record/Clear, and Send confirmation.
class VoiceTranscriptReviewCard extends StatelessWidget {
  const VoiceTranscriptReviewCard({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.isListening,
    required this.isPaused,
    required this.isReviewing,
    required this.autoSendEnabled,
    required this.isAutoSendActive,
    required this.autoSendAnimation,
    required this.hasText,
    required this.onToggleAutoSend,
    required this.onInteractToEdit,
    required this.onRequestEditFocus,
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
  final bool autoSendEnabled;
  final bool isAutoSendActive;
  final Animation<double> autoSendAnimation;
  final bool hasText;
  final ValueChanged<bool> onToggleAutoSend;
  final VoidCallback onInteractToEdit;
  final VoidCallback onRequestEditFocus;
  final VoidCallback onSend;
  final VoidCallback onResumeSpeaking;
  final VoidCallback onRerecord;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;
    final TextTheme textTheme = theme.textTheme;
    final Color accentText = NeoColors.accentTextFor(context);
    final bool isDark = theme.brightness == Brightness.dark;

    final String statusLabel = isListening
        ? 'Listening live...'
        : isPaused
            ? 'Paused — edit or resume'
            : 'Review & fix misheard words';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? NeoColors.darkSurfaceLow : colorScheme.surface,
        borderRadius: BorderRadius.circular(NeoConstants.radiusLg),
        border: Border.all(
          color: (isListening || isReviewing || isPaused)
              ? colorScheme.primary.withValues(alpha: 0.45)
              : colorScheme.outlineVariant.withValues(alpha: 0.55),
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
                    : isPaused
                        ? Icons.pause_circle_outline_rounded
                        : Icons.edit_note_rounded,
                size: 17,
                color: accentText,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  statusLabel,
                  style: textTheme.labelMedium?.copyWith(
                    color: accentText,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Tooltip(
                message: 'Auto-send after 3s when untouched',
                child: InkWell(
                  onTap: () => onToggleAutoSend(!autoSendEnabled),
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: autoSendEnabled
                          ? colorScheme.primary.withValues(alpha: 0.16)
                          : colorScheme.surfaceContainerHighest.withValues(
                              alpha: 0.5,
                            ),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: autoSendEnabled
                            ? colorScheme.primary.withValues(alpha: 0.6)
                            : colorScheme.outlineVariant.withValues(alpha: 0.5),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          autoSendEnabled
                              ? Icons.timer_rounded
                              : Icons.timer_off_outlined,
                          size: 13,
                          color: autoSendEnabled
                              ? accentText
                              : colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Auto 3s',
                          style: textTheme.labelSmall?.copyWith(
                            color: autoSendEnabled
                                ? accentText
                                : colorScheme.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (isListening)
            AnimatedBuilder(
              animation: controller,
              builder: (BuildContext context, _) {
                final String liveWords = controller.text.trim();
                return Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: isDark
                        ? NeoColors.darkSurfaceContainer
                        : NeoColors.lightSurfaceLow,
                    borderRadius: BorderRadius.circular(NeoConstants.radiusMd),
                    border: Border.all(
                      color: colorScheme.outlineVariant.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Text(
                    liveWords.isEmpty
                        ? 'Listening... speak naturally.'
                        : liveWords,
                    style: textTheme.bodyMedium?.copyWith(
                      color: liveWords.isEmpty
                          ? colorScheme.onSurfaceVariant
                          : colorScheme.onSurface,
                      fontStyle: liveWords.isEmpty
                          ? FontStyle.italic
                          : FontStyle.normal,
                    ),
                  ),
                );
              },
            )
          else ...<Widget>[
            TextFormField(
              key: const ValueKey<String>('voice_transcript_editor'),
              controller: controller,
              focusNode: focusNode,
              minLines: 1,
              maxLines: 4,
              textInputAction: TextInputAction.send,
              onTap: onInteractToEdit,
              onChanged: (_) => onInteractToEdit(),
              onFieldSubmitted: (_) {
                if (controller.text.trim().isNotEmpty) {
                  onSend();
                }
              },
              style: textTheme.bodyMedium,
              decoration: InputDecoration(
                hintText: 'Edit your voice command...',
                filled: true,
                fillColor: isDark
                    ? NeoColors.darkSurfaceContainer
                    : NeoColors.lightSurfaceLow,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(NeoConstants.radiusMd),
                  borderSide: BorderSide(
                    color: colorScheme.outlineVariant.withValues(alpha: 0.6),
                  ),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(NeoConstants.radiusMd),
                  borderSide: BorderSide(
                    color: colorScheme.outlineVariant.withValues(alpha: 0.6),
                  ),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(NeoConstants.radiusMd),
                  borderSide: BorderSide(
                    color: colorScheme.primary,
                    width: 1.4,
                  ),
                ),
                suffixIcon: hasText
                    ? IconButton(
                        tooltip: 'Clear transcript',
                        onPressed: onClear,
                        icon: Icon(
                          Icons.close_rounded,
                          size: 18,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      )
                    : null,
              ),
            ),
            if (isAutoSendActive) ...<Widget>[
              const SizedBox(height: 8),
              AnimatedBuilder(
                animation: autoSendAnimation,
                builder: (BuildContext context, _) {
                  final int remainingSec =
                      (3 * (1.0 - autoSendAnimation.value)).ceil().clamp(1, 3);
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          value: (1.0 - autoSendAnimation.value).clamp(0.0, 1.0),
                          minHeight: 4,
                          backgroundColor: colorScheme.outlineVariant
                              .withValues(alpha: 0.35),
                          valueColor: AlwaysStoppedAnimation<Color>(
                            colorScheme.primary,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Auto-sending in ${remainingSec}s — tap text to edit',
                        style: textTheme.labelSmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                OutlinedButton.icon(
                  onPressed: onRequestEditFocus,
                  icon: const Icon(Icons.edit_rounded, size: 16),
                  label: const Text('Edit'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: colorScheme.onSurface,
                    side: BorderSide(
                      color: colorScheme.outlineVariant.withValues(alpha: 0.7),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
                if (isPaused)
                  OutlinedButton.icon(
                    onPressed: onResumeSpeaking,
                    icon: Icon(Icons.mic_rounded, size: 16, color: accentText),
                    label: Text(
                      'Resume',
                      style: TextStyle(color: accentText),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(
                        color: colorScheme.primary.withValues(alpha: 0.65),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ),
                OutlinedButton.icon(
                  onPressed: onRerecord,
                  icon: const Icon(Icons.refresh_rounded, size: 16),
                  label: const Text('Re-record'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: colorScheme.onSurfaceVariant,
                    side: BorderSide(
                      color: colorScheme.outlineVariant.withValues(alpha: 0.7),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
                FilledButton.icon(
                  onPressed: hasText ? onSend : null,
                  icon: const Icon(Icons.arrow_upward_rounded, size: 17),
                  label: const Text('Send'),
                  style: FilledButton.styleFrom(
                    backgroundColor: colorScheme.primary,
                    foregroundColor: colorScheme.onPrimary,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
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
