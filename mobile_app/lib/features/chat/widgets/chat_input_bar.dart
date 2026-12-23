import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/neo_colors.dart';
import '../../../shared/widgets/neo_motion.dart';
import '../models/chat_models.dart';

/// Sleek Obsidian-and-Amber multi-line chat composer with `+` sheet trigger,
/// removable attachment preview strip, and AnimatedSwitcher Mic / Send / Stop button.
class ChatInputBar extends StatefulWidget {
  const ChatInputBar({
    super.key,
    required this.controller,
    required this.isSending,
    this.focusNode,
    this.isListening = false,
    this.attachments = const <ChatAttachment>[],
    this.onRemoveAttachment,
    this.onAddPressed,
    required this.onSend,
    required this.onVoicePressed,
    this.onStop,
  });

  final TextEditingController controller;
  final FocusNode? focusNode;
  final bool isSending;
  final bool isListening;
  final List<ChatAttachment> attachments;
  final ValueChanged<String>? onRemoveAttachment;
  final VoidCallback? onAddPressed;
  final VoidCallback onSend;
  final VoidCallback onVoicePressed;
  final VoidCallback? onStop;

  @override
  State<ChatInputBar> createState() => _ChatInputBarState();
}

class _ChatInputBarState extends State<ChatInputBar> {
  final ScrollController _attachmentsScrollController = ScrollController();
  FocusNode? _ownedFocusNode;
  bool _hasText = false;
  bool _hasFocus = false;

  FocusNode get _effectiveFocusNode => widget.focusNode ?? _ownedFocusNode!;

  @override
  void initState() {
    super.initState();
    if (widget.focusNode == null) {
      _ownedFocusNode = FocusNode();
    }
    _hasText = widget.controller.text.trim().isNotEmpty;
    _hasFocus = _effectiveFocusNode.hasFocus;
    _effectiveFocusNode.onKeyEvent = _handleInputKeyEvent;
    widget.controller.addListener(_onTextChanged);
    _effectiveFocusNode.addListener(_onFocusChanged);
  }

  @override
  void didUpdateWidget(covariant ChatInputBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onTextChanged);
      widget.controller.addListener(_onTextChanged);
      _hasText = widget.controller.text.trim().isNotEmpty;
    }
    if (oldWidget.focusNode != widget.focusNode) {
      final FocusNode? oldNode = oldWidget.focusNode ?? _ownedFocusNode;
      if (oldNode != null) {
        if (oldNode.onKeyEvent == _handleInputKeyEvent) {
          oldNode.onKeyEvent = null;
        }
        oldNode.removeListener(_onFocusChanged);
      }
      if (widget.focusNode != null) {
        _ownedFocusNode?.dispose();
        _ownedFocusNode = null;
      } else {
        _ownedFocusNode ??= FocusNode();
      }
      _effectiveFocusNode.onKeyEvent = _handleInputKeyEvent;
      _effectiveFocusNode.addListener(_onFocusChanged);
      _hasFocus = _effectiveFocusNode.hasFocus;
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onTextChanged);
    if (_effectiveFocusNode.onKeyEvent == _handleInputKeyEvent) {
      _effectiveFocusNode.onKeyEvent = null;
    }
    _effectiveFocusNode.removeListener(_onFocusChanged);
    _ownedFocusNode?.dispose();
    _attachmentsScrollController.dispose();
    super.dispose();
  }

  void _focusComposerInput() {
    if (!mounted || widget.isSending) return;
    if (_effectiveFocusNode.canRequestFocus &&
        _effectiveFocusNode.context != null &&
        !_effectiveFocusNode.hasFocus) {
      _effectiveFocusNode.requestFocus();
    }
  }

  void _onTextChanged() {
    final bool nextHasText = widget.controller.text.trim().isNotEmpty;
    if (nextHasText != _hasText && mounted) {
      setState(() => _hasText = nextHasText);
    }
  }

  void _onFocusChanged() {
    final bool nextFocus = _effectiveFocusNode.hasFocus;
    if (nextFocus != _hasFocus && mounted) {
      setState(() => _hasFocus = nextFocus);
    }
  }

  void _triggerSubmitIfReady() {
    final bool canSend =
        widget.controller.text.trim().isNotEmpty ||
        widget.attachments.isNotEmpty;
    if (!widget.isSending && canSend) {
      HapticFeedback.lightImpact();
      widget.onSend();
    }
  }

  KeyEventResult _handleInputKeyEvent(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent &&
        (event.logicalKey == LogicalKeyboardKey.enter ||
            event.logicalKey == LogicalKeyboardKey.numpadEnter)) {
      if (HardwareKeyboard.instance.isShiftPressed ||
          HardwareKeyboard.instance.isControlPressed) {
        return KeyEventResult.ignored;
      }
      _triggerSubmitIfReady();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color accent = isDark ? NeoColors.accentAmber : colorScheme.primary;
    final bool canSend = _hasText || widget.attachments.isNotEmpty;

    final Color composerBg = isDark
        ? NeoColors.darkSurfaceLow
        : colorScheme.surface;
    final Color borderColor = widget.isListening
        ? accent.withValues(alpha: 0.9)
        : (_hasFocus
            ? accent.withValues(alpha: 0.72)
            : colorScheme.outlineVariant.withValues(alpha: 0.72));

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            // Attachment Preview Strip directly above the composer
            AnimatedSize(
              duration: NeoMotion.effectiveDuration(
                context,
                NeoMotion.stateChange,
              ),
              curve: NeoMotion.entranceCurve,
              child: widget.attachments.isEmpty
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: SingleChildScrollView(
                        controller: _attachmentsScrollController,
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: widget.attachments
                              .map(
                                (ChatAttachment item) => Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: _AttachmentPreviewChip(
                                    attachment: item,
                                    onRemove: widget.onRemoveAttachment == null
                                        ? null
                                        : () =>
                                            widget.onRemoveAttachment!(item.id),
                                  ),
                                ),
                              )
                              .toList(),
                        ),
                      ),
                    ),
            ),

            // Multi-line Obsidian & Amber Composer Box
            AnimatedContainer(
              duration: NeoMotion.effectiveDuration(
                context,
                NeoMotion.stateChange,
              ),
              curve: NeoMotion.entranceCurve,
              padding: const EdgeInsets.fromLTRB(6, 5, 6, 5),
              decoration: BoxDecoration(
                color: composerBg,
                borderRadius: BorderRadius.circular(26),
                border: Border.all(
                  color: borderColor,
                  width: _hasFocus || widget.isListening ? 1.3 : 1.0,
                ),
                boxShadow: _hasFocus && isDark
                    ? <BoxShadow>[
                        BoxShadow(
                          color: accent.withValues(alpha: 0.10),
                          blurRadius: 16,
                          offset: const Offset(0, 4),
                        ),
                      ]
                    : null,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  // Left '+' Menu Button
                  Tooltip(
                    message: 'Add attachments or model settings',
                    child: Material(
                      color: isDark
                          ? NeoColors.darkSurfaceContainer
                          : colorScheme.surfaceContainerLow,
                      shape: const CircleBorder(),
                      child: InkWell(
                        onTap: widget.isSending || widget.onAddPressed == null
                            ? null
                            : () {
                                HapticFeedback.lightImpact();
                                widget.onAddPressed!();
                              },
                        customBorder: const CircleBorder(),
                        child: SizedBox(
                          width: 40,
                          height: 40,
                          child: Icon(
                            Icons.add_rounded,
                            size: 22,
                            color: widget.isSending
                                ? colorScheme.onSurfaceVariant
                                    .withValues(alpha: 0.45)
                                : accent,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),

                  // Multi-line Center Input Field (vertically centered with buttons; Enter submits)
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onTap: _focusComposerInput,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 42),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: TextField(
                            controller: widget.controller,
                            focusNode: _effectiveFocusNode,
                            readOnly: widget.isSending,
                            minLines: 1,
                            maxLines: 5,
                            keyboardType: TextInputType.multiline,
                            textInputAction: TextInputAction.send,
                            textAlignVertical: TextAlignVertical.center,
                            onSubmitted: (_) => _triggerSubmitIfReady(),
                            style: textTheme.bodyMedium?.copyWith(
                              color: colorScheme.onSurface,
                              height: 1.4,
                            ),
                            decoration: InputDecoration(
                              hintText: widget.isListening
                                  ? 'Listening...'
                                  : 'Ask NEO AI anything...',
                              hintStyle: textTheme.bodyMedium?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                              filled: false,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 9,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),

                  // Right Controls: Stop while generating, otherwise constant Voice button + Send (Up-Arrow)
                  if (widget.isSending)
                    _ComposerActionCircle(
                      key: const ValueKey<String>('stop'),
                      tooltip: 'Stop generating',
                      backgroundColor: isDark
                          ? NeoColors.darkSurfaceHigh
                          : colorScheme.surfaceContainerHigh,
                      borderColor: accent.withValues(alpha: 0.75),
                      iconColor: accent,
                      icon: Icons.stop_rounded,
                      onTap: () {
                        HapticFeedback.lightImpact();
                        widget.onStop?.call();
                      },
                    )
                  else ...<Widget>[
                    _ComposerActionCircle(
                      key: ValueKey<String>(
                        widget.isListening ? 'mic-live' : 'mic',
                      ),
                      tooltip: widget.isListening
                          ? 'Stop voice input'
                          : 'Voice input',
                      backgroundColor: widget.isListening
                          ? colorScheme.error
                          : (canSend
                              ? (isDark
                                  ? NeoColors.darkSurfaceContainer
                                  : colorScheme.surfaceContainerLow)
                              : accent),
                      iconColor: widget.isListening
                          ? colorScheme.onError
                          : (canSend ? accent : colorScheme.onPrimary),
                      borderColor: !widget.isListening && canSend
                          ? colorScheme.outlineVariant.withValues(alpha: 0.55)
                          : null,
                      glowColor: canSend && !widget.isListening
                          ? null
                          : (widget.isListening ? colorScheme.error : accent)
                              .withValues(alpha: 0.38),
                      icon: widget.isListening
                          ? Icons.graphic_eq_rounded
                          : Icons.mic_rounded,
                      onTap: () {
                        HapticFeedback.lightImpact();
                        widget.onVoicePressed();
                      },
                    ),
                    if (canSend)
                      Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: TweenAnimationBuilder<double>(
                          key: const ValueKey<String>('send_pop'),
                          tween: Tween<double>(
                            begin: MediaQuery.disableAnimationsOf(context)
                                ? 1.0
                                : 0.84,
                            end: 1.0,
                          ),
                          duration: NeoMotion.effectiveDuration(
                            context,
                            NeoMotion.tapFeedback,
                          ),
                          curve: NeoMotion.entranceCurve,
                          builder: (BuildContext context, double scale, Widget? child) {
                            return Transform.scale(scale: scale, child: child);
                          },
                          child: _ComposerActionCircle(
                            key: const ValueKey<String>('send'),
                            tooltip: 'Send message',
                            backgroundColor: accent,
                            iconColor: colorScheme.onPrimary,
                            glowColor: accent.withValues(alpha: 0.30),
                            icon: Icons.arrow_upward_rounded,
                            onTap: () {
                              HapticFeedback.lightImpact();
                              widget.onSend();
                            },
                          ),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ComposerActionCircle extends StatelessWidget {
  const _ComposerActionCircle({
    super.key,
    required this.tooltip,
    required this.backgroundColor,
    required this.iconColor,
    required this.icon,
    required this.onTap,
    this.borderColor,
    this.glowColor,
  });

  final String tooltip;
  final Color backgroundColor;
  final Color iconColor;
  final IconData icon;
  final VoidCallback onTap;
  final Color? borderColor;
  final Color? glowColor;

  @override
  Widget build(BuildContext context) {
    return NeoTactileScale(
      pressedScale: NeoMotion.iconTapScale,
      child: Tooltip(
        message: tooltip,
        child: Container(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            boxShadow: glowColor == null
                ? null
                : <BoxShadow>[
                    BoxShadow(
                      color: glowColor!,
                      blurRadius: 12,
                      spreadRadius: 0.5,
                    ),
                  ],
          ),
          child: Material(
            color: backgroundColor,
            shape: CircleBorder(
              side: borderColor != null
                  ? BorderSide(color: borderColor!, width: 1.2)
                  : BorderSide.none,
            ),
            child: InkWell(
              onTap: onTap,
              customBorder: const CircleBorder(),
              child: SizedBox(
                width: 42,
                height: 42,
                child: Icon(
                  icon,
                  size: 20,
                  color: iconColor,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AttachmentPreviewChip extends StatelessWidget {
  const _AttachmentPreviewChip({
    required this.attachment,
    this.onRemove,
  });

  final ChatAttachment attachment;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color accent = isDark ? NeoColors.accentAmber : colorScheme.primary;

    return Container(
      constraints: const BoxConstraints(maxWidth: 220),
      padding: EdgeInsets.fromLTRB(
        attachment.isImage ? 4 : 10,
        4,
        4,
        4,
      ),
      decoration: BoxDecoration(
        color: isDark
            ? NeoColors.darkSurfaceContainer
            : colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: accent.withValues(alpha: 0.45),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (attachment.isImage && attachment.bytes != null) ...<Widget>[
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.memory(
                attachment.bytes!,
                width: 34,
                height: 34,
                fit: BoxFit.cover,
              ),
            ),
            const SizedBox(width: 8),
          ] else ...<Widget>[
            Text(
              attachment.isImage ? '🖼️' : '📄',
              style: const TextStyle(fontSize: 15),
            ),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  attachment.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.labelMedium?.copyWith(
                    color: colorScheme.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (attachment.formattedSize.isNotEmpty)
                  Text(
                    attachment.formattedSize,
                    style: textTheme.labelSmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      fontSize: 10.5,
                    ),
                  ),
              ],
            ),
          ),
          if (onRemove != null) ...<Widget>[
            const SizedBox(width: 4),
            InkWell(
              onTap: onRemove,
              customBorder: const CircleBorder(),
              child: Tooltip(
                message: 'Remove ${attachment.name}',
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(
                    Icons.close_rounded,
                    size: 16,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
