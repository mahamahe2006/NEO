import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/router/neo_router.dart';
import '../../core/theme/neo_spacing.dart';
import '../../shared/models/neo_models.dart';
import '../../shared/providers/neo_providers.dart';
import '../../shared/widgets/neo_confirm_dialog.dart';
import '../../shared/widgets/neo_empty_state.dart';

enum _HistoryAction { open, rename, togglePin, delete }

/// Conversation history & search screen with rename, pin, delete, and clear.
class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key});

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _rename(NeoConversationThread thread) async {
    final TextEditingController controller =
        TextEditingController(text: thread.title);
    final String? next = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: const Text('Rename Conversation'),
          content: TextField(
            controller: controller,
            autofocus: true,
            decoration: const InputDecoration(hintText: 'Conversation title'),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, controller.text.trim()),
              child: const Text('Save'),
            ),
          ],
        );
      },
    );
    controller.dispose();
    if (next != null && next.isNotEmpty) {
      ref.read(chatProvider.notifier).renameConversation(thread.id, next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ChatState chat = ref.watch(chatProvider);
    final List<NeoConversationThread> all = chat.sortedThreads;
    final String needle = _query.trim().toLowerCase();
    final List<NeoConversationThread> filtered = needle.isEmpty
        ? all
        : all.where((NeoConversationThread t) {
            return t.title.toLowerCase().contains(needle) ||
                t.messages.any(
                  (NeoChatMessage m) => m.content.toLowerCase().contains(needle),
                );
          }).toList();

    return SafeArea(
      child: Padding(
        padding: NeoSpacing.pagePadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                Text(
                  'History',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                Row(
                  children: <Widget>[
                    TextButton(
                      onPressed: () =>
                          context.push(NeoRoutes.automationHistory),
                      child: const Text('Tasks'),
                    ),
                    if (all.isNotEmpty)
                      TextButton(
                        onPressed: () async {
                          final bool confirmed = await showNeoConfirmDialog(
                            context,
                            title: 'Clear Session History?',
                            message:
                                'Delete all local conversations from this session?',
                            confirmLabel: 'Clear',
                            isDestructive: true,
                          );
                          if (confirmed) {
                            ref.read(chatProvider.notifier).clearAll();
                          }
                        },
                        child: const Text('Clear'),
                      ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _searchController,
              onChanged: (String v) => setState(() => _query = v),
              decoration: InputDecoration(
                hintText: 'Search conversations...',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _query = '');
                        },
                        icon: const Icon(Icons.close_rounded),
                      ),
              ),
            ),
            const SizedBox(height: 14),
            Expanded(
              child: filtered.isEmpty
                  ? Center(
                      child: all.isEmpty
                          ? NeoEmptyState(
                              icon: Icons.history_rounded,
                              title: 'No conversation history yet',
                              description:
                                  'Conversations created in this session appear here. PostgreSQL sync activates when the PHP backend connects.',
                              actionLabel: 'Start Conversation',
                              onAction: () {
                                ref
                                    .read(chatProvider.notifier)
                                    .startNewConversation();
                                context.push(NeoRoutes.chat);
                              },
                            )
                          : const NeoEmptyState(
                              icon: Icons.search_off_rounded,
                              title: 'No matching conversations',
                              description:
                                  'Try another keyword or clear the search filter.',
                            ),
                    )
                  : ListView.separated(
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (BuildContext context, int index) {
                        final NeoConversationThread item = filtered[index];
                        return Card(
                          child: ListTile(
                            onTap: () {
                              ref
                                  .read(chatProvider.notifier)
                                  .openConversation(item.id);
                              context.push(NeoRoutes.chat);
                            },
                            leading: Icon(
                              item.isPinned
                                  ? Icons.push_pin_rounded
                                  : Icons.chat_bubble_outline_rounded,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                            title: Text(
                              item.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              '${item.messages.length} message(s) • ${item.language.shortCode}',
                            ),
                            trailing: PopupMenuButton<_HistoryAction>(
                              onSelected: (_HistoryAction action) async {
                                switch (action) {
                                  case _HistoryAction.open:
                                    ref
                                        .read(chatProvider.notifier)
                                        .openConversation(item.id);
                                    context.push(NeoRoutes.chat);
                                  case _HistoryAction.rename:
                                    await _rename(item);
                                  case _HistoryAction.togglePin:
                                    ref
                                        .read(chatProvider.notifier)
                                        .togglePin(item.id);
                                  case _HistoryAction.delete:
                                    final bool ok = await showNeoConfirmDialog(
                                      context,
                                      title: 'Delete Conversation?',
                                      message: 'Remove "${item.title}"?',
                                      confirmLabel: 'Delete',
                                      isDestructive: true,
                                    );
                                    if (ok) {
                                      ref
                                          .read(chatProvider.notifier)
                                          .deleteConversation(item.id);
                                    }
                                }
                              },
                              itemBuilder: (BuildContext context) =>
                                  <PopupMenuEntry<_HistoryAction>>[
                                const PopupMenuItem<_HistoryAction>(
                                  value: _HistoryAction.open,
                                  child: Text('Open'),
                                ),
                                const PopupMenuItem<_HistoryAction>(
                                  value: _HistoryAction.rename,
                                  child: Text('Rename'),
                                ),
                                PopupMenuItem<_HistoryAction>(
                                  value: _HistoryAction.togglePin,
                                  child: Text(item.isPinned ? 'Unpin' : 'Pin'),
                                ),
                                const PopupMenuItem<_HistoryAction>(
                                  value: _HistoryAction.delete,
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
