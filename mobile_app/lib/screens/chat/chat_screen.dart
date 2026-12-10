import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/constants/app_constants.dart';
import '../../models/conversation.dart';
import '../../providers/app_state_provider.dart';
import '../../widgets/empty_state_view.dart';
import '../../widgets/message_bubble.dart';
import '../../widgets/neo_brand_badge.dart';
import '../../widgets/typing_indicator.dart';

/// Interactive Chat workspace supporting text input, attachments menu,
/// message bubbles, typing indicator, and honest offline status notices.
class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.controller,
  });

  final AppStateController controller;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  late final TextEditingController _textController;
  late final ScrollController _scrollController;
  String _lastAppliedDraft = '';

  @override
  void initState() {
    super.initState();
    _textController = TextEditingController();
    _scrollController = ScrollController();
    widget.controller.addListener(_syncDraftFromController);
    _syncDraftFromController();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_syncDraftFromController);
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _syncDraftFromController() {
    final String draft = widget.controller.draftPrompt;
    if (draft.isNotEmpty && draft != _lastAppliedDraft) {
      _lastAppliedDraft = draft;
      _textController.text = draft;
      _textController.selection = TextSelection.collapsed(
        offset: draft.length,
      );
      widget.controller.clearDraftPrompt();
    }
  }

  Future<void> _handleSend() async {
    final String text = _textController.text.trim();
    if (text.isEmpty || widget.controller.isCheckingBackend) {
      return;
    }
    _textController.clear();
    _lastAppliedDraft = '';
    final Future<void> sendFuture = widget.controller.submitUserMessage(text);
    _scrollToBottom();
    await sendFuture;
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _copyMessage(String content) async {
    await Clipboard.setData(ClipboardData(text: content));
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

  Future<void> _handleRegenerate() async {
    if (widget.controller.isCheckingBackend) {
      return;
    }
    await widget.controller.regenerateLastResponse();
    _scrollToBottom();
  }

  void _showAttachmentSheet() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Attachments',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 6),
                Text(
                  'File and media uploads will activate once the NEO AI backend is connected.',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 14),
                ListTile(
                  leading: const Icon(Icons.description_outlined),
                  title: const Text('Document'),
                  subtitle: const Text('PDF, DOCX, or text files (Requires backend)'),
                  onTap: () => Navigator.pop(context),
                ),
                ListTile(
                  leading: const Icon(Icons.image_outlined),
                  title: const Text('Image'),
                  subtitle: const Text('Select from gallery (Requires backend)'),
                  onTap: () => Navigator.pop(context),
                ),
                ListTile(
                  leading: const Icon(Icons.photo_camera_outlined),
                  title: const Text('Camera'),
                  subtitle: const Text('Capture photo (Requires backend)'),
                  onTap: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final Conversation? conversation = widget.controller.activeConversation;
    final List<ChatMessage> messages =
        conversation?.messages ?? const <ChatMessage>[];

    return SafeArea(
      child: Column(
        children: <Widget>[
          _buildChatHeader(context, conversation, colorScheme, textTheme),
          const Divider(height: 1),
          Expanded(
            child: messages.isEmpty
                ? _buildEmptyChat(context, colorScheme)
                : ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                    itemCount: messages.length +
                        (widget.controller.isCheckingBackend ? 1 : 0),
                    itemBuilder: (BuildContext context, int index) {
                      if (index == messages.length) {
                        return const TypingIndicator();
                      }
                      final ChatMessage message = messages[index];
                      return MessageBubble(
                        message: message,
                        onCopy: () => _copyMessage(message.content),
                        onRegenerate: message.role != MessageRole.user
                            ? _handleRegenerate
                            : null,
                      );
                    },
                  ),
          ),
          _buildComposer(colorScheme),
        ],
      ),
    );
  }

  Widget _buildChatHeader(
    BuildContext context,
    Conversation? conversation,
    ColorScheme colorScheme,
    TextTheme textTheme,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  conversation?.title ?? 'New Conversation',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.titleLarge?.copyWith(
                    color: colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Language: ${widget.controller.selectedLanguage}',
                  style: textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          ConnectionStatusPill(
            label: widget.controller.connectionShortLabel,
            healthState: widget.controller.healthResult.state,
          ),
          const SizedBox(width: 6),
          IconButton(
            tooltip: 'New chat',
            onPressed: () {
              _textController.clear();
              widget.controller.startNewChat();
            },
            icon: const Icon(Icons.add_comment_outlined),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyChat(BuildContext context, ColorScheme colorScheme) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              EmptyStateView(
                icon: Icons.auto_awesome_outlined,
                title: 'Start a conversation',
                description: widget.controller.connectionDetailMessage,
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: AppConstants.starterPrompts.map((String prompt) {
                  return ActionChip(
                    avatar: Icon(
                      Icons.bolt_rounded,
                      size: 16,
                      color: colorScheme.primary,
                    ),
                    label: Text(prompt),
                    onPressed: () {
                      _textController.text = prompt;
                      _textController.selection = TextSelection.collapsed(
                        offset: prompt.length,
                      );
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

  Widget _buildComposer(ColorScheme colorScheme) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        border: Border(
          top: BorderSide(
            color: colorScheme.outlineVariant.withValues(alpha: 0.25),
          ),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          IconButton(
            tooltip: 'Attach file',
            onPressed: _showAttachmentSheet,
            icon: const Icon(Icons.attach_file_rounded),
          ),
          Expanded(
            child: ValueListenableBuilder<TextEditingValue>(
              valueListenable: _textController,
              builder: (
                BuildContext context,
                TextEditingValue value,
                Widget? child,
              ) {
                return TextField(
                  controller: _textController,
                  minLines: 1,
                  maxLines: 4,
                  textInputAction: TextInputAction.newline,
                  decoration: const InputDecoration(
                    hintText: 'Ask NEO AI anything...',
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                  ),
                );
              },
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
              final bool canSend = value.text.trim().isNotEmpty &&
                  !widget.controller.isCheckingBackend;
              return IconButton.filled(
                tooltip: 'Send message',
                onPressed: canSend ? _handleSend : null,
                icon: const Icon(Icons.send_rounded),
              );
            },
          ),
        ],
      ),
    );
  }
}
