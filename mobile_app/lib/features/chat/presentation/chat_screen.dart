import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/constants/neo_constants.dart';
import '../../../core/routes/app_routes.dart';
import '../../../core/theme/neo_colors.dart';
import '../../../core/theme/theme_provider.dart';
import '../../../services/api/chat_api_service.dart';
import '../../../services/api/permission_service.dart';
import '../../../services/authentication/auth_service.dart';
import '../../../services/automation/automation_service.dart';
import '../../../services/automation/phone_automation_service.dart';
import '../../../services/neo_action_handler.dart';
import '../../../services/voice/voice_service.dart';
import '../../../shared/widgets/neo_action_card.dart';
import '../../../shared/widgets/neo_brand_pill.dart';
import '../../../shared/widgets/neo_emblem_view.dart';
import '../../../shared/widgets/neo_motion.dart';
import '../../../shared/widgets/neo_scaffold_frame.dart';
import '../../../shared/widgets/neo_tunnel_dialog.dart';
import '../models/chat_models.dart';
import '../providers/chat_provider.dart';
import '../widgets/chat_input_bar.dart';
import '../widgets/chat_message_bubble.dart';
import '../widgets/chat_sheets.dart';
import '../widgets/chat_sidebar.dart';

/// NEO AI Chat screen featuring a responsive ChatGPT-style conversation drawer,
/// clean New Chat welcome view with amber quick-action chips, file & image picking,
/// Obsidian & Amber multi-line composer with AnimatedSwitcher Mic/Send/Stop,
/// AI Model Settings sheet, and Copy / Read Aloud / Regenerate reply controls.
class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key});

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen>
    with SingleTickerProviderStateMixin {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final TextEditingController _inputController = TextEditingController();
  final FocusNode _inputFocusNode = FocusNode();
  final ScrollController _scrollController = ScrollController();
  final ImagePicker _imagePicker = ImagePicker();

  late final AnimationController _voiceAutoSendController;

  final List<ChatAttachment> _pendingAttachments = <ChatAttachment>[];
  bool _desktopSidebarOpen = true;
  bool _isListeningMic = false;
  bool _isVoicePendingAutoSend = false;
  bool _isUpdatingVoiceText = false;
  int _attachmentCounter = 1;

  @override
  void initState() {
    super.initState();
    _voiceAutoSendController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    )..addStatusListener(_onVoiceAutoSendStatus);
    _inputFocusNode.addListener(_onInputFocusChanged);
    _inputController.addListener(_onInputControllerChanged);
  }

  void _onInputFocusChanged() {
    if (_inputFocusNode.hasFocus && _isVoicePendingAutoSend) {
      _cancelChatVoiceAutoSend();
    }
  }

  void _onInputControllerChanged() {
    if (_isUpdatingVoiceText || !_isVoicePendingAutoSend) {
      return;
    }
    // User typed or modified the voice text manually -> cancel auto-send.
    _cancelChatVoiceAutoSend();
  }

  void _onVoiceAutoSendStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed &&
        mounted &&
        _isVoicePendingAutoSend) {
      final String pending = _inputController.text.trim();
      setState(() => _isVoicePendingAutoSend = false);
      if (pending.isNotEmpty) {
        _inputController.clear();
        unawaited(_handleSend(presetText: pending, fromVoice: true));
      }
    }
  }

  void _startChatVoiceAutoSend(String capturedText) {
    final String trimmed = capturedText.trim();
    if (trimmed.isEmpty) {
      setState(() {
        _isListeningMic = false;
        _isVoicePendingAutoSend = false;
      });
      return;
    }
    _isUpdatingVoiceText = true;
    _inputController.text = trimmed;
    _inputController.selection = TextSelection.fromPosition(
      TextPosition(offset: trimmed.length),
    );
    _isUpdatingVoiceText = false;

    setState(() {
      _isListeningMic = false;
      _isVoicePendingAutoSend = true;
    });
    _voiceAutoSendController.forward(from: 0.0);
  }

  void _cancelChatVoiceAutoSend({bool clearText = false}) {
    if (_voiceAutoSendController.isAnimating ||
        _voiceAutoSendController.value > 0) {
      _voiceAutoSendController.stop();
      _voiceAutoSendController.reset();
    }
    if (clearText) {
      _isUpdatingVoiceText = true;
      _inputController.clear();
      _isUpdatingVoiceText = false;
    }
    if (_isVoicePendingAutoSend && mounted) {
      setState(() => _isVoicePendingAutoSend = false);
    } else {
      _isVoicePendingAutoSend = false;
    }
  }

  @override
  void dispose() {
    _inputFocusNode.removeListener(_onInputFocusChanged);
    _inputController.removeListener(_onInputControllerChanged);
    _voiceAutoSendController.removeStatusListener(_onVoiceAutoSendStatus);
    _voiceAutoSendController.dispose();
    _inputController.dispose();
    _inputFocusNode.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _handleSend({String? presetText, bool fromVoice = false}) async {
    _cancelChatVoiceAutoSend();
    final String raw = presetText ?? _inputController.text;
    final List<ChatAttachment> attached = List<ChatAttachment>.from(
      _pendingAttachments,
    );

    if (raw.trim().isEmpty && attached.isEmpty) {
      return;
    }
    if (presetText == null) {
      _inputController.clear();
    }
    if (attached.isNotEmpty) {
      setState(() => _pendingAttachments.clear());
    }
    setState(() => _isListeningMic = false);

    final Future<({ChatApiResponse reply, AutomationExecutionResult? execution})?>
        pendingTurn = ref
            .read(chatProvider.notifier)
            .sendTurn(raw, attachments: attached);
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());

    final outcome = await pendingTurn;
    _scrollToBottom();
    if (!mounted || outcome == null) {
      return;
    }

    if (fromVoice &&
        outcome.execution != null &&
        outcome.execution!.needsDisambiguation) {
      await ref.read(voiceServiceProvider).playReplyAudio(
            outcome.execution!.message,
            languageCode:
                outcome.reply.detectedLang ??
                ref.read(voiceLocaleProvider).apiLanguageCode,
          );
      if (!mounted) {
        return;
      }
    }

    // Manual Speak Only: do not auto-play TTS/audio when new replies arrive.

    final String? targetRoute = outcome.execution?.navigateRoute;
    if (targetRoute != null) {
      if (targetRoute == 'open_history') {
        if (NeoBreakpoints.isLaptop(MediaQuery.sizeOf(context).width)) {
          setState(() => _desktopSidebarOpen = true);
        } else {
          _scaffoldKey.currentState?.openDrawer();
        }
      } else if (targetRoute.startsWith('toggle_theme')) {
        ref.read(themeModeProvider.notifier).setTheme(
              targetRoute.endsWith('_dark') ? ThemeMode.dark : ThemeMode.light,
            );
      } else if (targetRoute == AppRoutes.healthSchedule) {
        context.push(targetRoute);
      } else if (targetRoute != AppRoutes.chat) {
        context.go(targetRoute);
      }
    }
  }

  void _stopGeneration() {
    ref.read(chatProvider.notifier).stopGeneration();
  }

  Future<void> _handleComposerAddPressed() async {
    final ChatState chatState = ref.read(chatProvider);
    final NeoComposerSheetAction? choice = await showNeoComposerMenuSheet(
      context,
      activeModelLabel: chatState.selectedModelLabel,
    );
    if (!mounted || choice == null) {
      return;
    }

    switch (choice) {
      case NeoComposerSheetAction.uploadDocument:
        await _pickDocumentAttachment();
      case NeoComposerSheetAction.uploadPhotoOrCamera:
        await _pickImageAttachment();
      case NeoComposerSheetAction.aiModelSettings:
        await _openModelSettingsSheet();
    }
  }

  Future<void> _pickDocumentAttachment({bool prefillSummarize = false}) async {
    try {
      final PlatformFile? picked = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const <String>[
          'pdf',
          'txt',
          'md',
          'py',
          'php',
          'doc',
          'docx',
        ],
        dialogTitle: 'Select File (PDF / TXT / MD / PY / PHP / DOC)',
      );
      if (!mounted || picked == null) {
        return;
      }

      final int? sizeBytes = picked.lengthSync() ?? await picked.length();
      String ext = (picked.extension ?? '').toLowerCase().trim();
      if (ext.isEmpty && picked.name.contains('.')) {
        ext = picked.name.split('.').last.toLowerCase().trim();
      }
      Uint8List? rawBytes;
      String? textExcerpt;
      try {
        if (sizeBytes == null || sizeBytes <= 10 * 1024 * 1024) {
          rawBytes = await picked.readAsBytes();
        }
      } catch (_) {
        rawBytes = null;
      }
      if (rawBytes != null &&
          const <String>['txt', 'md', 'py', 'php', 'csv', 'json', 'log']
              .contains(ext)) {
        try {
          final String decoded = utf8
              .decode(rawBytes, allowMalformed: true)
              .trim();
          if (decoded.isNotEmpty) {
            textExcerpt = decoded.length > 4000
                ? '${decoded.substring(0, 4000)}...'
                : decoded;
          }
        } catch (_) {
          textExcerpt = null;
        }
      }

      if (!mounted) {
        return;
      }
      setState(() {
        _pendingAttachments.add(
          ChatAttachment(
            id: 'att-${_attachmentCounter++}',
            name: picked.name,
            kind: ChatAttachmentKind.document,
            extension: ext.isEmpty ? null : ext,
            sizeBytes: sizeBytes,
            path: picked.path,
            bytes: rawBytes,
            textExcerpt: textExcerpt,
          ),
        );
      });
      if (prefillSummarize && _inputController.text.trim().isEmpty) {
        _inputController.text = 'Summarize this document (${picked.name})';
        _inputController.selection = TextSelection.fromPosition(
          TextPosition(offset: _inputController.text.length),
        );
      }
      _requestInputFocus();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not open document picker on this device.'),
          ),
        );
      }
    }
  }

  Future<void> _pickImageAttachment() async {
    final ImageSource? source = await showNeoImageSourceSheet(context);
    if (!mounted || source == null) {
      return;
    }

    try {
      final XFile? picked = await _imagePicker.pickImage(
        source: source,
        imageQuality: 85,
      );
      if (!mounted || picked == null) {
        return;
      }

      final Uint8List bytes = await picked.readAsBytes();
      final String name = picked.name.isNotEmpty
          ? picked.name
          : 'photo_${DateTime.now().millisecondsSinceEpoch}.jpg';
      final int dotIdx = name.lastIndexOf('.');
      final String? ext = dotIdx >= 0
          ? name.substring(dotIdx + 1).toLowerCase()
          : null;

      if (!mounted) {
        return;
      }
      setState(() {
        _pendingAttachments.add(
          ChatAttachment(
            id: 'att-${_attachmentCounter++}',
            name: name,
            kind: ChatAttachmentKind.image,
            extension: ext,
            sizeBytes: bytes.length,
            path: picked.path,
            bytes: bytes,
          ),
        );
      });
      _requestInputFocus();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not access camera or photo library.'),
          ),
        );
      }
    }
  }

  Future<void> _openModelSettingsSheet() async {
    final ChatState chatState = ref.read(chatProvider);
    await showNeoModelSettingsSheet(
      context,
      selectedModelId: chatState.selectedModelId,
      onSelectModel: (String? modelId) {
        ref.read(chatProvider.notifier).setSelectedModel(modelId);
        if (!mounted) {
          return;
        }
        final String label = modelId == null
            ? 'Cleared custom model — using Server Default.'
            : 'Switched AI model to ${ref.read(chatProvider).selectedModelLabel}.';
        _showComposerNotice(label);
      },
      onOpenSmartSchedule: () => context.push(AppRoutes.healthSchedule),
    );
  }

  void _showComposerNotice(String text) {
    if (!mounted) {
      return;
    }
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        content: Text(text),
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 88),
        duration: const Duration(milliseconds: 1800),
      ),
    );
  }

  void _requestInputFocus() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          _inputFocusNode.canRequestFocus &&
          _inputFocusNode.context != null) {
        _inputFocusNode.requestFocus();
      }
    });
  }

  void _prefillPrompt(String text) {
    _inputController.text = text;
    _inputController.selection = TextSelection.fromPosition(
      TextPosition(offset: text.length),
    );
    _requestInputFocus();
  }

  Future<void> _handleCopyMessage(String content) async {
    await Clipboard.setData(ClipboardData(text: content));
    _showComposerNotice('Copied to clipboard');
  }

  Future<void> _toggleComposerMic() async {
    final ChatState chatState = ref.read(chatProvider);
    if (chatState.isSending) {
      return;
    }

    _cancelChatVoiceAutoSend();

    if (_isListeningMic) {
      await ref.read(voiceServiceProvider).stopListening();
      if (!mounted) {
        return;
      }
      final String captured = _inputController.text.trim();
      if (captured.isNotEmpty) {
        _startChatVoiceAutoSend(captured);
      } else {
        setState(() => _isListeningMic = false);
      }
      return;
    }

    if (!kIsWeb) {
      final MicPermissionResult perm = await ref
          .read(permissionServiceProvider)
          .requestMicrophone();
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

    setState(() => _isListeningMic = true);

    final bool started = await ref
        .read(voiceServiceProvider)
        .startListening(
          locale: ref.read(voiceLocaleProvider),
          onTranscript: (String words, bool isFinal) {
            if (!mounted || !_isListeningMic) {
              return;
            }
            _isUpdatingVoiceText = true;
            _inputController.text = words;
            _inputController.selection = TextSelection.fromPosition(
              TextPosition(offset: words.length),
            );
            _isUpdatingVoiceText = false;

            if (isFinal && words.trim().isNotEmpty) {
              unawaited(ref.read(voiceServiceProvider).stopListening());
              _startChatVoiceAutoSend(words);
            }
          },
          onStatus: (String status) {
            if (!mounted) {
              return;
            }
            if ((status == 'done' || status == 'notListening') &&
                _isListeningMic) {
              final String text = _inputController.text.trim();
              if (text.isNotEmpty) {
                _startChatVoiceAutoSend(text);
              } else {
                setState(() => _isListeningMic = false);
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

  Future<void> _approveChatAction(int messageId) async {
    final AutomationExecutionResult? exec =
        await ref.read(chatProvider.notifier).approveMessageAction(messageId);
    if (!mounted || exec == null) {
      return;
    }
    if (exec.requiresAccessibilitySetup) {
      await showEnableAccessibilityDialog(
        context,
        ref.read(phoneAutomationServiceProvider),
      );
      return;
    }
    final String? targetRoute = exec.navigateRoute;
    if (targetRoute != null) {
      if (targetRoute.startsWith('toggle_theme')) {
        ref.read(themeModeProvider.notifier).setTheme(
              targetRoute.endsWith('_dark') ? ThemeMode.dark : ThemeMode.light,
            );
      } else if (targetRoute != AppRoutes.chat && targetRoute != 'open_history') {
        context.go(targetRoute);
      }
    }
  }

  void _scrollToBottom({bool force = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) {
        return;
      }
      final ScrollPosition pos = _scrollController.position;
      final bool isNearBottom = pos.pixels >= pos.maxScrollExtent - 140;
      if (!force && !isNearBottom) {
        return;
      }
      final Duration dur = NeoMotion.effectiveDuration(
        context,
        NeoMotion.routeEnter,
      );
      if (dur == Duration.zero) {
        _scrollController.jumpTo(pos.maxScrollExtent);
      } else {
        _scrollController.animateTo(
          pos.maxScrollExtent,
          duration: dur,
          curve: NeoMotion.entranceCurve,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final ThemeMode themeMode = ref.watch(themeModeProvider);
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color accentText = NeoColors.accentTextFor(context);

    final ChatState chatState = ref.watch(chatProvider);
    final AuthSession authSession = ref.watch(authSessionProvider);
    final String activeTitle =
        chatState.activeConversation?.title ?? NeoConstants.appName;

    ref.listen<int>(
      chatProvider.select((ChatState s) => s.activeMessages.length),
      (int? prev, int next) {
        if (next > (prev ?? 0)) {
          _scrollToBottom();
        }
      },
    );

    final double screenWidth = MediaQuery.sizeOf(context).width;
    final bool isLaptop = NeoBreakpoints.isLaptop(screenWidth);

    final Widget chatMainWorkspace = DecoratedBox(
      decoration: BoxDecoration(
        color: isDark ? NeoColors.darkBackground : null,
        gradient: isDark
            ? null
            : const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[
                  NeoColors.lightBackground,
                  NeoColors.lightBackground,
                  NeoColors.lightBackgroundWarmBottom,
                ],
                stops: <double>[0.0, 0.55, 1.0],
              ),
      ),
      child: SafeArea(
        bottom: false,
        child: SizedBox.expand(
          child: Column(
            children: <Widget>[
              // Top Bar: Sidebar | Conversation Title + Model Indicator | Lightbulb, Voice Orb & New Chat
              Padding(
                padding: EdgeInsets.fromLTRB(
                  isLaptop ? 24 : 16,
                  10,
                  isLaptop ? 24 : 16,
                  10,
                ),
                child: Row(
                  children: <Widget>[
                    NeoCircleIconButton(
                      icon: isLaptop && _desktopSidebarOpen
                          ? Icons.menu_open_rounded
                          : Icons.menu_rounded,
                      tooltip: isLaptop ? 'Toggle sidebar' : 'Open sidebar',
                      onPressed: () {
                        if (isLaptop) {
                          setState(
                            () => _desktopSidebarOpen = !_desktopSidebarOpen,
                          );
                        } else {
                          _scaffoldKey.currentState?.openDrawer();
                        }
                      },
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            activeTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (chatState.selectedModelId != null)
                            GestureDetector(
                              onTap: _openModelSettingsSheet,
                              child: Text(
                                chatState.selectedModelLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.labelSmall?.copyWith(
                                  color: accentText,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    _ThemeLightButton(
                      isDark: isDark,
                      tooltip: themeMode == ThemeMode.dark
                          ? 'Switch to Light Theme'
                          : 'Switch to Dark Theme',
                      onTap: () =>
                          ref.read(themeModeProvider.notifier).toggle(),
                    ),
                    const SizedBox(width: 6),
                    NeoCircleIconButton(
                      icon: Icons.graphic_eq_rounded,
                      tooltip: 'Open ChatGPT Voice Orb mode',
                      iconColor: accentText,
                      onPressed: () => context.push(AppRoutes.voiceOrb),
                    ),
                    const SizedBox(width: 6),
                    NeoCircleIconButton(
                      icon: Icons.edit_note_rounded,
                      tooltip: 'New chat',
                      iconColor: accentText,
                      onPressed: () =>
                          ref.read(chatProvider.notifier).startNewChat(),
                    ),
                  ],
                ),
              ),

              Divider(
                height: 1,
                color: colorScheme.outlineVariant.withValues(alpha: 0.45),
              ),

              // Conversation Feed or Centered Empty New Chat Welcome View
              Expanded(
                child: LayoutBuilder(
                  builder: (BuildContext context, BoxConstraints feedBounds) {
                    final double feedSidePad = feedBounds.maxWidth > 740
                        ? (feedBounds.maxWidth - 740) / 2 + 16
                        : 16;
                    return AnimatedSwitcher(
                      duration: NeoMotion.effectiveDuration(
                        context,
                        NeoMotion.stateChange,
                      ),
                      switchInCurve: NeoMotion.entranceCurve,
                      switchOutCurve: NeoMotion.exitCurve,
                      child:
                          chatState.isLoadingConversation &&
                              chatState.activeMessages.isEmpty
                          ? Center(
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                                color: colorScheme.primary,
                              ),
                            )
                          : chatState.activeMessages.isEmpty
                          ? _NewChatWelcomeView(
                              userName: authSession.isAuthenticated
                                  ? authSession.user!.firstName
                                  : null,
                              composer: _buildComposerSection(chatState),
                              onPrefillPrompt: _prefillPrompt,
                              onQuickSend: (String prompt) =>
                                  _handleSend(presetText: prompt),
                              onSummarizeFile: () => _pickDocumentAttachment(
                                prefillSummarize: true,
                              ),
                            )
                          : ListView.builder(
                              key: ValueKey<int?>(
                                chatState.activeConversationId,
                              ),
                              controller: _scrollController,
                              padding: EdgeInsets.symmetric(
                                horizontal: feedSidePad,
                                vertical: 16,
                              ),
                              itemCount: chatState.activeMessages.length +
                                  ((chatState.isSending &&
                                          (chatState.activeMessages.isEmpty ||
                                              chatState.activeMessages.last
                                                  .isUser))
                                      ? 1
                                      : 0),
                              itemBuilder: (BuildContext context, int index) {
                                if (index == chatState.activeMessages.length) {
                                  return const _TypingStatusRow();
                                }
                                final ChatMessage msg =
                                    chatState.activeMessages[index];
                                final bool isStreamingBubble =
                                    chatState.isSending &&
                                        !msg.isUser &&
                                        index ==
                                            chatState.activeMessages.length - 1;
                                return ChatMessageBubble(
                                  message: msg,
                                  isStreaming: isStreamingBubble,
                                  onCopy: () => unawaited(
                                    _handleCopyMessage(msg.content),
                                  ),
                                  onSpeak: () {
                                    final String spokenText =
                                        ChatApiService.cleanDisplayReply(
                                      msg.spokenReply ?? msg.content,
                                    );
                                    unawaited(
                                      ref
                                          .read(voiceServiceProvider)
                                          .playReplyAudio(
                                            spokenText,
                                            audioBase64: msg.audioBase64,
                                            languageCode:
                                                msg.detectedLang ?? 'en-IN',
                                          ),
                                    );
                                  },
                                  onRegenerate: () => unawaited(
                                    ref
                                        .read(chatProvider.notifier)
                                        .regenerateResponse(msg.id),
                                  ),
                                  onFixTunnel: () =>
                                      showUpdateAiTunnelDialog(context, ref),
                                  onApproveAction: () =>
                                      unawaited(_approveChatAction(msg.id)),
                                  onRejectAction: () => ref
                                      .read(chatProvider.notifier)
                                      .rejectMessageAction(msg.id),
                                  onOpenAccessibilitySettings: () => unawaited(
                                    ref
                                        .read(phoneAutomationServiceProvider)
                                        .openAccessibilitySettings(),
                                  ),
                                  onOpenActionAgain: msg.action == null
                                      ? null
                                      : () => unawaited(
                                          ref
                                              .read(automationServiceProvider)
                                              .executeAction(
                                                msg.action!,
                                                userApproved: true,
                                              ),
                                        ),
                                  onSelectContact:
                                      (NeoContactCandidate candidate) =>
                                          unawaited(
                                            ref
                                                .read(chatProvider.notifier)
                                                .selectDisambiguatedContact(
                                                  msg.id,
                                                  candidate,
                                                ),
                                          ),
                                  onCancelContactSelection: () => ref
                                      .read(chatProvider.notifier)
                                      .cancelDisambiguatedContact(msg.id),
                                );
                              },
                            ),
                    );
                  },
                ),
              ),

              if (chatState.activeMessages.isNotEmpty ||
                  chatState.isLoadingConversation)
                _buildComposerSection(chatState),
            ],
          ),
        ),
      ),
    );

    return Scaffold(
      key: _scaffoldKey,
      drawer: isLaptop ? null : const ChatSidebar(),
      body: isLaptop
          ? Row(
              children: <Widget>[
                if (_desktopSidebarOpen) const ChatSidebar(isDocked: true),
                Expanded(child: chatMainWorkspace),
              ],
            )
          : chatMainWorkspace,
    );
  }

  Widget _buildComposerSection(ChatState chatState) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (_isVoicePendingAutoSend)
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 740),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                child: AnimatedBuilder(
                  animation: _voiceAutoSendController,
                  builder: (BuildContext context, _) {
                    final int remainingSec =
                        (3 * (1.0 - _voiceAutoSendController.value))
                            .ceil()
                            .clamp(1, 3);
                    return Container(
                      key: const ValueKey<String>(
                        'chat_voice_autosend_banner',
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: Theme.of(context)
                              .colorScheme
                              .primary
                              .withValues(alpha: 0.45),
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              Icon(
                                Icons.timer_rounded,
                                size: 16,
                                color: NeoColors.accentTextFor(context),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  'Auto-sending in ${remainingSec}s — tap input to edit',
                                  style: Theme.of(context)
                                      .textTheme
                                      .labelSmall
                                      ?.copyWith(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurface,
                                        fontWeight: FontWeight.w500,
                                      ),
                                ),
                              ),
                              TextButton(
                                onPressed: () {
                                  _cancelChatVoiceAutoSend();
                                  _requestInputFocus();
                                },
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  minimumSize: Size.zero,
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                                child: const Text('Edit'),
                              ),
                              IconButton(
                                tooltip: 'Cancel voice message',
                                onPressed: () =>
                                    _cancelChatVoiceAutoSend(clearText: true),
                                icon: const Icon(Icons.close_rounded, size: 16),
                                visualDensity: VisualDensity.compact,
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(999),
                            child: LinearProgressIndicator(
                              value: (1.0 - _voiceAutoSendController.value)
                                  .clamp(0.0, 1.0),
                              minHeight: 3,
                              backgroundColor: Theme.of(context)
                                  .colorScheme
                                  .outlineVariant
                                  .withValues(alpha: 0.35),
                              valueColor: AlwaysStoppedAnimation<Color>(
                                Theme.of(context).colorScheme.primary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 740),
            child: ChatInputBar(
              controller: _inputController,
              focusNode: _inputFocusNode,
              isSending: chatState.isSending,
              isListening: _isListeningMic,
              attachments: _pendingAttachments,
              onRemoveAttachment: (String id) {
                setState(() {
                  _pendingAttachments.removeWhere(
                    (ChatAttachment a) => a.id == id,
                  );
                });
              },
              onAddPressed: _handleComposerAddPressed,
              onSend: _handleSend,
              onVoicePressed: _toggleComposerMic,
              onStop: _stopGeneration,
            ),
          ),
        ),
      ],
    );
  }
}

class _ThemeLightButton extends StatelessWidget {
  const _ThemeLightButton({
    required this.isDark,
    required this.tooltip,
    required this.onTap,
  });

  final bool isDark;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final NeoSemanticColors colors = NeoColors.of(context);
    return NeoCircleIconButton(
      icon: isDark ? Icons.lightbulb_rounded : Icons.lightbulb_outline_rounded,
      tooltip: tooltip,
      iconColor: isDark ? colors.primaryText : colors.textPrimary,
      onPressed: onTap,
    );
  }
}

class _NewChatWelcomeView extends StatefulWidget {
  const _NewChatWelcomeView({
    required this.userName,
    required this.composer,
    required this.onPrefillPrompt,
    required this.onQuickSend,
    required this.onSummarizeFile,
  });

  final String? userName;
  final Widget composer;
  final ValueChanged<String> onPrefillPrompt;
  final ValueChanged<String> onQuickSend;
  final VoidCallback onSummarizeFile;

  @override
  State<_NewChatWelcomeView> createState() => _NewChatWelcomeViewState();
}

class _NewChatWelcomeViewState extends State<_NewChatWelcomeView> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final String? userName = widget.userName;
    final Widget composer = widget.composer;
    final ValueChanged<String> onPrefillPrompt = widget.onPrefillPrompt;
    final ValueChanged<String> onQuickSend = widget.onQuickSend;
    final VoidCallback onSummarizeFile = widget.onSummarizeFile;
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color accentText = NeoColors.accentTextFor(context);
    final Color chipBorder =
        (isDark ? NeoColors.accentAmber : colorScheme.primary).withValues(
          alpha: 0.55,
        );

    final bool isLaptop = NeoBreakpoints.isLaptop(
      MediaQuery.sizeOf(context).width,
    );

    final List<({String label, VoidCallback onTap})> quickChips =
        <({String label, VoidCallback onTap})>[
          (label: '📞 Call a contact', onTap: () => onPrefillPrompt('Call ')),
          (
            label: '⏰ Set an alarm',
            onTap: () => onPrefillPrompt('Set an alarm for '),
          ),
          (
            label: '📅 Schedule Meet',
            onTap: () => onQuickSend('Schedule a Google Meet'),
          ),
          (label: '📄 Summarize a file', onTap: onSummarizeFile),
        ];

    return Center(
      child: SingleChildScrollView(
        controller: _scrollController,
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: NeoEntranceFadeSlide(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    NeoEmblemView(
                      size: isLaptop ? 128 : 112,
                      imageScale: 1.0,
                      glowIntensity: 0.26,
                      showBorder: false,
                      featherEdges: false,
                      animateEntrance: true,
                    ),
                    const SizedBox(height: 16),
                    Text.rich(
                      TextSpan(
                        text: userName != null ? 'Hi $userName, ' : 'How can ',
                        style: textTheme.headlineMedium,
                        children: <InlineSpan>[
                          TextSpan(
                            text: userName != null
                                ? 'how can NEO help?'
                                : 'NEO AI help?',
                            style: textTheme.headlineMedium?.copyWith(
                              fontStyle: FontStyle.italic,
                              color: accentText,
                            ),
                          ),
                        ],
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Start a new conversation by typing or tapping the mic.',
                      textAlign: TextAlign.center,
                      style: textTheme.bodyMedium?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              composer,
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: quickChips.map((chip) {
                    return ActionChip(
                      label: Text(
                        chip.label,
                        style: textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurface,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      backgroundColor: isDark
                          ? NeoColors.darkSurfaceLow
                          : colorScheme.surfaceContainerLow,
                      side: BorderSide(color: chipBorder),
                      shape: const StadiumBorder(),
                      onPressed: chip.onTap,
                    );
                  }).toList(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TypingStatusRow extends StatelessWidget {
  const _TypingStatusRow();

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: <Widget>[
          const NeoEmblemView(
            size: 32,
            glowIntensity: 0.12,
            showBorder: false,
            featherEdges: false,
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: colorScheme.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: colorScheme.outlineVariant.withValues(alpha: 0.55),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: colorScheme.primary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'NEO AI is thinking...',
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
