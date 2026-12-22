import 'package:flutter/material.dart';

import '../models/chat_models.dart';
import 'conversation_tile.dart';

/// Scrollable chronological list of conversations grouped into
/// Today, Yesterday, Previous 7 Days, and Older.
class ChatHistoryList extends StatefulWidget {
  const ChatHistoryList({
    super.key,
    required this.conversations,
    required this.activeConversationId,
    required this.isLoading,
    required this.searchQuery,
    required this.onSelectConversation,
    required this.onRenameConversation,
    required this.onDeleteConversation,
    this.errorMessage,
  });

  final List<ChatConversation> conversations;
  final int? activeConversationId;
  final bool isLoading;
  final String searchQuery;
  final ValueChanged<ChatConversation> onSelectConversation;
  final ValueChanged<ChatConversation> onRenameConversation;
  final ValueChanged<ChatConversation> onDeleteConversation;
  final String? errorMessage;

  @override
  State<ChatHistoryList> createState() => _ChatHistoryListState();
}

class _ChatHistoryListState extends State<ChatHistoryList> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final List<ChatConversation> conversations = widget.conversations;
    final int? activeConversationId = widget.activeConversationId;
    final bool isLoading = widget.isLoading;
    final String searchQuery = widget.searchQuery;
    final String? errorMessage = widget.errorMessage;

    if (isLoading && conversations.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(
              strokeWidth: 2.2,
              color: colorScheme.primary,
            ),
          ),
        ),
      );
    }

    if (conversations.isEmpty) {
      final bool searching = searchQuery.trim().isNotEmpty;
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                searching
                    ? Icons.search_off_rounded
                    : Icons.chat_bubble_outline_rounded,
                size: 28,
                color: colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
              ),
              const SizedBox(height: 10),
              Text(
                searching
                    ? 'No matching conversations'
                    : (errorMessage ?? 'No conversation history yet'),
                textAlign: TextAlign.center,
                style: textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              if (!searching && errorMessage == null) ...<Widget>[
                const SizedBox(height: 4),
                Text(
                  'Start a New Chat to save your first conversation.',
                  textAlign: TextAlign.center,
                  style: textTheme.labelMedium?.copyWith(
                    fontSize: 11.5,
                    color: colorScheme.onSurfaceVariant.withValues(alpha: 0.75),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    final Map<HistoryBucket, List<ChatConversation>> grouped =
        groupConversationsByBucket(conversations);

    final List<Widget> rows = <Widget>[];
    for (final HistoryBucket bucket in HistoryBucket.values) {
      final List<ChatConversation>? items = grouped[bucket];
      if (items == null || items.isEmpty) {
        continue;
      }

      rows.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 12, 10, 4),
          child: Text(
            bucket.label,
            style: textTheme.labelMedium?.copyWith(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.4,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );

      for (final ChatConversation conversation in items) {
        rows.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: ConversationTile(
              conversation: conversation,
              selected: conversation.id == activeConversationId,
              onTap: () => widget.onSelectConversation(conversation),
              onRename: () => widget.onRenameConversation(conversation),
              onDelete: () => widget.onDeleteConversation(conversation),
            ),
          ),
        );
      }
    }

    return ListView(
      controller: _scrollController,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      children: rows,
    );
  }
}
