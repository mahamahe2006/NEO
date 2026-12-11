import 'package:flutter/material.dart';

import '../../../core/theme/neo_colors.dart';

/// Highlighted "New Chat" primary sidebar button with subtle press feedback.
class NewChatButton extends StatefulWidget {
  const NewChatButton({
    super.key,
    required this.selected,
    required this.onTap,
  });

  final bool selected;
  final VoidCallback onTap;

  @override
  State<NewChatButton> createState() => _NewChatButtonState();
}

class _NewChatButtonState extends State<NewChatButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final Color accentText = NeoColors.accentTextFor(context);

    return AnimatedScale(
      scale: _pressed ? 0.97 : 1.0,
      duration: const Duration(milliseconds: 110),
      child: Material(
        color: widget.selected
            ? colorScheme.primary.withValues(alpha: 0.16)
            : colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: widget.onTap,
          onHighlightChanged: (bool down) => setState(() => _pressed = down),
          borderRadius: BorderRadius.circular(14),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: widget.selected
                    ? accentText.withValues(alpha: 0.6)
                    : colorScheme.outlineVariant.withValues(alpha: 0.55),
              ),
            ),
            child: Row(
              children: <Widget>[
                Icon(
                  Icons.edit_note_rounded,
                  size: 20,
                  color: widget.selected ? accentText : colorScheme.onSurface,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'New Chat',
                    style: textTheme.labelLarge?.copyWith(
                      color:
                          widget.selected ? accentText : colorScheme.onSurface,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Icon(
                  Icons.add_rounded,
                  size: 18,
                  color: widget.selected
                      ? accentText
                      : colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
