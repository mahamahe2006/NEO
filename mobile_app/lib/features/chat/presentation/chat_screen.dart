import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/neo_constants.dart';
import '../../../core/routes/app_routes.dart';
import '../../../core/theme/neo_colors.dart';
import '../../../services/api/chat_api_service.dart';
import '../../../services/api/permission_service.dart';
import '../../../services/automation/automation_service.dart';
import '../../../services/voice/voice_service.dart';
import '../../../shared/widgets/neo_action_card.dart';
import '../../../shared/widgets/neo_brand_pill.dart';
import '../../../shared/widgets/neo_emblem_view.dart';
import '../../../shared/widgets/neo_scaffold_frame.dart';
import '../../../shared/widgets/neo_tunnel_dialog.dart';

class _ChatEntry {
  const _ChatEntry({
    required this.text,
    required this.isUser,
    this.isNotice = false,
    this.isTunnelError = false,
    this.action,
    this.actionStatus,
    this.actionApproved = false,
    this.actionRejected = false,
    this.spokenReply,
    this.detectedLang,
  });

  final String text;
  final bool isUser;
  final bool isNotice;
  final bool isTunnelError;
  final AgentActionModel? action;
  final String? actionStatus;
  final bool actionApproved;
  final bool actionRejected;
  final String? spokenReply;
  final String? detectedLang;

  _ChatEntry copyWith({
    String? actionStatus,
    bool? actionApproved,
    bool? actionRejected,
  }) {
    return _ChatEntry(
      text: text,
      isUser: isUser,
      isNotice: isNotice,
      isTunnelError: isTunnelError,
      action: action,
      actionStatus: actionStatus ?? this.actionStatus,
      actionApproved: actionApproved ?? this.actionApproved,
      actionRejected: actionRejected ?? this.actionRejected,
      spokenReply: spokenReply,
      detectedLang: detectedLang,
    );
  }
}

/// Live NEO AI Assistant Chat screen backed by PHP `/api/chat`, MySQL history,
/// inline Speech-to-Text + TTS voice replies, and allowlisted automation/navigation.
class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key});

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  final List<_ChatEntry> _messages = <_ChatEntry>[];
  bool _isLoadingHistory = true;
  bool _isSending = false;
  bool _isListeningMic = false;
  bool _voiceSubmissionQueued = false;

  static const List<String> _starterCommands = <String>[
    'Open YouTube',
    'Navigate to Chennai',
    'Remind me to review notes at 7 PM',
    'Show my reminders',
    'Open Voice Mode',
  ];

  @override
  void initState() {
    super.initState();
    unawaited(_loadRealHistory());
  }

  @override
  void dispose() {
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadRealHistory() async {
    final List<Map<String, String>> saved =
        await ref.read(chatApiServiceProvider).fetchChatHistory(limit: 30);
    if (!mounted) {
      return;
    }
    setState(() {
      _isLoadingHistory = false;
      _messages.clear();
      for (final Map<String, String> item in saved) {
        _messages.add(
          _ChatEntry(
            text: item['content'] ?? '',
            isUser: item['role'] == 'user',
          ),
        );
      }
    });
    _scrollToBottom();
  }

  Future<void> _toggleComposerMic() async {
    if (_isSending) {
      return;
    }

    if (_isListeningMic) {
      await ref.read(voiceServiceProvider).stopListening();
      if (!mounted) {
        return;
      }
      setState(() => _isListeningMic = false);
      final String captured = _inputController.text.trim();
      if (captured.isNotEmpty && !_voiceSubmissionQueued) {
        _voiceSubmissionQueued = true;
        await _sendMessage(presetText: captured, fromVoice: true);
      }
      return;
    }

    if (!kIsWeb) {
      final MicPermissionResult perm =
          await ref.read(permissionServiceProvider).requestMicrophone();
      if (!mounted) {
        return;
      }
      if (perm == MicPermissionResult.denied ||
          perm == MicPermissionResult.permanentlyDenied) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Allow microphone permission to speak in chat.'),
          ),
        );
        return;
      }
    }

    _voiceSubmissionQueued = false;
    setState(() => _isListeningMic = true);

    final bool started = await ref.read(voiceServiceProvider).startListening(
      locale: NeoVoiceLocale.auto,
      onTranscript: (String words, bool isFinal) {
        if (!mounted) {
          return;
        }
        _inputController.text = words;
        _inputController.selection = TextSelection.fromPosition(
          TextPosition(offset: words.length),
        );
        if (isFinal && words.trim().isNotEmpty && !_voiceSubmissionQueued) {
          _voiceSubmissionQueued = true;
          setState(() => _isListeningMic = false);
          unawaited(_sendMessage(presetText: words, fromVoice: true));
        }
      },
      onStatus: (String status) {
        if (!mounted) {
          return;
        }
        if ((status == 'done' || status == 'notListening') && _isListeningMic) {
          setState(() => _isListeningMic = false);
          final String text = _inputController.text.trim();
          if (text.isNotEmpty && !_voiceSubmissionQueued) {
            _voiceSubmissionQueued = true;
            unawaited(_sendMessage(presetText: text, fromVoice: true));
          }
        }
      },
      onError: (String message) {
        if (!mounted) {
          return;
        }
        setState(() => _isListeningMic = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Voice input error: $message')),
        );
      },
    );

    if (!started && mounted) {
      setState(() => _isListeningMic = false);
    }
  }

  Future<void> _sendMessage({
    String? presetText,
    bool fromVoice = false,
  }) async {
    final String text = (presetText ?? _inputController.text).trim();
    if (text.isEmpty || _isSending) {
      return;
    }

    final List<Map<String, String>> history = _messages
        .where(
          (_ChatEntry entry) => !entry.isNotice && entry.text.trim().isNotEmpty,
        )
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
      _isListeningMic = false;
    });
    _scrollToBottom();

    final ChatApiResponse reply = await ref
        .read(chatApiServiceProvider)
        .sendMessage(text, history: history);
    if (!mounted) {
      return;
    }

    final AgentActionModel? action = reply.action;
    String? actionStatus;
    bool actionApproved = false;
    AutomationExecutionResult? execResult;

    if (action != null && !action.requiresApproval) {
      execResult =
          await ref.read(automationServiceProvider).executeAction(action);
      actionStatus = execResult.message;
      actionApproved = execResult.executed;
      if (!mounted) {
        return;
      }
    }

    setState(() {
      _isSending = false;
      _messages.add(
        _ChatEntry(
          text: reply.message,
          isUser: false,
          isNotice: !reply.success,
          isTunnelError: reply.isTunnelError,
          action: action,
          actionStatus: actionStatus,
          actionApproved: actionApproved,
          spokenReply: reply.spokenReply,
          detectedLang: reply.detectedLang,
        ),
      );
    });
    _scrollToBottom();

    if (fromVoice && reply.success) {
      await ref.read(voiceServiceProvider).speak(
            (reply.spokenReply ?? reply.message).trim(),
            languageCode: reply.detectedLang ?? 'en-IN',
          );
      if (!mounted) {
        return;
      }
    }

    if (execResult?.navigateRoute != null) {
      final String targetRoute = execResult!.navigateRoute!;
      if (targetRoute == 'open_history') {
        context.go(AppRoutes.voiceOrb);
      } else if (targetRoute != AppRoutes.chat) {
        context.go(targetRoute);
      }
    }
  }

  Future<void> _approveChatAction(int index) async {
    final _ChatEntry entry = _messages[index];
    final AgentActionModel? action = entry.action;
    if (action == null) {
      return;
    }
    final AutomationExecutionResult exec = await ref
        .read(automationServiceProvider)
        .executeAction(action, userApproved: true);
    if (!mounted) {
      return;
    }
    setState(() {
      _messages[index] = entry.copyWith(
        actionApproved: exec.executed,
        actionStatus: exec.message,
      );
    });
  }

  Future<void> _rejectChatAction(int index) async {
    final _ChatEntry entry = _messages[index];
    final AgentActionModel? action = entry.action;
    if (action == null) {
      return;
    }
    await ref.read(automationServiceProvider).rejectAction(action);
    if (!mounted) {
      return;
    }
    setState(() {
      _messages[index] = entry.copyWith(
        actionRejected: true,
        actionStatus: 'Action cancelled.',
      );
    });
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

  Widget _buildEmptyState(
    BuildContext context,
    ColorScheme colorScheme,
    TextTheme textTheme,
    Color accentText,
  ) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: NeoConstants.gutterLg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const NeoEmblemView(
              size: 62,
              glowIntensity: 0.22,
              showBorder: true,
            ),
            const SizedBox(height: 14),
            Text(
              'How can NEO help you today?',
              textAlign: TextAlign.center,
              style: textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              'Speak or type in English, Tamil, or Tanglish — or ask NEO to navigate and automate tasks.',
              textAlign: TextAlign.center,
              style: textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 18),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: _starterCommands.map((String cmd) {
                return ActionChip(
                  label: Text(cmd),
                  avatar: Icon(Icons.bolt_rounded, size: 16, color: accentText),
                  onPressed: () => _sendMessage(presetText: cmd),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final Color accentText = NeoColors.accentTextFor(context);

    return NeoScaffoldFrame(
      useWarmLightGradient: true,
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
                  icon: Icons.menu_rounded,
                  tooltip: 'Back to home',
                  onPressed: () => context.go(AppRoutes.welcome),
                ),
                Text(NeoConstants.appName, style: textTheme.titleMedium),
                NeoCircleIconButton(
                  icon: Icons.graphic_eq_rounded,
                  tooltip: 'Open ChatGPT Voice Orb mode',
                  iconColor: accentText,
                  onPressed: () => context.go(AppRoutes.voiceOrb),
                ),
              ],
            ),
          ),
          Divider(
            height: 1,
            color: colorScheme.outlineVariant.withValues(alpha: 0.5),
          ),
          Expanded(
            child: _isLoadingHistory
                ? const Center(child: CircularProgressIndicator())
                : (_messages.isEmpty && !_isSending)
                    ? _buildEmptyState(context, colorScheme, textTheme, accentText)
                    : ListView.builder(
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
                                  const NeoEmblemView(
                                    size: 34,
                                    glowIntensity: 0.12,
                                    showBorder: true,
                                  ),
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
                                          topLeft: Radius.circular(24),
                                          topRight: Radius.circular(24),
                                          bottomRight: Radius.circular(24),
                                          bottomLeft: Radius.circular(8),
                                        ),
                                        border: Border.all(
                                          color: colorScheme.outlineVariant
                                              .withValues(alpha: 0.55),
                                        ),
                                      ),
                                      child: Text(
                                        'NEO is thinking...',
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
                                margin: const EdgeInsets.only(bottom: 14),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 10,
                                ),
                                constraints: const BoxConstraints(maxWidth: 280),
                                decoration: BoxDecoration(
                                  color: colorScheme.surfaceContainerHigh,
                                  borderRadius: const BorderRadius.only(
                                    topLeft: Radius.circular(24),
                                    topRight: Radius.circular(24),
                                    bottomLeft: Radius.circular(24),
                                    bottomRight: Radius.circular(8),
                                  ),
                                  border: Border.all(
                                    color: accentText.withValues(alpha: 0.72),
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
                            padding: const EdgeInsets.only(bottom: 14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: <Widget>[
                                    const NeoEmblemView(
                                      size: 34,
                                      glowIntensity: 0.12,
                                      showBorder: true,
                                    ),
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
                                            topLeft: Radius.circular(24),
                                            topRight: Radius.circular(24),
                                            bottomRight: Radius.circular(24),
                                            bottomLeft: Radius.circular(8),
                                          ),
                                          border: Border.all(
                                            color: entry.isNotice
                                                ? colorScheme.error
                                                    .withValues(alpha: 0.45)
                                                : colorScheme.outlineVariant
                                                    .withValues(alpha: 0.55),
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
                                    if (!entry.isNotice)
                                      IconButton(
                                        tooltip: 'Speak reply',
                                        visualDensity: VisualDensity.compact,
                                        icon: Icon(
                                          Icons.volume_up_outlined,
                                          size: 18,
                                          color: colorScheme.onSurfaceVariant,
                                        ),
                                        onPressed: () => unawaited(
                                          ref.read(voiceServiceProvider).speak(
                                                entry.spokenReply ?? entry.text,
                                                languageCode:
                                                    entry.detectedLang ??
                                                        'en-IN',
                                              ),
                                        ),
                                      ),
                                  ],
                                ),
                                if (entry.isTunnelError)
                                  Padding(
                                    padding: const EdgeInsets.only(
                                      left: 42,
                                      top: 8,
                                    ),
                                    child: OutlinedButton.icon(
                                      onPressed: () => showUpdateAiTunnelDialog(
                                        context,
                                        ref,
                                      ),
                                      icon: const Icon(
                                        Icons.link_rounded,
                                        size: 16,
                                      ),
                                      label: const Text('Fix AI Tunnel URL'),
                                    ),
                                  ),
                                if (entry.action != null)
                                  Padding(
                                    padding: const EdgeInsets.only(left: 42),
                                    child: NeoActionCard(
                                      action: entry.action!,
                                      statusMessage: entry.actionStatus,
                                      isApproved: entry.actionApproved,
                                      isRejected: entry.actionRejected,
                                      isRunning: false,
                                      onApprove: () =>
                                          _approveChatAction(index),
                                      onReject: () => _rejectChatAction(index),
                                      onOpenAgain: () => unawaited(
                                        ref
                                            .read(automationServiceProvider)
                                            .executeAction(
                                              entry.action!,
                                              userApproved: true,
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
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              color: colorScheme.surface,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: _isListeningMic
                    ? colorScheme.primary.withValues(alpha: 0.85)
                    : colorScheme.outlineVariant.withValues(alpha: 0.7),
              ),
            ),
            child: Row(
              children: <Widget>[
                SizedBox(
                  width: 44,
                  height: 44,
                  child: IconButton(
                    tooltip:
                        _isListeningMic ? 'Stop voice input' : 'Speak message',
                    onPressed: _isSending ? null : _toggleComposerMic,
                    icon: Icon(
                      _isListeningMic ? Icons.stop_rounded : Icons.mic_rounded,
                      size: 20,
                      color: _isListeningMic
                          ? colorScheme.error
                          : accentText,
                    ),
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
                    decoration: InputDecoration(
                      hintText: _isListeningMic
                          ? 'Listening...'
                          : 'Type or tap mic to speak...',
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                    ),
                  ),
                ),
                Material(
                  color: colorScheme.primary,
                  shape: const CircleBorder(),
                  child: InkWell(
                    onTap: _isSending ? null : () => _sendMessage(),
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
