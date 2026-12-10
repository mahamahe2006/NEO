import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/api_config.dart';
import '../../core/constants/neo_constants.dart';
import '../../core/services/dio_client.dart';
import '../../core/services/permission_service.dart';
import '../../core/services/secure_storage_service.dart';
import '../../features/smart_widgets/smart_widget_models.dart';
import '../../models/conversation.dart';
import '../../models/health_status.dart';
import '../../services/api_service.dart';
import '../models/neo_models.dart';

// ---------------------------------------------------------------------------
// Core Services & Backend Health
// ---------------------------------------------------------------------------

final apiServiceProvider = Provider<ApiService>((Ref ref) => const ApiService());

class BackendUrlNotifier extends Notifier<String> {
  @override
  String build() => ApiConfig.baseUrl;

  bool setUrl(String rawUrl) {
    final String normalized = ApiConfig.normalizeBaseUrl(rawUrl);
    if (!ApiConfig.isValidBaseUrl(normalized)) {
      return false;
    }
    state = normalized;
    return true;
  }
}

final backendUrlProvider = NotifierProvider<BackendUrlNotifier, String>(
  BackendUrlNotifier.new,
);

class BackendHealthNotifier extends Notifier<HealthCheckResult> {
  @override
  HealthCheckResult build() => const HealthCheckResult.initial();

  Future<void> refresh() async {
    if (state.state == BackendHealthState.checking) {
      return;
    }
    final String baseUrl = ref.read(backendUrlProvider);
    state = HealthCheckResult(
      state: BackendHealthState.checking,
      serverStatus: 'checking...',
      databaseStatus: 'checking...',
      message: 'Contacting ${ApiConfig.healthUriFor(baseUrl)}...',
      checkedAt: DateTime.now(),
    );
    state = await ref.read(apiServiceProvider).checkHealth(baseUrl);
  }

  Future<bool> updateUrlAndCheck(String rawUrl) async {
    final bool ok = ref.read(backendUrlProvider.notifier).setUrl(rawUrl);
    if (!ok) {
      return false;
    }
    await refresh();
    return true;
  }
}

final backendHealthProvider =
    NotifierProvider<BackendHealthNotifier, HealthCheckResult>(
  BackendHealthNotifier.new,
);

final dioClientProvider = Provider<DioClient>((Ref ref) => DioClient());

final secureStorageProvider = Provider<SecureStorageService>(
  (Ref ref) => SecureStorageService(),
);

final permissionServiceProvider = Provider<PermissionService>(
  (Ref ref) => const PermissionService(),
);

// ---------------------------------------------------------------------------
// Theme & Language
// ---------------------------------------------------------------------------

class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => ThemeMode.dark;

  void setThemeMode(ThemeMode mode) => state = mode;
}

final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(
  ThemeModeNotifier.new,
);

class LanguageNotifier extends Notifier<NeoLanguage> {
  @override
  NeoLanguage build() => NeoLanguage.english;

  void setLanguage(NeoLanguage language) => state = language;
}

final languageProvider = NotifierProvider<LanguageNotifier, NeoLanguage>(
  LanguageNotifier.new,
);

// ---------------------------------------------------------------------------
// Auth & Session UI State
// ---------------------------------------------------------------------------

class AuthSessionState {
  const AuthSessionState({
    this.isAuthenticated = false,
    this.isGuestMode = false,
    this.displayName = 'Personal Session',
    this.email = '',
    this.isSubmitting = false,
    this.infoMessage,
    this.errorMessage,
  });

  final bool isAuthenticated;
  final bool isGuestMode;
  final String displayName;
  final String email;
  final bool isSubmitting;
  final String? infoMessage;
  final String? errorMessage;

  AuthSessionState copyWith({
    bool? isAuthenticated,
    bool? isGuestMode,
    String? displayName,
    String? email,
    bool? isSubmitting,
    String? infoMessage,
    String? errorMessage,
    bool clearNotices = false,
  }) {
    return AuthSessionState(
      isAuthenticated: isAuthenticated ?? this.isAuthenticated,
      isGuestMode: isGuestMode ?? this.isGuestMode,
      displayName: displayName ?? this.displayName,
      email: email ?? this.email,
      isSubmitting: isSubmitting ?? this.isSubmitting,
      infoMessage: clearNotices ? null : (infoMessage ?? this.infoMessage),
      errorMessage: clearNotices ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

class AuthNotifier extends Notifier<AuthSessionState> {
  @override
  AuthSessionState build() => const AuthSessionState();

  void enterLocalUiPreview() {
    state = const AuthSessionState(
      isAuthenticated: false,
      isGuestMode: true,
      displayName: 'Local UI Preview',
      infoMessage: 'Signed out — running in honest local UI preview mode.',
    );
  }

  Future<void> signIn({
    required String email,
    required String password,
  }) async {
    state = state.copyWith(isSubmitting: true, clearNotices: true);
    await Future<void>.delayed(const Duration(milliseconds: 250));
    state = state.copyWith(
      isSubmitting: false,
      errorMessage:
          'Authentication backend is not connected yet. Use "Continue in Local UI Preview" to explore all screens without fake credentials.',
    );
  }

  Future<void> register({
    required String name,
    required String email,
    required String password,
  }) async {
    state = state.copyWith(isSubmitting: true, clearNotices: true);
    await Future<void>.delayed(const Duration(milliseconds: 250));
    state = state.copyWith(
      isSubmitting: false,
      errorMessage:
          'Registration endpoint is not connected yet. No account was created.',
    );
  }

  Future<void> requestPasswordReset({required String email}) async {
    state = state.copyWith(isSubmitting: true, clearNotices: true);
    await Future<void>.delayed(const Duration(milliseconds: 250));
    state = state.copyWith(
      isSubmitting: false,
      infoMessage:
          'Password reset requires the live PHP auth API. No email was sent in UI-only mode.',
    );
  }

  Future<void> signOut() async {
    await ref.read(secureStorageProvider).clearSession();
    state = const AuthSessionState(isGuestMode: false);
  }
}

final authProvider = NotifierProvider<AuthNotifier, AuthSessionState>(
  AuthNotifier.new,
);

// ---------------------------------------------------------------------------
// Chat & Smart Contextual Widgets
// ---------------------------------------------------------------------------

class ChatState {
  const ChatState({
    this.threads = const <NeoConversationThread>[],
    this.activeThreadId,
    this.draftPrompt = '',
    this.isGenerating = false,
  });

  final List<NeoConversationThread> threads;
  final String? activeThreadId;
  final String draftPrompt;
  final bool isGenerating;

  NeoConversationThread? get activeThread {
    if (activeThreadId == null) {
      return null;
    }
    for (final NeoConversationThread t in threads) {
      if (t.id == activeThreadId) {
        return t;
      }
    }
    return null;
  }

  List<NeoConversationThread> get sortedThreads {
    final List<NeoConversationThread> copy = List<NeoConversationThread>.from(threads);
    copy.sort((NeoConversationThread a, NeoConversationThread b) {
      if (a.isPinned != b.isPinned) {
        return a.isPinned ? -1 : 1;
      }
      return b.updatedAt.compareTo(a.updatedAt);
    });
    return copy;
  }

  ChatState copyWith({
    List<NeoConversationThread>? threads,
    String? activeThreadId,
    bool clearActiveThread = false,
    String? draftPrompt,
    bool? isGenerating,
  }) {
    return ChatState(
      threads: threads ?? this.threads,
      activeThreadId:
          clearActiveThread ? null : (activeThreadId ?? this.activeThreadId),
      draftPrompt: draftPrompt ?? this.draftPrompt,
      isGenerating: isGenerating ?? this.isGenerating,
    );
  }
}

class ChatNotifier extends Notifier<ChatState> {
  int _activeRequestToken = 0;

  @override
  ChatState build() => const ChatState();

  void startNewConversation({String draft = ''}) {
    stopGeneration();
    state = state.copyWith(clearActiveThread: true, draftPrompt: draft);
  }

  void openConversation(String id) {
    stopGeneration();
    state = state.copyWith(activeThreadId: id, draftPrompt: '');
  }

  void clearDraft() {
    if (state.draftPrompt.isNotEmpty) {
      state = state.copyWith(draftPrompt: '');
    }
  }

  void stopGeneration() {
    _activeRequestToken++;
    if (!state.isGenerating) {
      return;
    }
    final NeoConversationThread? active = state.activeThread;
    if (active != null) {
      final List<NeoChatMessage> finalized = active.messages.map((NeoChatMessage m) {
        if (m.isStreaming && m.content.isEmpty) {
          return m.copyWith(
            content: 'Generation stopped.',
            isStreaming: false,
          );
        }
        return m.isStreaming ? m.copyWith(isStreaming: false) : m;
      }).toList();
      _replaceThread(active.copyWith(messages: finalized));
    }
    state = state.copyWith(isGenerating: false);
  }

  void toggleReadAloud(String messageId) {
    final NeoConversationThread? active = state.activeThread;
    if (active == null) {
      return;
    }
    final List<NeoChatMessage> updated = active.messages.map((NeoChatMessage m) {
      if (m.id == messageId) {
        return m.copyWith(isSpeaking: !m.isSpeaking);
      }
      return m.isSpeaking ? m.copyWith(isSpeaking: false) : m;
    }).toList();
    _replaceThread(active.copyWith(messages: updated));
  }

  void togglePin(String id) {
    for (final NeoConversationThread t in state.threads) {
      if (t.id == id) {
        _replaceThread(t.copyWith(isPinned: !t.isPinned));
        return;
      }
    }
  }

  void renameConversation(String id, String title) {
    final String trimmed = title.trim();
    if (trimmed.isEmpty) {
      return;
    }
    for (final NeoConversationThread t in state.threads) {
      if (t.id == id) {
        _replaceThread(t.copyWith(title: trimmed, updatedAt: DateTime.now()));
        return;
      }
    }
  }

  void deleteConversation(String id) {
    final List<NeoConversationThread> next =
        state.threads.where((NeoConversationThread t) => t.id != id).toList();
    state = state.copyWith(
      threads: next,
      clearActiveThread: state.activeThreadId == id,
    );
  }

  void clearAll() {
    stopGeneration();
    state = const ChatState();
  }

  Future<void> submitMessage(String rawText) async {
    final String trimmed = rawText.trim();
    if (trimmed.isEmpty || state.isGenerating) {
      return;
    }

    final NeoLanguage lang = ref.read(languageProvider);
    final DateTime now = DateTime.now();
    final NeoChatMessage userMsg = NeoChatMessage(
      id: 'msg_${now.microsecondsSinceEpoch}_u',
      role: MessageRole.user,
      content: trimmed,
      createdAt: now,
    );

    final List<Map<String, String>> history = _buildHistoryPayload(
      state.activeThread?.messages ?? const <NeoChatMessage>[],
    );

    final String placeholderId = 'msg_${now.microsecondsSinceEpoch}_a';
    final NeoChatMessage placeholder = NeoChatMessage(
      id: placeholderId,
      role: MessageRole.assistant,
      content: '',
      createdAt: now,
      isStreaming: true,
      sourceLabel: 'NEO AI • ${lang.shortCode}',
    );

    String threadId;
    if (state.activeThreadId == null) {
      final String title =
          trimmed.length > 38 ? '${trimmed.substring(0, 38)}...' : trimmed;
      final NeoConversationThread created = NeoConversationThread(
        id: 'conv_${now.microsecondsSinceEpoch}',
        title: title,
        language: lang,
        messages: <NeoChatMessage>[userMsg, placeholder],
        createdAt: now,
        updatedAt: now,
      );
      threadId = created.id;
      state = state.copyWith(
        threads: <NeoConversationThread>[...state.threads, created],
        activeThreadId: created.id,
        draftPrompt: '',
        isGenerating: true,
      );
    } else {
      final NeoConversationThread active = state.activeThread!;
      threadId = active.id;
      _replaceThread(
        active.copyWith(
          messages: <NeoChatMessage>[...active.messages, userMsg, placeholder],
          updatedAt: now,
        ),
      );
      state = state.copyWith(draftPrompt: '', isGenerating: true);
    }

    await _dispatchToBackend(
      threadId: threadId,
      placeholderId: placeholderId,
      prompt: trimmed,
      history: history,
      lang: lang,
    );
  }

  Future<void> regenerateLastResponse() async {
    final NeoConversationThread? active = state.activeThread;
    if (active == null || state.isGenerating) {
      return;
    }

    final int lastUserIndex = active.messages.lastIndexWhere(
      (NeoChatMessage m) => m.role == MessageRole.user,
    );
    if (lastUserIndex == -1) {
      return;
    }

    final NeoChatMessage lastUserMsg = active.messages[lastUserIndex];
    final List<Map<String, String>> history = _buildHistoryPayload(
      active.messages.sublist(0, lastUserIndex),
    );
    final NeoLanguage lang = ref.read(languageProvider);
    final String placeholderId =
        'msg_${DateTime.now().microsecondsSinceEpoch}_a';
    final NeoChatMessage placeholder = NeoChatMessage(
      id: placeholderId,
      role: MessageRole.assistant,
      content: '',
      createdAt: DateTime.now(),
      isStreaming: true,
      sourceLabel: 'NEO AI • ${lang.shortCode}',
    );

    _replaceThread(
      active.copyWith(
        messages: <NeoChatMessage>[
          ...active.messages.sublist(0, lastUserIndex + 1),
          placeholder,
        ],
        updatedAt: DateTime.now(),
      ),
    );
    state = state.copyWith(isGenerating: true);

    await _dispatchToBackend(
      threadId: active.id,
      placeholderId: placeholderId,
      prompt: lastUserMsg.content,
      history: history,
      lang: lang,
    );
  }

  Future<void> selectChoiceOption(String messageId, ChoiceOption option) async {
    final NeoConversationThread? active = state.activeThread;
    if (active == null || state.isGenerating) {
      return;
    }

    final List<NeoChatMessage> updated = active.messages.map((NeoChatMessage m) {
      if (m.id == messageId && m.choiceCard != null) {
        return m.copyWith(
          choiceCard: m.choiceCard!.copyWith(selectedValue: option.value),
        );
      }
      return m;
    }).toList();

    _replaceThread(active.copyWith(messages: updated));
    await submitMessage(option.label);
  }

  List<Map<String, String>> _buildHistoryPayload(List<NeoChatMessage> messages) {
    final List<Map<String, String>> turns = <Map<String, String>>[];
    for (final NeoChatMessage m in messages) {
      if (m.role == MessageRole.user && m.content.trim().isNotEmpty) {
        turns.add(<String, String>{'role': 'user', 'content': m.content});
      } else if (m.role == MessageRole.assistant &&
          !m.isStreaming &&
          m.content.trim().isNotEmpty) {
        turns.add(<String, String>{'role': 'assistant', 'content': m.content});
      }
    }
    if (turns.length > 12) {
      return turns.sublist(turns.length - 12);
    }
    return turns;
  }

  Future<void> _dispatchToBackend({
    required String threadId,
    required String placeholderId,
    required String prompt,
    required List<Map<String, String>> history,
    required NeoLanguage lang,
  }) async {
    final int requestToken = ++_activeRequestToken;
    final String baseUrl = ref.read(backendUrlProvider);

    String content;
    String sourceLabel;
    MessageRole resolvedRole = MessageRole.assistant;

    try {
      content = await ref.read(apiServiceProvider).sendChatMessage(
            message: prompt,
            history: history,
            baseUrl: baseUrl,
          );
      sourceLabel = 'NEO AI • ${lang.shortCode}';
    } catch (error) {
      resolvedRole = MessageRole.systemNotice;
      sourceLabel = 'Connection Notice';
      content = error.toString().replaceFirst('Exception: ', '');
    }

    if (requestToken != _activeRequestToken) {
      return;
    }

    final NeoConversationThread? current = _findThread(threadId);
    if (current == null) {
      state = state.copyWith(isGenerating: false);
      return;
    }

    final List<NeoChatMessage> updatedMessages = current.messages.map((NeoChatMessage m) {
      if (m.id != placeholderId) {
        return m;
      }
      return NeoChatMessage(
        id: m.id,
        role: resolvedRole,
        content: content,
        createdAt: DateTime.now(),
        isStreaming: false,
        sourceLabel: sourceLabel,
      );
    }).toList();

    _replaceThread(
      current.copyWith(
        messages: updatedMessages,
        updatedAt: DateTime.now(),
      ),
    );
    state = state.copyWith(isGenerating: false);
  }

  NeoConversationThread? _findThread(String id) {
    for (final NeoConversationThread t in state.threads) {
      if (t.id == id) {
        return t;
      }
    }
    return null;
  }

  void _replaceThread(NeoConversationThread updated) {
    final List<NeoConversationThread> next = state.threads.map((NeoConversationThread t) {
      return t.id == updated.id ? updated : t;
    }).toList();
    state = state.copyWith(threads: next);
  }
}

final chatProvider = NotifierProvider<ChatNotifier, ChatState>(ChatNotifier.new);

// ---------------------------------------------------------------------------
// 6-State Voice Assistant
// ---------------------------------------------------------------------------

class VoiceSessionState {
  const VoiceSessionState({
    this.status = VoiceSessionStatus.idle,
    this.isMuted = false,
    this.transcribedSpeech = '',
    this.assistantResponse = '',
    this.errorMessage,
    this.micPermission = NeoPermissionState.unknown,
  });

  final VoiceSessionStatus status;
  final bool isMuted;
  final String transcribedSpeech;
  final String assistantResponse;
  final String? errorMessage;
  final NeoPermissionState micPermission;

  VoiceSessionState copyWith({
    VoiceSessionStatus? status,
    bool? isMuted,
    String? transcribedSpeech,
    String? assistantResponse,
    String? errorMessage,
    NeoPermissionState? micPermission,
  }) {
    return VoiceSessionState(
      status: status ?? this.status,
      isMuted: isMuted ?? this.isMuted,
      transcribedSpeech: transcribedSpeech ?? this.transcribedSpeech,
      assistantResponse: assistantResponse ?? this.assistantResponse,
      errorMessage: errorMessage,
      micPermission: micPermission ?? this.micPermission,
    );
  }
}

class VoiceNotifier extends Notifier<VoiceSessionState> {
  @override
  VoiceSessionState build() => const VoiceSessionState();

  Future<void> startListening() async {
    final NeoPermissionState permission =
        await ref.read(permissionServiceProvider).requestMicrophone();
    if (permission == NeoPermissionState.denied ||
        permission == NeoPermissionState.permanentlyDenied) {
      state = state.copyWith(
        status: VoiceSessionStatus.error,
        micPermission: permission,
        errorMessage:
            'Microphone permission is required for voice capture. Enable it in device settings.',
      );
      return;
    }

    state = state.copyWith(
      status: VoiceSessionStatus.listening,
      micPermission: permission,
      transcribedSpeech: '',
      assistantResponse: '',
      errorMessage: null,
    );
  }

  void setStatusPreview(VoiceSessionStatus nextStatus) {
    final NeoLanguage lang = ref.read(languageProvider);
    final String sampleSpeech = switch (lang) {
      NeoLanguage.tamil => 'இன்றைய கூட்டங்களைப் பற்றி கூறு',
      NeoLanguage.tanglish => 'Innaiku meetings enna irukku nu sollu',
      NeoLanguage.english => 'What is on my schedule today?',
    };
    final String sampleReply = switch (lang) {
      NeoLanguage.tamil =>
        'குரல் மாதிரி நிலை காட்டப்படுகிறது. நேரடி பேச்சு அங்கீகாரம் மற்றும் Qwen2.5 சேவை இன்னும் இணைக்கப்படவில்லை.',
      NeoLanguage.tanglish =>
        'Voice UI state preview active. Live speech engine & Qwen2.5 backend innum connect aagala.',
      NeoLanguage.english =>
        'Voice state preview active. Real audio transcription and speech synthesis will run once the voice & AI services are connected.',
    };

    state = switch (nextStatus) {
      VoiceSessionStatus.idle => const VoiceSessionState(),
      VoiceSessionStatus.listening => state.copyWith(
          status: VoiceSessionStatus.listening,
          transcribedSpeech: '',
          assistantResponse: '',
          errorMessage: null,
        ),
      VoiceSessionStatus.processing => state.copyWith(
          status: VoiceSessionStatus.processing,
          transcribedSpeech: sampleSpeech,
          errorMessage: null,
        ),
      VoiceSessionStatus.responding => state.copyWith(
          status: VoiceSessionStatus.responding,
          transcribedSpeech: sampleSpeech,
          assistantResponse: sampleReply,
          errorMessage: null,
        ),
      VoiceSessionStatus.speaking => state.copyWith(
          status: VoiceSessionStatus.speaking,
          transcribedSpeech: sampleSpeech,
          assistantResponse: sampleReply,
          errorMessage: null,
        ),
      VoiceSessionStatus.error => state.copyWith(
          status: VoiceSessionStatus.error,
          errorMessage:
              'Audio pipeline not connected in UI-only mode. Check microphone permission or backend configuration.',
        ),
    };
  }

  void toggleMute() {
    state = state.copyWith(isMuted: !state.isMuted);
  }

  void stopSession() {
    state = state.copyWith(
      status: VoiceSessionStatus.idle,
      isMuted: false,
      errorMessage: null,
    );
  }
}

final voiceProvider = NotifierProvider<VoiceNotifier, VoiceSessionState>(
  VoiceNotifier.new,
);

// ---------------------------------------------------------------------------
// Smart Search
// ---------------------------------------------------------------------------

class SearchState {
  const SearchState({
    this.query = '',
    this.category = SearchCategory.web,
    this.recentSearches = const <String>[],
    this.isSearching = false,
    this.hasSearched = false,
    this.sortFilter = 'Relevance',
    this.languageFilter = 'Match App Language',
  });

  final String query;
  final SearchCategory category;
  final List<String> recentSearches;
  final bool isSearching;
  final bool hasSearched;
  final String sortFilter;
  final String languageFilter;

  SearchState copyWith({
    String? query,
    SearchCategory? category,
    List<String>? recentSearches,
    bool? isSearching,
    bool? hasSearched,
    String? sortFilter,
    String? languageFilter,
  }) {
    return SearchState(
      query: query ?? this.query,
      category: category ?? this.category,
      recentSearches: recentSearches ?? this.recentSearches,
      isSearching: isSearching ?? this.isSearching,
      hasSearched: hasSearched ?? this.hasSearched,
      sortFilter: sortFilter ?? this.sortFilter,
      languageFilter: languageFilter ?? this.languageFilter,
    );
  }
}

class SearchNotifier extends Notifier<SearchState> {
  @override
  SearchState build() => const SearchState();

  void selectCategory(SearchCategory category) {
    state = state.copyWith(category: category);
  }

  void setFilters({String? sortFilter, String? languageFilter}) {
    state = state.copyWith(
      sortFilter: sortFilter ?? state.sortFilter,
      languageFilter: languageFilter ?? state.languageFilter,
    );
  }

  Future<void> runSearch(String rawQuery) async {
    final String trimmed = rawQuery.trim();
    if (trimmed.isEmpty) {
      return;
    }

    final List<String> nextRecent = <String>[
      trimmed,
      ...state.recentSearches.where((String item) => item != trimmed),
    ].take(6).toList();

    state = state.copyWith(
      query: trimmed,
      recentSearches: nextRecent,
      isSearching: true,
      hasSearched: true,
    );

    await Future<void>.delayed(const Duration(milliseconds: 350));
    state = state.copyWith(isSearching: false);
  }

  void clearSearch() {
    state = state.copyWith(
      query: '',
      isSearching: false,
      hasSearched: false,
    );
  }
}

final searchProvider = NotifierProvider<SearchNotifier, SearchState>(
  SearchNotifier.new,
);

// ---------------------------------------------------------------------------
// Automations & Automation History
// ---------------------------------------------------------------------------

class AutomationState {
  const AutomationState({
    required this.categories,
    this.tasks = const <AutomationTaskRecord>[],
  });

  final List<AutomationCategoryState> categories;
  final List<AutomationTaskRecord> tasks;

  AutomationState copyWith({
    List<AutomationCategoryState>? categories,
    List<AutomationTaskRecord>? tasks,
  }) {
    return AutomationState(
      categories: categories ?? this.categories,
      tasks: tasks ?? this.tasks,
    );
  }
}

class AutomationNotifier extends Notifier<AutomationState> {
  @override
  AutomationState build() {
    return AutomationState(
      categories: NeoConstants.automationCategories
          .map((AutomationCategoryMeta meta) => AutomationCategoryState(meta: meta))
          .toList(),
    );
  }

  Future<void> toggleCategory(String id, bool enabled) async {
    final List<AutomationCategoryState> next = <AutomationCategoryState>[];
    for (final AutomationCategoryState item in state.categories) {
      if (item.meta.id != id) {
        next.add(item);
        continue;
      }

      NeoPermissionState perm = item.permissionState;
      if (enabled && item.meta.requiresDevicePermission) {
        final PermissionService service = ref.read(permissionServiceProvider);
        perm = switch (id) {
          'phone_calling' => await service.requestContacts(),
          'reminders' => await service.requestNotifications(),
          'maps' => await service.requestLocation(),
          _ => item.permissionState,
        };
      }

      next.add(
        item.copyWith(
          isEnabled: enabled,
          permissionState: perm,
          recentActivity: enabled
              ? 'Enabled in UI (awaiting backend connector)'
              : 'Disabled by user',
        ),
      );
    }

    state = state.copyWith(categories: next);
  }

  void recordLocalTaskRequest({
    required String taskName,
    required String category,
  }) {
    final AutomationTaskRecord record = AutomationTaskRecord(
      id: 'task_${DateTime.now().microsecondsSinceEpoch}',
      taskName: taskName,
      category: category,
      requestedAt: DateTime.now(),
      status: AutomationTaskStatus.failed,
      steps: const <String>[
        '1. Task requested from NEO UI',
        '2. Checked backend automation endpoint',
      ],
      completedActions: const <String>['Validated request payload in Flutter UI'],
      failedActions: const <String>['Execute action on PHP automation service'],
      errorExplanation:
          'Backend automation service is not connected yet. No external action was performed.',
      isRetrySafe: true,
    );

    state = state.copyWith(
      tasks: <AutomationTaskRecord>[record, ...state.tasks],
    );
  }

  void retryTask(String id) {
    final List<AutomationTaskRecord> updated = state.tasks.map((AutomationTaskRecord task) {
      if (task.id != id) {
        return task;
      }
      return AutomationTaskRecord(
        id: task.id,
        taskName: task.taskName,
        category: task.category,
        requestedAt: DateTime.now(),
        status: AutomationTaskStatus.failed,
        steps: task.steps,
        completedActions: task.completedActions,
        failedActions: task.failedActions,
        errorExplanation:
            'Retry attempted: backend automation service is still not connected.',
        isRetrySafe: task.isRetrySafe,
      );
    }).toList();
    state = state.copyWith(tasks: updated);
  }

  void cancelTask(String id) {
    final List<AutomationTaskRecord> updated = state.tasks.map((AutomationTaskRecord task) {
      if (task.id != id) {
        return task;
      }
      return AutomationTaskRecord(
        id: task.id,
        taskName: task.taskName,
        category: task.category,
        requestedAt: task.requestedAt,
        status: AutomationTaskStatus.cancelled,
        steps: task.steps,
        completedActions: task.completedActions,
        failedActions: const <String>[],
        errorExplanation: 'Cancelled by user.',
        isRetrySafe: false,
      );
    }).toList();
    state = state.copyWith(tasks: updated);
  }
}

final automationProvider =
    NotifierProvider<AutomationNotifier, AutomationState>(
  AutomationNotifier.new,
);

// ---------------------------------------------------------------------------
// Preferences
// ---------------------------------------------------------------------------

class PreferencesState {
  const PreferencesState({
    this.speechSpeed = 1.0,
    this.voiceRepliesEnabled = true,
    this.memoryEnabled = true,
    this.saveHistoryEnabled = true,
    this.notificationsEnabled = true,
  });

  final double speechSpeed;
  final bool voiceRepliesEnabled;
  final bool memoryEnabled;
  final bool saveHistoryEnabled;
  final bool notificationsEnabled;

  PreferencesState copyWith({
    double? speechSpeed,
    bool? voiceRepliesEnabled,
    bool? memoryEnabled,
    bool? saveHistoryEnabled,
    bool? notificationsEnabled,
  }) {
    return PreferencesState(
      speechSpeed: speechSpeed ?? this.speechSpeed,
      voiceRepliesEnabled: voiceRepliesEnabled ?? this.voiceRepliesEnabled,
      memoryEnabled: memoryEnabled ?? this.memoryEnabled,
      saveHistoryEnabled: saveHistoryEnabled ?? this.saveHistoryEnabled,
      notificationsEnabled: notificationsEnabled ?? this.notificationsEnabled,
    );
  }
}

class PreferencesNotifier extends Notifier<PreferencesState> {
  @override
  PreferencesState build() => const PreferencesState();

  void setSpeechSpeed(double v) => state = state.copyWith(speechSpeed: v);
  void setVoiceReplies(bool v) => state = state.copyWith(voiceRepliesEnabled: v);
  void setMemory(bool v) => state = state.copyWith(memoryEnabled: v);
  void setSaveHistory(bool v) => state = state.copyWith(saveHistoryEnabled: v);
  void setNotifications(bool v) =>
      state = state.copyWith(notificationsEnabled: v);
}

final preferencesProvider =
    NotifierProvider<PreferencesNotifier, PreferencesState>(
  PreferencesNotifier.new,
);
