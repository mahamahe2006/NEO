import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/neo_constants.dart';
import '../../core/router/neo_router.dart';
import '../../core/theme/neo_spacing.dart';
import '../../models/conversation.dart';
import '../../shared/models/neo_models.dart';
import '../../shared/providers/neo_providers.dart';
import '../../shared/widgets/neo_creature.dart';
import '../../shared/widgets/neo_empty_state.dart';
import '../../widgets/interactive_choice_card.dart';
import '../../widgets/typing_indicator.dart';
import '../smart_widgets/smart_widget_renderer.dart';

/// Full-featured AI Conversation screen supporting streaming, stop-generation,
/// read-aloud toggle, Tamil/English/Tanglish switching, and smart widgets.
class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key});

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final TextEditingController _textController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _send() {
    final String text = _textController.text.trim();
    if (text.isEmpty || ref.read(chatProvider).isGenerating) {
      return;
    }
    _textController.clear();
    ref.read(chatProvider.notifier).submitMessage(text);
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _copy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Copied to clipboard'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  void _regenerate() {
    ref.read(chatProvider.notifier).regenerateLastResponse();
    _scrollToBottom();
  }

  @override
  Widget build(BuildContext context) {
    final ChatState chat = ref.watch(chatProvider);
    final NeoLanguage language = ref.watch(languageProvider);
    final NeoConversationThread? thread = chat.activeThread;
    final List<NeoChatMessage> messages =
        thread?.messages ?? const <NeoChatMessage>[];
    final ColorScheme colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(
          children: <Widget>[
            NeoCreature(
              size: 32,
              mood: chat.isGenerating
                  ? CreatureMood.processing
                  : CreatureMood.idle,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    thread?.title ?? 'NEO Conversation',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Text(
                    language.label,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: <Widget>[
          PopupMenuButton<NeoLanguage>(
            tooltip: 'Switch language',
            initialValue: language,
            onSelected: (NeoLanguage next) {
              ref.read(languageProvider.notifier).setLanguage(next);
            },
            itemBuilder: (BuildContext context) {
              return NeoLanguage.values.map((NeoLanguage lang) {
                return PopupMenuItem<NeoLanguage>(
                  value: lang,
                  child: Text(lang.label),
                );
              }).toList();
            },
            icon: const Icon(Icons.translate_rounded),
          ),
          IconButton(
            tooltip: 'New conversation',
            onPressed: () {
              ref.read(chatProvider.notifier).startNewConversation();
            },
            icon: const Icon(Icons.add_comment_outlined),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          const Divider(height: 1),
          Expanded(
            child: messages.isEmpty
                ? _buildEmpty(context)
                : ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                    itemCount: messages.length,
                    itemBuilder: (BuildContext context, int index) {
                      final NeoChatMessage msg = messages[index];
                      return _ChatMessageTile(
                        message: msg,
                        onCopy: () => _copy(msg.content),
                        onRegenerate: msg.role != MessageRole.user
                            ? _regenerate
                            : null,
                        onToggleReadAloud: msg.role != MessageRole.user
                            ? () => ref
                                .read(chatProvider.notifier)
                                .toggleReadAloud(msg.id)
                            : null,
                        onChoiceSelected: (ChoiceOption option) {
                          ref
                              .read(chatProvider.notifier)
                              .selectChoiceOption(msg.id, option);
                          _scrollToBottom();
                        },
                        onConnectTap: () => context.go(NeoRoutes.automations),
                      );
                    },
                  ),
          ),
          if (chat.isGenerating)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: FilledButton.tonalIcon(
                onPressed: () => ref.read(chatProvider.notifier).stopGeneration(),
                icon: const Icon(Icons.stop_rounded, size: 18),
                label: const Text('Stop generating'),
              ),
            ),
          _buildComposer(colorScheme, chat.isGenerating),
        ],
      ),
    );
  }

  Widget _buildEmpty(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: NeoSpacing.pagePadding,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const NeoCreature(size: 74, mood: CreatureMood.idle),
              const SizedBox(height: 14),
              const NeoEmptyState(
                icon: Icons.chat_bubble_outline_rounded,
                title: 'Start a conversation with NEO',
                description:
                    'Ask in English, Tamil, or Tamil-English. Try weather, calendar, search, or health prompts to preview Smart Widgets.',
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: NeoConstants.suggestedPrompts.map((item) {
                  return ActionChip(
                    label: Text(item.title),
                    onPressed: () {
                      ref
                          .read(languageProvider.notifier)
                          .setLanguage(item.language);
                      ref.read(chatProvider.notifier).submitMessage(item.prompt);
                    },
                  );
                }).toList(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildComposer(ColorScheme colorScheme, bool isGenerating) {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
        decoration: BoxDecoration(
          color: colorScheme.surface,
          border: Border(
            top: BorderSide(color: colorScheme.outlineVariant),
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: <Widget>[
            IconButton(
              tooltip: 'Voice input',
              onPressed: () => context.push(NeoRoutes.voice),
              icon: const Icon(Icons.mic_none_rounded),
            ),
            Expanded(
              child: TextField(
                controller: _textController,
                minLines: 1,
                maxLines: 4,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _send(),
                decoration: const InputDecoration(
                  hintText: 'Message NEO...',
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                ),
              ),
            ),
            const SizedBox(width: 8),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: _textController,
              builder: (
                BuildContext context,
                TextEditingValue value,
                Widget? child,
              ) {
                final bool canSend =
                    value.text.trim().isNotEmpty && !isGenerating;
                return IconButton.filled(
                  tooltip: 'Send message',
                  onPressed: canSend ? _send : null,
                  icon: const Icon(Icons.arrow_upward_rounded),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _ChatMessageTile extends StatelessWidget {
  const _ChatMessageTile({
    required this.message,
    required this.onCopy,
    this.onRegenerate,
    this.onToggleReadAloud,
    this.onChoiceSelected,
    this.onConnectTap,
  });

  final NeoChatMessage message;
  final VoidCallback onCopy;
  final VoidCallback? onRegenerate;
  final VoidCallback? onToggleReadAloud;
  final ValueChanged<ChoiceOption>? onChoiceSelected;
  final VoidCallback? onConnectTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final bool isUser = message.role == MessageRole.user;
    final bool isError = message.role == MessageRole.systemNotice;

    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.86,
        ),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 6),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
          decoration: BoxDecoration(
            color: isUser
                ? colorScheme.primary.withValues(alpha: 0.14)
                : isError
                    ? colorScheme.errorContainer.withValues(alpha: 0.25)
                    : colorScheme.surface,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(18),
              topRight: const Radius.circular(18),
              bottomLeft: Radius.circular(isUser ? 18 : 6),
              bottomRight: Radius.circular(isUser ? 6 : 18),
            ),
            border: Border.all(
              color: isUser
                  ? colorScheme.primary.withValues(alpha: 0.35)
                  : isError
                      ? colorScheme.error.withValues(alpha: 0.45)
                      : colorScheme.outlineVariant,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              if (!isUser && message.sourceLabel != null) ...<Widget>[
                Text(
                  message.sourceLabel!,
                  style: textTheme.labelMedium?.copyWith(
                    color: isError ? colorScheme.error : colorScheme.primary,
                  ),
                ),
                const SizedBox(height: 6),
              ],
              if (message.isStreaming && message.content.isEmpty)
                const TypingIndicator(label: 'NEO is responding...')
              else
                Text(message.content, style: textTheme.bodyLarge),
              if (message.smartWidget != null) ...<Widget>[
                const SizedBox(height: 10),
                SmartWidgetRenderer(
                  data: message.smartWidget!,
                  onConnectTap: onConnectTap,
                ),
              ],
              if (message.choiceCard != null && onChoiceSelected != null)
                InteractiveChoiceCard(
                  card: message.choiceCard!,
                  onSelect: onChoiceSelected!,
                ),
              if (!message.isStreaming) ...<Widget>[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 12,
                  children: <Widget>[
                    _ActionIconLabel(
                      icon: Icons.copy_rounded,
                      label: 'Copy',
                      onTap: onCopy,
                    ),
                    if (!isUser && onRegenerate != null)
                      _ActionIconLabel(
                        icon: Icons.refresh_rounded,
                        label: 'Regenerate',
                        onTap: onRegenerate!,
                      ),
                    if (!isUser && onToggleReadAloud != null)
                      _ActionIconLabel(
                        icon: message.isSpeaking
                            ? Icons.stop_circle_outlined
                            : Icons.volume_up_outlined,
                        label: message.isSpeaking ? 'Stop audio' : 'Read aloud',
                        onTap: onToggleReadAloud!,
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ActionIconLabel extends StatelessWidget {
  const _ActionIconLabel({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 14, color: Theme.of(context).colorScheme.onSurfaceVariant),
            const SizedBox(width: 4),
            Text(label, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}
