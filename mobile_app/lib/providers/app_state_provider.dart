import 'package:flutter/material.dart';

import '../core/config/api_config.dart';
import '../core/constants/app_constants.dart';
import '../models/conversation.dart';
import '../models/health_status.dart';
import '../services/api_service.dart';
import '../services/connection_status_service.dart';

/// Five primary navigation destinations in NEO AI.
enum AppTab {
  home,
  chat,
  voice,
  history,
  settings,
}

/// Lightweight state controller coordinating navigation, backend health checks,
/// local conversations, voice UI preview state, and user preferences.
class AppStateController extends ChangeNotifier {
  AppStateController({
    ApiService? apiService,
    ConnectionStatusService? connectionService,
  }) : _apiService = apiService ?? const ApiService(),
       _connectionService =
           connectionService ?? const ConnectionStatusService();

  final ApiService _apiService;
  final ConnectionStatusService _connectionService;

  AppTab _currentTab = AppTab.home;
  ThemeMode _themeMode = ThemeMode.dark;
  String _selectedLanguage = AppConstants.supportedLanguages.first;
  double _speechSpeed = 1.0;
  bool _voiceRepliesEnabled = true;
  bool _memoryEnabled = true;
  bool _saveHistoryEnabled = true;

  bool _isVoiceListening = false;
  bool _isCheckingBackend = false;
  String _backendBaseUrl = ApiConfig.baseUrl;
  HealthCheckResult _healthResult = const HealthCheckResult.initial();
  String _draftPrompt = '';
  String? _activeConversationId;
  final List<Conversation> _conversations = <Conversation>[];

  ConnectionStatusService get connectionService => _connectionService;
  AppTab get currentTab => _currentTab;
  ThemeMode get themeMode => _themeMode;
  String get selectedLanguage => _selectedLanguage;
  double get speechSpeed => _speechSpeed;
  bool get voiceRepliesEnabled => _voiceRepliesEnabled;
  bool get memoryEnabled => _memoryEnabled;
  bool get saveHistoryEnabled => _saveHistoryEnabled;
  bool get isVoiceListening => _isVoiceListening;
  bool get isCheckingBackend => _isCheckingBackend;
  String get backendBaseUrl => _backendBaseUrl;
  HealthCheckResult get healthResult => _healthResult;
  bool get isRefreshingHealth =>
      _healthResult.state == BackendHealthState.checking;
  String get connectionShortLabel =>
      _connectionService.shortLabelFor(_healthResult);
  String get connectionDetailMessage =>
      _connectionService.detailMessageFor(_healthResult, _backendBaseUrl);
  String get draftPrompt => _draftPrompt;
  String? get activeConversationId => _activeConversationId;

  List<Conversation> get conversations {
    final List<Conversation> sorted = List<Conversation>.from(_conversations);
    sorted.sort((Conversation a, Conversation b) {
      if (a.isPinned != b.isPinned) {
        return a.isPinned ? -1 : 1;
      }
      return b.updatedAt.compareTo(a.updatedAt);
    });
    return List<Conversation>.unmodifiable(sorted);
  }

  Conversation? get activeConversation {
    if (_activeConversationId == null) {
      return null;
    }
    for (final Conversation item in _conversations) {
      if (item.id == _activeConversationId) {
        return item;
      }
    }
    return null;
  }

  Future<void> checkBackendHealth() async {
    if (_healthResult.state == BackendHealthState.checking) {
      return;
    }

    _healthResult = HealthCheckResult(
      state: BackendHealthState.checking,
      serverStatus: 'checking...',
      databaseStatus: 'checking...',
      message: 'Contacting ${ApiConfig.healthUriFor(_backendBaseUrl)}...',
      checkedAt: DateTime.now(),
    );
    notifyListeners();

    _healthResult = await _apiService.checkHealth(_backendBaseUrl);
    notifyListeners();
  }

  Future<bool> updateBackendBaseUrl(String rawUrl) async {
    final String normalized = ApiConfig.normalizeBaseUrl(rawUrl);
    if (!ApiConfig.isValidBaseUrl(normalized)) {
      return false;
    }
    _backendBaseUrl = normalized;
    notifyListeners();
    await checkBackendHealth();
    return true;
  }

  void selectTab(AppTab tab) {
    if (_currentTab == tab) {
      return;
    }
    if (_currentTab == AppTab.voice && tab != AppTab.voice) {
      _isVoiceListening = false;
    }
    _currentTab = tab;
    notifyListeners();
  }

  void startNewChat({String initialDraft = ''}) {
    _activeConversationId = null;
    _draftPrompt = initialDraft;
    _currentTab = AppTab.chat;
    notifyListeners();
  }

  void openConversation(String conversationId) {
    _activeConversationId = conversationId;
    _draftPrompt = '';
    _currentTab = AppTab.chat;
    notifyListeners();
  }

  void clearDraftPrompt() {
    if (_draftPrompt.isEmpty) {
      return;
    }
    _draftPrompt = '';
    notifyListeners();
  }

  /// Records the user's message locally and requests a live reply from PHP `POST /api/chat`.
  Future<void> submitUserMessage(String rawText) async {
    final String trimmed = rawText.trim();
    if (trimmed.isEmpty || _isCheckingBackend) {
      return;
    }

    final List<Map<String, String>> history = _buildHistoryPayload(
      activeConversation?.messages ?? const <ChatMessage>[],
    );

    final DateTime now = DateTime.now();
    final ChatMessage userMessage = ChatMessage(
      id: 'msg_${now.microsecondsSinceEpoch}_u',
      role: MessageRole.user,
      content: trimmed,
      createdAt: now,
    );

    if (_activeConversationId == null) {
      final String title =
          trimmed.length > 36 ? '${trimmed.substring(0, 36)}...' : trimmed;
      final Conversation created = Conversation(
        id: 'conv_${now.microsecondsSinceEpoch}',
        title: title,
        messages: <ChatMessage>[userMessage],
        createdAt: now,
        updatedAt: now,
      );
      _conversations.add(created);
      _activeConversationId = created.id;
    } else {
      _appendMessage(_activeConversationId!, userMessage, now);
    }

    _draftPrompt = '';
    await _requestReplyForConversation(
      conversationId: _activeConversationId!,
      prompt: trimmed,
      history: history,
    );
  }

  /// Retries generating an AI response for the most recent user prompt.
  Future<void> regenerateLastResponse() async {
    final Conversation? current = activeConversation;
    if (current == null || _isCheckingBackend) {
      return;
    }

    final int lastUserIndex = current.messages.lastIndexWhere(
      (ChatMessage m) => m.role == MessageRole.user,
    );
    if (lastUserIndex == -1) {
      return;
    }

    final ChatMessage lastUserMessage = current.messages[lastUserIndex];
    final List<ChatMessage> trimmedMessages =
        current.messages.sublist(0, lastUserIndex + 1);
    final List<Map<String, String>> history = _buildHistoryPayload(
      current.messages.sublist(0, lastUserIndex),
    );

    final int convIndex = _conversations.indexWhere(
      (Conversation c) => c.id == current.id,
    );
    if (convIndex != -1) {
      _conversations[convIndex] = current.copyWith(
        messages: trimmedMessages,
        updatedAt: DateTime.now(),
      );
    }

    await _requestReplyForConversation(
      conversationId: current.id,
      prompt: lastUserMessage.content,
      history: history,
    );
  }

  List<Map<String, String>> _buildHistoryPayload(List<ChatMessage> messages) {
    final List<Map<String, String>> turns = <Map<String, String>>[];
    for (final ChatMessage msg in messages) {
      if (msg.role == MessageRole.user) {
        turns.add(<String, String>{'role': 'user', 'content': msg.content});
      } else if (msg.role == MessageRole.assistant) {
        turns.add(<String, String>{'role': 'assistant', 'content': msg.content});
      }
    }
    if (turns.length > 12) {
      return turns.sublist(turns.length - 12);
    }
    return turns;
  }

  Future<void> _requestReplyForConversation({
    required String conversationId,
    required String prompt,
    required List<Map<String, String>> history,
  }) async {
    _isCheckingBackend = true;
    notifyListeners();

    ChatMessage responseMessage;
    try {
      final String reply = await _apiService.sendChatMessage(
        message: prompt,
        history: history,
        baseUrl: _backendBaseUrl,
      );
      final DateTime replyTime = DateTime.now();
      responseMessage = ChatMessage(
        id: 'msg_${replyTime.microsecondsSinceEpoch}_a',
        role: MessageRole.assistant,
        content: reply,
        createdAt: replyTime,
      );
    } catch (error) {
      final DateTime noticeTime = DateTime.now();
      responseMessage = ChatMessage(
        id: 'msg_${noticeTime.microsecondsSinceEpoch}_s',
        role: MessageRole.systemNotice,
        content: error.toString().replaceFirst('Exception: ', ''),
        createdAt: noticeTime,
      );
    }

    _appendMessage(conversationId, responseMessage, responseMessage.createdAt);
    _isCheckingBackend = false;
    notifyListeners();
  }

  void _appendMessage(
    String conversationId,
    ChatMessage message,
    DateTime updatedAt,
  ) {
    final int index = _conversations.indexWhere(
      (Conversation c) => c.id == conversationId,
    );
    if (index == -1) {
      return;
    }
    final Conversation current = _conversations[index];
    _conversations[index] = current.copyWith(
      messages: <ChatMessage>[...current.messages, message],
      updatedAt: updatedAt,
    );
  }

  void togglePinConversation(String conversationId) {
    final int index = _conversations.indexWhere(
      (Conversation c) => c.id == conversationId,
    );
    if (index == -1) {
      return;
    }
    final Conversation current = _conversations[index];
    _conversations[index] = current.copyWith(isPinned: !current.isPinned);
    notifyListeners();
  }

  void renameConversation(String conversationId, String newTitle) {
    final String trimmed = newTitle.trim();
    if (trimmed.isEmpty) {
      return;
    }
    final int index = _conversations.indexWhere(
      (Conversation c) => c.id == conversationId,
    );
    if (index == -1) {
      return;
    }
    _conversations[index] = _conversations[index].copyWith(
      title: trimmed,
      updatedAt: DateTime.now(),
    );
    notifyListeners();
  }

  void deleteConversation(String conversationId) {
    _conversations.removeWhere((Conversation c) => c.id == conversationId);
    if (_activeConversationId == conversationId) {
      _activeConversationId = null;
    }
    notifyListeners();
  }

  void clearAllConversations() {
    _conversations.clear();
    _activeConversationId = null;
    notifyListeners();
  }

  void toggleVoiceListening() {
    _isVoiceListening = !_isVoiceListening;
    notifyListeners();
  }

  void stopVoiceListening() {
    if (!_isVoiceListening) {
      return;
    }
    _isVoiceListening = false;
    notifyListeners();
  }

  void setLanguage(String language) {
    if (_selectedLanguage == language) {
      return;
    }
    _selectedLanguage = language;
    notifyListeners();
  }

  void setThemeMode(ThemeMode mode) {
    if (_themeMode == mode) {
      return;
    }
    _themeMode = mode;
    notifyListeners();
  }

  void setSpeechSpeed(double speed) {
    _speechSpeed = speed;
    notifyListeners();
  }

  void setVoiceRepliesEnabled(bool enabled) {
    _voiceRepliesEnabled = enabled;
    notifyListeners();
  }

  void setMemoryEnabled(bool enabled) {
    _memoryEnabled = enabled;
    notifyListeners();
  }

  void setSaveHistoryEnabled(bool enabled) {
    _saveHistoryEnabled = enabled;
    notifyListeners();
  }
}
