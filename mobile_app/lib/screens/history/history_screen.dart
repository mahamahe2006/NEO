import 'package:flutter/material.dart';

import '../../models/conversation.dart';
import '../../providers/app_state_provider.dart';
import '../../widgets/empty_state_view.dart';

enum _ConversationMenuAction {
  open,
  rename,
  togglePin,
  delete,
}

/// Conversation History screen with live search, empty states, and action menus.
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({
    super.key,
    required this.controller,
  });

  final AppStateController controller;

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  late final TextEditingController _searchController;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _showRenameDialog(Conversation conversation) async {
    final TextEditingController renameController = TextEditingController(
      text: conversation.title,
    );
    final String? updated = await showDialog<String>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('Rename Conversation'),
          content: TextField(
            controller: renameController,
            autofocus: true,
            decoration: const InputDecoration(hintText: 'Conversation title'),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(context, renameController.text.trim()),
              child: const Text('Save'),
            ),
          ],
        );
      },
    );
    renameController.dispose();

    if (updated != null && updated.isNotEmpty) {
      widget.controller.renameConversation(conversation.id, updated);
    }
  }

  Future<void> _confirmDelete(Conversation conversation) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('Delete Conversation?'),
          content: Text(
            'Remove "${conversation.title}" from your local session history?',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );

    if (confirmed == true) {
      widget.controller.deleteConversation(conversation.id);
    }
  }

  String _formatTime(DateTime time) {
    final String hour = time.hour.toString().padLeft(2, '0');
    final String minute = time.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final List<Conversation> all = widget.controller.conversations;
    final String normalized = _query.trim().toLowerCase();
    final List<Conversation> filtered = normalized.isEmpty
        ? all
        : all.where((Conversation c) {
            final bool titleMatch = c.title.toLowerCase().contains(normalized);
            final bool bodyMatch = c.messages.any(
              (ChatMessage m) => m.content.toLowerCase().contains(normalized),
            );
            return titleMatch || bodyMatch;
          }).toList();

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                Text(
                  'History',
                  style: textTheme.headlineSmall?.copyWith(
                    color: colorScheme.onSurface,
                  ),
                ),
                if (all.isNotEmpty)
                  TextButton.icon(
                    onPressed: widget.controller.clearAllConversations,
                    icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                    label: const Text('Clear'),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _searchController,
              onChanged: (String value) {
                setState(() {
                  _query = value;
                });
              },
              decoration: InputDecoration(
                hintText: 'Search conversations...',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        onPressed: () {
                          _searchController.clear();
                          setState(() {
                            _query = '';
                          });
                        },
                        icon: const Icon(Icons.close_rounded),
                      ),
              ),
            ),
            const SizedBox(height: 16),
            Expanded(
              child: filtered.isEmpty
                  ? Center(
                      child: all.isEmpty
                          ? EmptyStateView(
                              icon: Icons.history_rounded,
                              title: 'No conversation history yet',
                              description:
                                  'Conversations you start in this session will appear here. Database sync will connect in a later phase.',
                              actionLabel: 'Start New Chat',
                              onAction: () => widget.controller.startNewChat(),
                            )
                          : const EmptyStateView(
                              icon: Icons.search_off_rounded,
                              title: 'No matching conversations',
                              description:
                                  'Try a different search keyword or clear the filter.',
                            ),
                    )
                  : ListView.separated(
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (BuildContext context, int index) {
                        final Conversation item = filtered[index];
                        return Card(
                          clipBehavior: Clip.antiAlias,
                          child: ListTile(
                            onTap: () =>
                                widget.controller.openConversation(item.id),
                            leading: CircleAvatar(
                              backgroundColor: colorScheme.primary.withValues(
                                alpha: 0.14,
                              ),
                              child: Icon(
                                item.isPinned
                                    ? Icons.push_pin_rounded
                                    : Icons.chat_bubble_outline_rounded,
                                color: colorScheme.primary,
                                size: 19,
                              ),
                            ),
                            title: Text(
                              item.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              '${item.messages.length} message(s) • ${_formatTime(item.updatedAt)}',
                            ),
                            trailing: PopupMenuButton<_ConversationMenuAction>(
                              onSelected: (_ConversationMenuAction action) {
                                switch (action) {
                                  case _ConversationMenuAction.open:
                                    widget.controller.openConversation(item.id);
                                  case _ConversationMenuAction.rename:
                                    _showRenameDialog(item);
                                  case _ConversationMenuAction.togglePin:
                                    widget.controller
                                        .togglePinConversation(item.id);
                                  case _ConversationMenuAction.delete:
                                    _confirmDelete(item);
                                }
                              },
                              itemBuilder: (BuildContext context) =>
                                  <PopupMenuEntry<_ConversationMenuAction>>[
                                const PopupMenuItem<_ConversationMenuAction>(
                                  value: _ConversationMenuAction.open,
                                  child: Text('Open'),
                                ),
                                const PopupMenuItem<_ConversationMenuAction>(
                                  value: _ConversationMenuAction.rename,
                                  child: Text('Rename'),
                                ),
                                PopupMenuItem<_ConversationMenuAction>(
                                  value: _ConversationMenuAction.togglePin,
                                  child: Text(item.isPinned ? 'Unpin' : 'Pin'),
                                ),
                                const PopupMenuItem<_ConversationMenuAction>(
                                  value: _ConversationMenuAction.delete,
                                  child: Text('Delete'),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
