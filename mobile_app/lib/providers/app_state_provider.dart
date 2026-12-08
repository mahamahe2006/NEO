import 'package:flutter/material.dart';

import '../core/constants/app_constants.dart';
import '../models/conversation.dart';
import '../services/connection_status_service.dart';

/// Five primary navigation destinations in NEO AI.
enum AppTab {
  home,
  chat,
  voice,
  history,
  settings,
}

/// Lightweight state controller coordinating navigation, local conversations,
/// voice UI preview state, and user preferences.
class AppStateController extends ChangeNotifier {
  AppStateController({
    ConnectionStatusService? connectionService,
  }) : _connectionService = connectionService ?? const ConnectionStatusService();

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

  /// Records the user's message locally and surfaces a clear not-connected notice
  /// instead of generating a fake AI reply.
  Future<void> submitUserMessage(String rawText) async {
    final String trimmed = rawText.trim();
    if (trimmed.isEmpty) {
      return;
    }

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
    _isCheckingBackend = true;
    notifyListeners();

    await Future<void>.delayed(const Duration(milliseconds: 350));

    final DateTime noticeTime = DateTime.now();
    final ChatMessage noticeMessage = ChatMessage(
      id: 'msg_${noticeTime.microsecondsSinceEpoch}_s',
      role: MessageRole.systemNotice,
      content:
          'Backend not connected. Your message was captured in this local UI session; AI responses will activate once the backend and model engine are connected.',
      createdAt: noticeTime,
    );

    if (_activeConversationId != null) {
      _appendMessage(_activeConversationId!, noticeMessage, noticeTime);
    }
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
