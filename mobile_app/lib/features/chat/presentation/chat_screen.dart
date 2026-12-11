import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/neo_constants.dart';
import '../../../core/routes/app_routes.dart';
import '../../../services/api/chat_api_service.dart';
import '../../../shared/widgets/neo_brand_pill.dart';
import '../../../shared/widgets/neo_emblem_view.dart';
import '../../../shared/widgets/neo_scaffold_frame.dart';

class _ChatEntry {
  const _ChatEntry({
    required this.text,
    required this.isUser,
    this.isNotice = false,
  });

  final String text;
  final bool isUser;
  final bool isNotice;
}

/// Stitch AI Assistant Chat screen wired to the PHP `/api/chat` backend.
class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key});

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  final List<_ChatEntry> _messages = <_ChatEntry>[
    const _ChatEntry(
      text: 'Hi! How may I help you today?',
      isUser: false,
    ),
  ];

  bool _isSending = false;

  @override
  void dispose() {
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _sendMessage() async {
    final String text = _inputController.text.trim();
    if (text.isEmpty || _isSending) {
      return;
    }

    final List<Map<String, String>> history = _messages
        .where((_ChatEntry entry) => !entry.isNotice && entry.text.trim().isNotEmpty)
        .skip(_messages.length > 13 ? _messages.length - 13 : 0)
        .map((_ChatEntry entry) => <String, String>{
              'role': entry.isUser ? 'user' : 'assistant',
              'content': entry.text,
            })
        .toList();

    _inputController.clear();
    setState(() {
      _messages.add(_ChatEntry(text: text, isUser: true));
      _isSending = true;
    });
    _scrollToBottom();

    final ChatApiResponse reply = await ref
        .read(chatApiServiceProvider)
        .sendMessage(text, history: history);
    if (!mounted) {
      return;
    }

    setState(() {
      _isSending = false;
      _messages.add(
        _ChatEntry(
          text: reply.message,
          isUser: false,
          isNotice: !reply.success,
        ),
      );
    });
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

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;

    return NeoScaffoldFrame(
      padding: const EdgeInsets.symmetric(
        horizontal: NeoConstants.pageMargin,
        vertical: NeoConstants.gutterMd,
      ),
      child: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(bottom: NeoConstants.gutterMd),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                NeoCircleIconButton(
                  icon: Icons.arrow_back_rounded,
                  tooltip: 'Back to Voice Orb',
                  onPressed: () => context.go(AppRoutes.voiceOrb),
                ),
                Text(NeoConstants.appName, style: textTheme.titleMedium),
                NeoCircleIconButton(
                  icon: Icons.graphic_eq_rounded,
                  tooltip: 'Switch to voice mode',
                  iconColor: colorScheme.primary,
                  onPressed: () => context.go(AppRoutes.voiceOrb),
                ),
              ],
            ),
          ),
          Divider(
            height: 1,
            color: colorScheme.outlineVariant.withValues(alpha: 0.4),
          ),
          Expanded(
            child: ListView.builder(
              controller: _scrollController,
              padding: const EdgeInsets.symmetric(
                vertical: NeoConstants.gutterMd,
              ),
              itemCount: _messages.length + (_isSending ? 1 : 0),
              itemBuilder: (BuildContext context, int index) {
                if (index == _messages.length) {
                  return Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(
                      children: <Widget>[
                        const NeoEmblemView(size: 32, glowIntensity: 0.15),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: colorScheme.surface,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: colorScheme.outlineVariant
                                    .withValues(alpha: 0.4),
                              ),
                            ),
                            child: Text(
                              'Connecting to PHP backend...',
                              style: textTheme.bodySmall,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }

                final _ChatEntry entry = _messages[index];
                if (entry.isUser) {
                  return Align(
                    alignment: Alignment.centerRight,
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      constraints: const BoxConstraints(maxWidth: 280),
                      decoration: BoxDecoration(
                        color: colorScheme.surfaceContainerHigh,
                        borderRadius: const BorderRadius.only(
                          topLeft: Radius.circular(16),
                          topRight: Radius.circular(16),
                          bottomLeft: Radius.circular(16),
                          bottomRight: Radius.circular(4),
                        ),
                        border: Border.all(
                          color: colorScheme.primary.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Text(
                        entry.text,
                        style: textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurface,
                        ),
                      ),
                    ),
                  );
                }

                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: <Widget>[
                      const NeoEmblemView(size: 32, glowIntensity: 0.15),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.surface,
                            borderRadius: const BorderRadius.only(
                              topLeft: Radius.circular(16),
                              topRight: Radius.circular(16),
                              bottomRight: Radius.circular(16),
                              bottomLeft: Radius.circular(4),
                            ),
                            border: Border.all(
                              color: entry.isNotice
                                  ? colorScheme.error.withValues(alpha: 0.4)
                                  : colorScheme.outlineVariant
                                      .withValues(alpha: 0.4),
                            ),
                          ),
                          child: Text(
                            entry.text,
                            style: textTheme.bodySmall?.copyWith(
                              color: entry.isNotice
                                  ? colorScheme.error
                                  : colorScheme.onSurface,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: colorScheme.surface,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: colorScheme.outlineVariant.withValues(alpha: 0.5),
              ),
            ),
            child: Row(
              children: <Widget>[
                IconButton(
                  tooltip: 'Attach file',
                  onPressed: () {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'File uploads activate when backend storage is connected.',
                        ),
                      ),
                    );
                  },
                  icon: Icon(
                    Icons.attach_file_rounded,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                Expanded(
                  child: TextField(
                    controller: _inputController,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _sendMessage(),
                    style: textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurface,
                    ),
                    decoration: const InputDecoration(
                      hintText: 'Type your message...',
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: EdgeInsets.symmetric(horizontal: 6),
                    ),
                  ),
                ),
                Material(
                  color: colorScheme.primary,
                  shape: const CircleBorder(),
                  child: InkWell(
                    onTap: _isSending ? null : _sendMessage,
                    customBorder: const CircleBorder(),
                    child: Tooltip(
                      message: 'Send message',
                      child: SizedBox(
                        width: 44,
                        height: 44,
                        child: Icon(
                          Icons.send_rounded,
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
        ],
      ),
    );
  }
}
