import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../services/api/chat_api_service.dart';
import '../../../services/authentication/auth_service.dart';
import '../../../services/automation/automation_service.dart';
import '../../../services/neo_action_handler.dart';
import '../../../services/voice/voice_service.dart';
import '../models/chat_models.dart';

/// Immutable UI state for NEO AI Chat & Sidebar History.
class ChatState {
  const ChatState({
    this.conversations = const <ChatConversation>[],
    this.activeConversationId,
    this.activeMessages = const <ChatMessage>[],
    this.selectedSection = ChatNavSection.newChat,
    this.searchQuery = '',
    this.selectedModelId,
    this.pendingDisambiguation,
    this.pendingDisambiguationMessageId,
    this.isLoadingHistory = false,
    this.isLoadingConversation = false,
    this.isSending = false,
    this.historyError,
  });

  final List<ChatConversation> conversations;
  final int? activeConversationId;
  final List<ChatMessage> activeMessages;
  final ChatNavSection selectedSection;
  final String searchQuery;
  final String? selectedModelId;
  final PendingContactSelection? pendingDisambiguation;
  final int? pendingDisambiguationMessageId;
  final bool isLoadingHistory;
  final bool isLoadingConversation;
  final bool isSending;
  final String? historyError;

  String get selectedModelLabel {
    if (selectedModelId == null || selectedModelId!.trim().isEmpty) {
      return 'Default (Auto)';
    }
    for (final NeoAiModelOption opt in kNeoAiModelOptions) {
      if (opt.id == selectedModelId) {
        return opt.label;
      }
    }
    return selectedModelId!;
  }

  ChatConversation? get activeConversation {
    if (activeConversationId == null) {
      return null;
    }
    for (final ChatConversation c in conversations) {
      if (c.id == activeConversationId) {
        return c;
      }
    }
    return null;
  }

  List<ChatConversation> get filteredConversations {
    final String query = searchQuery.trim().toLowerCase();
    if (query.isEmpty) {
      return conversations;
    }
    return conversations
        .where((ChatConversation c) => c.title.toLowerCase().contains(query))
        .toList();
  }

  ChatState copyWith({
    List<ChatConversation>? conversations,
    Object? activeConversationId = _sentinel,
    List<ChatMessage>? activeMessages,
    ChatNavSection? selectedSection,
    String? searchQuery,
    Object? selectedModelId = _sentinel,
    Object? pendingDisambiguation = _sentinel,
    Object? pendingDisambiguationMessageId = _sentinel,
    bool? isLoadingHistory,
    bool? isLoadingConversation,
    bool? isSending,
    Object? historyError = _sentinel,
  }) {
    return ChatState(
      conversations: conversations ?? this.conversations,
      activeConversationId: identical(activeConversationId, _sentinel)
          ? this.activeConversationId
          : activeConversationId as int?,
      activeMessages: activeMessages ?? this.activeMessages,
      selectedSection: selectedSection ?? this.selectedSection,
      searchQuery: searchQuery ?? this.searchQuery,
      selectedModelId: identical(selectedModelId, _sentinel)
          ? this.selectedModelId
          : selectedModelId as String?,
      pendingDisambiguation: identical(pendingDisambiguation, _sentinel)
          ? this.pendingDisambiguation
          : pendingDisambiguation as PendingContactSelection?,
      pendingDisambiguationMessageId:
          identical(pendingDisambiguationMessageId, _sentinel)
              ? this.pendingDisambiguationMessageId
              : pendingDisambiguationMessageId as int?,
      isLoadingHistory: isLoadingHistory ?? this.isLoadingHistory,
      isLoadingConversation:
          isLoadingConversation ?? this.isLoadingConversation,
      isSending: isSending ?? this.isSending,
      historyError: identical(historyError, _sentinel)
          ? this.historyError
          : historyError as String?,
    );
  }
}

const Object _sentinel = Object();

/// Manages New Chat creation, real conversation history loading/searching,
/// renaming, deleting, and message sending against the PHP backend.
class ChatNotifier extends Notifier<ChatState> {
  int _localTempConvoCounter = -1;
  int _localMessageCounter = 1;

  @override
  ChatState build() {
    final AuthSession initialAuth = ref.read(authSessionProvider);
    ref.listen<AuthSession>(authSessionProvider, (AuthSession? prev, AuthSession next) {
      final bool wasAuthed = prev?.isAuthenticated ?? false;
      final bool isAuthed = next.isAuthenticated;
      if (isAuthed && (!wasAuthed || prev?.user?.id != next.user?.id)) {
        Future<void>.microtask(loadHistory);
      } else if (wasAuthed && !isAuthed) {
        state = const ChatState();
      }
    });
    if (initialAuth.isAuthenticated) {
      Future<void>.microtask(loadHistory);
    }
    return const ChatState();
  }

  /// Fetches saved conversations from the PHP backend when authenticated.
  Future<void> loadHistory() async {
    final AuthSession auth = ref.read(authSessionProvider);
    if (!auth.isAuthenticated) {
      return;
    }

    state = state.copyWith(isLoadingHistory: true, historyError: null);
    try {
      final List<ChatConversation> remote =
          await ref.read(chatApiServiceProvider).listConversations();
      final Map<int, List<ChatMessage>> cachedMessages =
          <int, List<ChatMessage>>{
        for (final ChatConversation c in state.conversations)
          if (c.messages.isNotEmpty) c.id: c.messages,
      };
      final List<ChatConversation> merged = remote
          .map(
            (ChatConversation c) => cachedMessages.containsKey(c.id)
                ? c.copyWith(messages: cachedMessages[c.id])
                : c,
          )
          .toList();

      // Retain any unsynced local-only conversations created while offline.
      final List<ChatConversation> localOnly =
          state.conversations.where((ChatConversation c) => c.id < 0).toList();
      final List<ChatConversation> combined = <ChatConversation>[
        ...merged,
        ...localOnly,
      ]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

      state = state.copyWith(
        conversations: combined,
        isLoadingHistory: false,
      );
    } catch (_) {
      state = state.copyWith(
        isLoadingHistory: false,
        historyError: 'Could not sync conversation history.',
      );
    }
  }

  /// Clears active view to an empty NEO AI welcome state without deleting history.
  void startNewChat() {
    ref.read(voiceLocaleProvider.notifier).setLocale(NeoVoiceLocale.auto);
    state = state.copyWith(
      activeConversationId: null,
      activeMessages: const <ChatMessage>[],
      selectedSection: ChatNavSection.newChat,
      pendingDisambiguation: null,
      pendingDisambiguationMessageId: null,
    );
  }

  /// Switches sidebar highlight to History and refreshes saved conversations.
  Future<void> selectHistorySection() async {
    state = state.copyWith(selectedSection: ChatNavSection.history);
    await loadHistory();
  }

  void setSearchQuery(String query) {
    state = state.copyWith(searchQuery: query);
  }

  /// Switches or clears (`null`) the active AI model preference without storing offline models.
  void setSelectedModel(String? modelId) {
    final String? normalized =
        (modelId == null || modelId.trim().isEmpty) ? null : modelId.trim();
    ref.read(chatApiServiceProvider).setPreferredModel(normalized);
    state = state.copyWith(selectedModelId: normalized);
  }

  /// Clears any manually chosen AI model back to server default.
  void clearSelectedModel() => setSelectedModel(null);

  /// Cancels an active outgoing generation request cleanly.
  void stopGeneration() {
    if (!state.isSending) {
      return;
    }
    ref.read(chatApiServiceProvider).cancelActiveTurn();
    state = state.copyWith(isSending: false);
  }

  /// Reopens an existing conversation and loads its full persisted message list.
  Future<void> selectConversation(ChatConversation conversation) async {
    state = state.copyWith(
      activeConversationId: conversation.id,
      activeMessages: conversation.messages,
      selectedSection: ChatNavSection.history,
      isLoadingConversation: conversation.id > 0,
      pendingDisambiguation: null,
      pendingDisambiguationMessageId: null,
    );

    if (conversation.id <= 0) {
      return;
    }

    try {
      final result =
          await ref.read(chatApiServiceProvider).getConversation(conversation.id);
      if (result != null && state.activeConversationId == conversation.id) {
        final List<ChatConversation> updatedList = state.conversations
            .map(
              (ChatConversation c) =>
                  c.id == conversation.id ? result.conversation : c,
            )
            .toList();
        state = state.copyWith(
          conversations: updatedList,
          activeMessages: result.messages,
          isLoadingConversation: false,
        );
      } else {
        state = state.copyWith(isLoadingConversation: false);
      }
    } catch (_) {
      state = state.copyWith(isLoadingConversation: false);
    }
  }

  /// Sends a text message (optionally delegating to [sendTurn]).
  Future<({ChatApiResponse reply, AutomationExecutionResult? execution})?> sendMessage(
    String rawText,
  ) =>
      sendTurn(rawText);

  /// Sends a user message with optional attached documents/images, saves/creates the conversation,
  /// runs allowlisted automations, and returns the API response + optional automation outcome.
  Future<({ChatApiResponse reply, AutomationExecutionResult? execution})?> sendTurn(
    String rawText, {
    List<ChatAttachment> attachments = const <ChatAttachment>[],
  }) async {
    final String text = rawText.trim();
    if ((text.isEmpty && attachments.isEmpty) || state.isSending) {
      return null;
    }

    final String visibleText = text.isNotEmpty
        ? text
        : 'Analyze attached ${attachments.first.isImage ? 'image' : 'file'}: ${attachments.first.name}';

    // Intercept conversational contact follow-up replies ("Maha clg", "the second one",
    // "2", "Cancel") before sending to the general AI prompt.
    final PendingContactSelection? pending = state.pendingDisambiguation;
    if (pending != null && attachments.isEmpty) {
      return _handlePendingContactFollowUp(visibleText, pending);
    }

    final String apiPrompt = _composeApiPrompt(visibleText, attachments);

    final DateTime now = DateTime.now();
    final List<Map<String, String>> history = state.activeMessages
        .where((ChatMessage m) => !m.isNotice && m.content.trim().isNotEmpty)
        .skip(state.activeMessages.length > 12
            ? state.activeMessages.length - 12
            : 0)
        .map(
          (ChatMessage m) => <String, String>{
            'role': m.role,
            'content': _composeApiPrompt(m.content, m.attachments),
          },
        )
        .toList();

    final ChatMessage userMsg = ChatMessage(
      id: _localMessageCounter++,
      role: 'user',
      content: visibleText,
      createdAt: now,
      attachments: attachments,
    );

    final int? targetIdBeforeSend = state.activeConversationId;
    int resolvedId = targetIdBeforeSend ?? _localTempConvoCounter--;
    List<ChatMessage> nextMessages = <ChatMessage>[
      ...state.activeMessages,
      userMsg,
    ];

    // Save conversation into history on first message without deleting earlier ones.
    List<ChatConversation> nextConversations =
        List<ChatConversation>.from(state.conversations);
    if (targetIdBeforeSend == null) {
      nextConversations.insert(
        0,
        ChatConversation(
          id: resolvedId,
          title: deriveConversationTitle(visibleText),
          createdAt: now,
          updatedAt: now,
          messages: nextMessages,
        ),
      );
    } else {
      nextConversations = _upsertConversation(
        nextConversations,
        matchId: resolvedId,
        messages: nextMessages,
        updatedAt: now,
      );
    }

    state = state.copyWith(
      activeConversationId: resolvedId,
      activeMessages: nextMessages,
      conversations: nextConversations,
      isSending: true,
    );

    ChatApiResponse reply = const ChatApiResponse(
      success: false,
      message: 'Failed to connect to the backend service.',
    );
    AutomationExecutionResult? execResult;

    try {
      String preferredThreadLang = 'en-IN';
      for (int i = nextMessages.length - 2; i >= 0; i--) {
        final ChatMessage prev = nextMessages[i];
        if (prev.isNotice) continue;
        final String? detectedFromContent =
            ChatApiService.detectLanguageFromText(prev.content);
        if (detectedFromContent != null) {
          preferredThreadLang = detectedFromContent;
          break;
        }
        if (prev.detectedLang != null && prev.detectedLang!.trim().isNotEmpty) {
          preferredThreadLang =
              ChatApiService.normalizeLanguageCode(prev.detectedLang);
          break;
        }
      }
      final String requestLang = ChatApiService.resolveRequestLanguage(
        apiPrompt,
        preferred: preferredThreadLang,
      );
      final ChatApiService api = ref.read(chatApiServiceProvider);
      api.setPreferredLanguage(requestLang);

      final int streamingAssistantId = _localMessageCounter++;
      bool hasStreamedBubble = false;

      if (attachments.isEmpty) {
        reply = await api.sendMessageStreaming(
          apiPrompt,
          conversationId: resolvedId > 0 ? resolvedId : null,
          history: history,
          onPartialText: (String partialMarkdown) {
            if (!state.isSending) return;
            final DateTime nowTick = DateTime.now();
            final ChatMessage streamingMsg = ChatMessage(
              id: streamingAssistantId,
              role: 'assistant',
              content: partialMarkdown,
              createdAt: nowTick,
            );
            final List<ChatMessage> updatedMsgs;
            if (!hasStreamedBubble) {
              hasStreamedBubble = true;
              updatedMsgs = <ChatMessage>[...nextMessages, streamingMsg];
            } else {
              updatedMsgs = state.activeMessages
                  .map(
                    (ChatMessage m) => m.id == streamingAssistantId
                        ? m.copyWith(content: partialMarkdown)
                        : m,
                  )
                  .toList();
            }
            if (state.activeConversationId == resolvedId) {
              state = state.copyWith(
                activeMessages: updatedMsgs,
                conversations: _upsertConversation(
                  state.conversations,
                  matchId: resolvedId,
                  messages: updatedMsgs,
                  updatedAt: nowTick,
                ),
              );
            }
          },
        );
      } else {
        final ChatAttachment singleFile = attachments.first;
        const Set<String> fileEndpointExts = <String>{
          'pdf',
          'txt',
          'md',
          'py',
          'php',
        };
        final bool useDirectFileEndpoint = attachments.length == 1 &&
            !singleFile.isImage &&
            singleFile.extension != null &&
            fileEndpointExts.contains(singleFile.extension!.toLowerCase());
        reply = useDirectFileEndpoint
            ? await api.sendChatFile(
                visibleText,
                file: singleFile,
                conversationId: resolvedId > 0 ? resolvedId : null,
                history: history,
              )
            : await api.sendMessageWithAttachments(
                visibleText,
                conversationId: resolvedId > 0 ? resolvedId : null,
                history: history,
                attachments: attachments,
              );
      }

      final String? explicitUserLang =
          ChatApiService.detectLanguageFromText(apiPrompt);
      final String? replyScriptLang =
          ChatApiService.detectLanguageFromText(reply.message);
      final String? backendLang =
          (reply.detectedLang != null && reply.detectedLang!.trim().isNotEmpty)
          ? ChatApiService.normalizeLanguageCode(reply.detectedLang)
          : null;
      final String resolvedReplyLang =
          explicitUserLang ??
          replyScriptLang ??
          (backendLang != null && backendLang != 'en-IN'
              ? backendLang
              : null) ??
          requestLang;
      ref
          .read(voiceLocaleProvider.notifier)
          .setLocale(NeoVoiceLocale.fromLanguageCode(resolvedReplyLang));

      final AgentActionModel? action = reply.action;
      if (action != null && !action.requiresApproval) {
        execResult =
            await ref.read(automationServiceProvider).executeAction(action);
      }

      final DateTime replyTime = DateTime.now();
      final bool hasDisambiguation =
          execResult != null &&
          execResult.needsDisambiguation &&
          execResult.pendingContactSelection != null;
      final int assistantMsgId =
          hasStreamedBubble ? streamingAssistantId : _localMessageCounter++;
      final ChatMessage assistantMsg = ChatMessage(
        id: assistantMsgId,
        role: 'assistant',
        content: hasDisambiguation ? execResult.message : reply.message,
        createdAt: replyTime,
        isNotice: !reply.success,
        isTunnelError: reply.isTunnelError,
        spokenReply: hasDisambiguation ? execResult.message : reply.spokenReply,
        detectedLang: reply.detectedLang,
        audioBase64: reply.audioBase64,
        action: action,
        actionStatus: execResult?.message,
        actionApproved: execResult?.executed ?? false,
        needsAccessibility: execResult?.requiresAccessibilitySetup ?? false,
        contactDisambiguation:
            hasDisambiguation ? execResult.pendingContactSelection : null,
      );

      final int currentActiveId = state.activeConversationId ?? resolvedId;
      final List<ChatMessage> enrichedMessages =
          reply.extractedExcerpts.isEmpty || attachments.isEmpty
              ? nextMessages
              : nextMessages.map((ChatMessage m) {
                  if (m.id != userMsg.id) return m;
                  final List<ChatAttachment> updatedAttachments =
                      m.attachments.map((ChatAttachment a) {
                    final Map<String, String>? matched = reply.extractedExcerpts
                        .cast<Map<String, String>?>()
                        .firstWhere(
                          (Map<String, String>? e) => e?['name'] == a.name,
                          orElse: () => null,
                        );
                    if (matched == null || (matched['excerpt'] ?? '').isEmpty) {
                      return a;
                    }
                    return ChatAttachment(
                      id: a.id,
                      name: a.name,
                      kind: a.kind,
                      extension: a.extension,
                      sizeBytes: a.sizeBytes,
                      path: a.path,
                      bytes: a.bytes,
                      textExcerpt: matched['excerpt'],
                    );
                  }).toList();
                  return m.copyWith(attachments: updatedAttachments);
                }).toList();

      final List<ChatMessage> completedMessages = <ChatMessage>[
        ...enrichedMessages,
        assistantMsg,
      ];

      final ChatConversation? serverConvo = reply.conversation;
      final int finalId = serverConvo?.id ?? resolvedId;

      List<ChatConversation> updatedList = List<ChatConversation>.from(
        state.conversations,
      );
      if (serverConvo != null) {
        updatedList.removeWhere(
          (ChatConversation c) => c.id == resolvedId || c.id == serverConvo.id,
        );
        updatedList.insert(
          0,
          serverConvo.copyWith(messages: completedMessages),
        );
      } else {
        updatedList = _upsertConversation(
          updatedList,
          matchId: resolvedId,
          messages: completedMessages,
          updatedAt: replyTime,
        );
      }

      final bool stillViewingThisThread = currentActiveId == resolvedId;
      state = state.copyWith(
        activeConversationId:
            stillViewingThisThread ? finalId : state.activeConversationId,
        activeMessages:
            stillViewingThisThread ? completedMessages : state.activeMessages,
        conversations: updatedList,
        isSending: false,
        pendingDisambiguation: stillViewingThisThread && hasDisambiguation
            ? execResult.pendingContactSelection
            : null,
        pendingDisambiguationMessageId:
            stillViewingThisThread && hasDisambiguation ? assistantMsgId : null,
      );

      return (reply: reply, execution: execResult);
    } catch (error) {
      final DateTime replyTime = DateTime.now();
      final ChatMessage errorMsg = ChatMessage(
        id: _localMessageCounter++,
        role: 'assistant',
        content: 'Request error: $error',
        createdAt: replyTime,
        isNotice: true,
      );
      final List<ChatMessage> failedMessages = <ChatMessage>[
        ...nextMessages,
        errorMsg,
      ];
      state = state.copyWith(
        activeMessages: state.activeConversationId == resolvedId
            ? failedMessages
            : state.activeMessages,
        conversations: _upsertConversation(
          state.conversations,
          matchId: resolvedId,
          messages: failedMessages,
          updatedAt: replyTime,
        ),
        isSending: false,
      );
      return null;
    } finally {
      if (state.isSending) {
        state = state.copyWith(isSending: false);
      }
    }
  }

  /// Regenerates a reply by finding the closest preceding user prompt before [assistantMessageId].
  Future<({ChatApiResponse reply, AutomationExecutionResult? execution})?>
      regenerateResponse(int assistantMessageId) async {
    if (state.isSending) {
      return null;
    }
    final int idx = state.activeMessages
        .indexWhere((ChatMessage m) => m.id == assistantMessageId);
    if (idx <= 0) {
      return null;
    }
    ChatMessage? precedingUser;
    for (int i = idx - 1; i >= 0; i--) {
      if (state.activeMessages[i].isUser) {
        precedingUser = state.activeMessages[i];
        break;
      }
    }
    if (precedingUser == null) {
      return null;
    }
    return sendTurn(
      precedingUser.content,
      attachments: precedingUser.attachments,
    );
  }

  String _composeApiPrompt(
    String visibleText,
    List<ChatAttachment> attachments,
  ) {
    if (attachments.isEmpty) {
      return visibleText;
    }
    final StringBuffer buffer = StringBuffer(visibleText);
    for (final ChatAttachment file in attachments) {
      final String sizePart =
          file.formattedSize.isEmpty ? '' : ', ${file.formattedSize}';
      buffer.write('\n\n[Attached ${file.kind.name}: ${file.name}$sizePart]');
      final String? excerpt = file.textExcerpt?.trim();
      if (excerpt != null && excerpt.isNotEmpty) {
        buffer.write('\nContent excerpt:\n$excerpt');
      }
    }
    return buffer.toString();
  }

  Future<({ChatApiResponse reply, AutomationExecutionResult? execution})?>
      _handlePendingContactFollowUp(
    String userText,
    PendingContactSelection pending,
  ) async {
    final DateTime now = DateTime.now();
    final int? disambigMsgId = state.pendingDisambiguationMessageId;
    final ContactFollowUpResolution decision =
        NeoActionHandler.resolveContactSelectionInput(
      userText,
      pending.matches,
    );

    final ChatMessage userMsg = ChatMessage(
      id: _localMessageCounter++,
      role: 'user',
      content: userText,
      createdAt: now,
    );

    if (decision.isCancel) {
      final List<ChatMessage> updated = state.activeMessages.map((ChatMessage m) {
        return m.id == disambigMsgId
            ? m.copyWith(disambiguationCancelled: true)
            : m;
      }).toList()
        ..add(userMsg)
        ..add(
          ChatMessage(
            id: _localMessageCounter++,
            role: 'assistant',
            content: 'Cancelled. No action was run.',
            createdAt: DateTime.now(),
          ),
        );
      state = state.copyWith(
        activeMessages: updated,
        pendingDisambiguation: null,
        pendingDisambiguationMessageId: null,
      );
      return (
        reply: const ChatApiResponse(
          success: true,
          message: 'Cancelled. No action was run.',
        ),
        execution: const AutomationExecutionResult(
          executed: false,
          message: 'Cancelled. No action was run.',
        ),
      );
    }

    if (decision.selected == null) {
      final String listLabel = pending.matches
          .asMap()
          .entries
          .map((MapEntry<int, NeoContactCandidate> e) =>
              '${e.key + 1}. ${e.value.displayName}')
          .join(', ');
      final String clarification =
          'Please pick one of the matching contacts ($listLabel), say/type the number, or tap Cancel.';
      final List<ChatMessage> updated = <ChatMessage>[
        ...state.activeMessages,
        userMsg,
        ChatMessage(
          id: _localMessageCounter++,
          role: 'assistant',
          content: clarification,
          createdAt: DateTime.now(),
        ),
      ];
      state = state.copyWith(activeMessages: updated);
      return (
        reply: ChatApiResponse(success: true, message: clarification),
        execution: AutomationExecutionResult(
          executed: false,
          needsDisambiguation: true,
          pendingContactSelection: pending,
          message: clarification,
        ),
      );
    }

    final NeoContactCandidate chosen = decision.selected!;
    final AutomationExecutionResult exec = await ref
        .read(automationServiceProvider)
        .executeSelectedContactAction(pending, chosen);

    final List<ChatMessage> updated = state.activeMessages.map((ChatMessage m) {
      return m.id == disambigMsgId
          ? m.copyWith(
              selectedContactName: chosen.displayName,
              actionApproved: exec.executed,
              actionStatus: exec.message,
            )
          : m;
    }).toList()
      ..add(userMsg)
      ..add(
        ChatMessage(
          id: _localMessageCounter++,
          role: 'assistant',
          content: exec.message,
          createdAt: DateTime.now(),
        ),
      );

    state = state.copyWith(
      activeMessages: updated,
      pendingDisambiguation: null,
      pendingDisambiguationMessageId: null,
    );
    return (
      reply: ChatApiResponse(success: true, message: exec.message),
      execution: exec,
    );
  }

  /// Resolves pending contact disambiguation via card tap.
  Future<AutomationExecutionResult?> selectDisambiguatedContact(
    int messageId,
    NeoContactCandidate candidate,
  ) async {
    final ChatMessage? target = state.activeMessages
        .cast<ChatMessage?>()
        .firstWhere((ChatMessage? m) => m?.id == messageId, orElse: () => null);
    final PendingContactSelection? pending =
        target?.contactDisambiguation ?? state.pendingDisambiguation;
    if (pending == null) {
      return null;
    }

    final AutomationExecutionResult exec = await ref
        .read(automationServiceProvider)
        .executeSelectedContactAction(pending, candidate);

    final List<ChatMessage> updated = state.activeMessages.map((ChatMessage m) {
      if (m.id == messageId) {
        return m.copyWith(
          selectedContactName: candidate.displayName,
          actionApproved: exec.executed,
          actionStatus: exec.message,
        );
      }
      return m;
    }).toList()
      ..add(
        ChatMessage(
          id: _localMessageCounter++,
          role: 'assistant',
          content: exec.message,
          createdAt: DateTime.now(),
        ),
      );

    state = state.copyWith(
      activeMessages: updated,
      pendingDisambiguation: null,
      pendingDisambiguationMessageId: null,
    );
    return exec;
  }

  /// Cancels an active contact disambiguation card cleanly.
  void cancelDisambiguatedContact(int messageId) {
    final List<ChatMessage> updated = state.activeMessages.map((ChatMessage m) {
      return m.id == messageId
          ? m.copyWith(disambiguationCancelled: true)
          : m;
    }).toList()
      ..add(
        ChatMessage(
          id: _localMessageCounter++,
          role: 'assistant',
          content: 'Cancelled. No action was run.',
          createdAt: DateTime.now(),
        ),
      );
    state = state.copyWith(
      activeMessages: updated,
      pendingDisambiguation: null,
      pendingDisambiguationMessageId: null,
    );
  }

  Future<AutomationExecutionResult?> approveMessageAction(int messageId) async {
    final ChatMessage? target = state.activeMessages
        .cast<ChatMessage?>()
        .firstWhere((ChatMessage? m) => m?.id == messageId, orElse: () => null);
    final AgentActionModel? action = target?.action;
    if (target == null || action == null) {
      return null;
    }
    final AutomationExecutionResult exec = await ref
        .read(automationServiceProvider)
        .executeAction(action, userApproved: true);

    if (exec.needsDisambiguation && exec.pendingContactSelection != null) {
      final int promptMsgId = _localMessageCounter++;
      final List<ChatMessage> updated = <ChatMessage>[
        ...state.activeMessages,
        ChatMessage(
          id: promptMsgId,
          role: 'assistant',
          content: exec.message,
          createdAt: DateTime.now(),
          contactDisambiguation: exec.pendingContactSelection,
        ),
      ];
      state = state.copyWith(
        activeMessages: updated,
        pendingDisambiguation: exec.pendingContactSelection,
        pendingDisambiguationMessageId: promptMsgId,
      );
      return exec;
    }

    _updateMessageById(
      messageId,
      target.copyWith(
        actionApproved: exec.executed,
        actionStatus: exec.message,
        needsAccessibility: exec.requiresAccessibilitySetup,
      ),
    );
    return exec;
  }

  Future<void> rejectMessageAction(int messageId) async {
    final ChatMessage? target = state.activeMessages
        .cast<ChatMessage?>()
        .firstWhere((ChatMessage? m) => m?.id == messageId, orElse: () => null);
    final AgentActionModel? action = target?.action;
    if (target == null || action == null) {
      return;
    }
    await ref.read(automationServiceProvider).rejectAction(action);
    _updateMessageById(
      messageId,
      target.copyWith(
        actionRejected: true,
        actionStatus: 'Action cancelled.',
      ),
    );
  }

  void _updateMessageById(int messageId, ChatMessage replacement) {
    final List<ChatMessage> updated = state.activeMessages
        .map((ChatMessage m) => m.id == messageId ? replacement : m)
        .toList();
    state = state.copyWith(activeMessages: updated);
  }

  /// Renames a conversation in local state and persists via PHP when synced.
  Future<bool> renameConversation(int id, String rawTitle) async {
    final String title = rawTitle.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (title.isEmpty) {
      return false;
    }

    final List<ChatConversation> previous = state.conversations;
    state = state.copyWith(
      conversations: state.conversations
          .map(
            (ChatConversation c) => c.id == id ? c.copyWith(title: title) : c,
          )
          .toList(),
    );

    if (id <= 0) {
      return true;
    }

    try {
      final ChatConversation? updated =
          await ref.read(chatApiServiceProvider).renameConversation(id, title);
      if (updated != null) {
        state = state.copyWith(
          conversations: state.conversations
              .map(
                (ChatConversation c) => c.id == id
                    ? updated.copyWith(messages: c.messages)
                    : c,
              )
              .toList(),
        );
        return true;
      }
      state = state.copyWith(conversations: previous);
      return false;
    } catch (_) {
      state = state.copyWith(conversations: previous);
      return false;
    }
  }

  /// Deletes a conversation from local state and PHP/MySQL when synced.
  Future<bool> deleteConversation(int id) async {
    final List<ChatConversation> previous = state.conversations;
    final int? previousActive = state.activeConversationId;
    final List<ChatMessage> previousMsgs = state.activeMessages;

    final List<ChatConversation> filtered =
        state.conversations.where((ChatConversation c) => c.id != id).toList();
    final bool deletedActive = state.activeConversationId == id;

    state = state.copyWith(
      conversations: filtered,
      activeConversationId: deletedActive ? null : state.activeConversationId,
      activeMessages:
          deletedActive ? const <ChatMessage>[] : state.activeMessages,
      selectedSection:
          deletedActive ? ChatNavSection.newChat : state.selectedSection,
    );

    if (id <= 0) {
      return true;
    }

    try {
      final bool ok =
          await ref.read(chatApiServiceProvider).deleteConversation(id);
      if (!ok) {
        state = state.copyWith(
          conversations: previous,
          activeConversationId: previousActive,
          activeMessages: previousMsgs,
        );
      }
      return ok;
    } catch (_) {
      state = state.copyWith(
        conversations: previous,
        activeConversationId: previousActive,
        activeMessages: previousMsgs,
      );
      return false;
    }
  }

  List<ChatConversation> _upsertConversation(
    List<ChatConversation> list, {
    required int matchId,
    required List<ChatMessage> messages,
    required DateTime updatedAt,
  }) {
    final int idx = list.indexWhere((ChatConversation c) => c.id == matchId);
    if (idx < 0) {
      return list;
    }
    final ChatConversation updated = list[idx].copyWith(
      messages: messages,
      updatedAt: updatedAt,
    );
    final List<ChatConversation> copy = List<ChatConversation>.from(list)
      ..removeAt(idx)
      ..insert(0, updated);
    return copy;
  }
}

final chatProvider = NotifierProvider<ChatNotifier, ChatState>(
  ChatNotifier.new,
);
