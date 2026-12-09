import 'package:flutter/material.dart';

import '../core/theme/neo_spacing.dart';
import '../models/conversation.dart';

/// Interactive option card inside a chat reply.
class InteractiveChoiceCard extends StatelessWidget {
  const InteractiveChoiceCard({
    super.key,
    required this.card,
    required this.onSelect,
  });

  final InteractivePromptCard card;
  final ValueChanged<ChoiceOption> onSelect;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final bool hasSelection = card.selectedValue != null;

    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(NeoSpacing.radiusMd),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(card.question, style: textTheme.titleMedium),
          const SizedBox(height: 10),
          Row(
            children: List<Widget>.generate(card.options.length, (int index) {
              final ChoiceOption option = card.options[index];
              final bool isSelected = card.selectedValue == option.value;

              return Expanded(
                child: Padding(
                  padding: EdgeInsets.only(left: index == 0 ? 0 : 8),
                  child: InkWell(
                    onTap: hasSelection ? null : () => onSelect(option),
                    borderRadius: BorderRadius.circular(NeoSpacing.radiusMd),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? colorScheme.primary
                            : colorScheme.surface,
                        borderRadius:
                            BorderRadius.circular(NeoSpacing.radiusMd),
                        border: Border.all(
                          color: isSelected
                              ? colorScheme.primary
                              : colorScheme.outlineVariant,
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            option.icon,
                            size: 18,
                            color: isSelected
                                ? colorScheme.onPrimary
                                : colorScheme.primary,
                          ),
                          const SizedBox(height: 5),
                          Text(
                            option.label,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: isSelected
                                  ? colorScheme.onPrimary
                                  : colorScheme.onSurface,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }
}
