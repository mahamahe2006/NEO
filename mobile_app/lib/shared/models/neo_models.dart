import '../../core/constants/neo_constants.dart';
import '../../core/services/permission_service.dart';
import '../../features/smart_widgets/smart_widget_models.dart';
import '../../models/conversation.dart';

/// Six explicit states of the NEO AI Voice Assistant.
enum VoiceSessionStatus {
  idle,
  listening,
  processing,
  responding,
  speaking,
  error,
}

/// Seven lifecycle statuses of an automation task in Automation History.
enum AutomationTaskStatus {
  requested('Requested'),
  processing('Processing'),
  waitingForConfirmation('Waiting for confirmation'),
  executing('Executing'),
  completed('Completed'),
  failed('Failed'),
  cancelled('Cancelled');

  const AutomationTaskStatus(this.label);
  final String label;
}

/// Message payload used inside NEO's Chat feature.
class NeoChatMessage {
  const NeoChatMessage({
    required this.id,
    required this.role,
    required this.content,
    required this.createdAt,
    this.isStreaming = false,
    this.isSpeaking = false,
    this.sourceLabel,
    this.smartWidget,
    this.choiceCard,
  });

  final String id;
  final MessageRole role;
  final String content;
  final DateTime createdAt;
  final bool isStreaming;
  final bool isSpeaking;
  final String? sourceLabel;
  final SmartWidgetData? smartWidget;
  final InteractivePromptCard? choiceCard;

  NeoChatMessage copyWith({
    String? content,
    bool? isStreaming,
    bool? isSpeaking,
    String? sourceLabel,
    SmartWidgetData? smartWidget,
    InteractivePromptCard? choiceCard,
  }) {
    return NeoChatMessage(
      id: id,
      role: role,
      content: content ?? this.content,
      createdAt: createdAt,
      isStreaming: isStreaming ?? this.isStreaming,
      isSpeaking: isSpeaking ?? this.isSpeaking,
      sourceLabel: sourceLabel ?? this.sourceLabel,
      smartWidget: smartWidget ?? this.smartWidget,
      choiceCard: choiceCard ?? this.choiceCard,
    );
  }
}

/// Conversation thread stored in the current UI session.
class NeoConversationThread {
  const NeoConversationThread({
    required this.id,
    required this.title,
    required this.language,
    required this.messages,
    required this.createdAt,
    required this.updatedAt,
    this.isPinned = false,
  });

  final String id;
  final String title;
  final NeoLanguage language;
  final List<NeoChatMessage> messages;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isPinned;

  NeoConversationThread copyWith({
    String? title,
    NeoLanguage? language,
    List<NeoChatMessage>? messages,
    DateTime? updatedAt,
    bool? isPinned,
  }) {
    return NeoConversationThread(
      id: id,
      title: title ?? this.title,
      language: language ?? this.language,
      messages: messages ?? this.messages,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      isPinned: isPinned ?? this.isPinned,
    );
  }
}

/// UI state of a single integration category in Automation Center.
class AutomationCategoryState {
  const AutomationCategoryState({
    required this.meta,
    this.isConnected = false,
    this.isEnabled = false,
    this.permissionState = NeoPermissionState.unknown,
    this.recentActivity,
  });

  final AutomationCategoryMeta meta;
  final bool isConnected;
  final bool isEnabled;
  final NeoPermissionState permissionState;
  final String? recentActivity;

  AutomationCategoryState copyWith({
    bool? isConnected,
    bool? isEnabled,
    NeoPermissionState? permissionState,
    String? recentActivity,
  }) {
    return AutomationCategoryState(
      meta: meta,
      isConnected: isConnected ?? this.isConnected,
      isEnabled: isEnabled ?? this.isEnabled,
      permissionState: permissionState ?? this.permissionState,
      recentActivity: recentActivity ?? this.recentActivity,
    );
  }
}

/// Record of an automation task in Automation History.
class AutomationTaskRecord {
  const AutomationTaskRecord({
    required this.id,
    required this.taskName,
    required this.category,
    required this.requestedAt,
    required this.status,
    required this.steps,
    this.completedActions = const <String>[],
    this.failedActions = const <String>[],
    this.errorExplanation,
    this.isRetrySafe = false,
  });

  final String id;
  final String taskName;
  final String category;
  final DateTime requestedAt;
  final AutomationTaskStatus status;
  final List<String> steps;
  final List<String> completedActions;
  final List<String> failedActions;
  final String? errorExplanation;
  final bool isRetrySafe;
}
