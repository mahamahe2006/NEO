import 'dart:typed_data';

import '../../../services/api/chat_api_service.dart';
import '../../../services/neo_action_handler.dart';

/// Supported attachment kinds attached in the Chat composer.
enum ChatAttachmentKind {
  document,
  image,
}

/// Curated AI model profile options displayed in the AI Model Settings sheet.
class NeoAiModelOption {
  const NeoAiModelOption({
    required this.id,
    required this.label,
    required this.description,
  });

  final String id;
  final String label;
  final String description;
}

const List<NeoAiModelOption> kNeoAiModelOptions = <NeoAiModelOption>[
  NeoAiModelOption(
    id: 'qwen2.5-multilingual',
    label: 'Qwen 2.5 Multilingual',
    description: 'Balanced Tamil, English & Tanglish assistant + tool calls',
  ),
  NeoAiModelOption(
    id: 'qwen3-reasoning',
    label: 'Qwen 3 Reasoning',
    description: 'Deeper multi-step analysis and structured planning',
  ),
  NeoAiModelOption(
    id: 'neo-fast',
    label: 'NEO Fast',
    description: 'Low-latency everyday chat and quick device actions',
  ),
];

/// File or image attachment queued in the composer or displayed on a chat bubble.
class ChatAttachment {
  const ChatAttachment({
    required this.id,
    required this.name,
    required this.kind,
    this.extension,
    this.sizeBytes,
    this.path,
    this.bytes,
    this.textExcerpt,
  });

  final String id;
  final String name;
  final ChatAttachmentKind kind;
  final String? extension;
  final int? sizeBytes;
  final String? path;
  final Uint8List? bytes;
  final String? textExcerpt;

  bool get isImage => kind == ChatAttachmentKind.image;

  String get formattedSize {
    final int? raw = sizeBytes;
    if (raw == null || raw <= 0) {
      return '';
    }
    if (raw < 1024) {
      return '$raw B';
    }
    if (raw < 1024 * 1024) {
      return '${(raw / 1024).toStringAsFixed(1)} KB';
    }
    return '${(raw / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}

/// Navigation sections inside the NEO AI chat sidebar.
enum ChatNavSection {
  newChat,
  history,
}

/// Chronological buckets for organizing conversation history.
enum HistoryBucket {
  today('Today'),
  yesterday('Yesterday'),
  previous7Days('Previous 7 Days'),
  older('Older');

  const HistoryBucket(this.label);
  final String label;
}

/// Individual user or NEO AI assistant message within a conversation.
class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.role,
    required this.content,
    required this.createdAt,
    this.isNotice = false,
    this.isTunnelError = false,
    this.spokenReply,
    this.detectedLang,
    this.audioBase64,
    this.action,
    this.actionStatus,
    this.actionApproved = false,
    this.actionRejected = false,
    this.attachments = const <ChatAttachment>[],
    this.needsAccessibility = false,
    this.contactDisambiguation,
    this.selectedContactName,
    this.disambiguationCancelled = false,
  });

  final int id;
  final String role; // 'user' or 'assistant'
  final String content;
  final DateTime createdAt;
  final bool isNotice;
  final bool isTunnelError;
  final String? spokenReply;
  final String? detectedLang;
  final String? audioBase64;
  final AgentActionModel? action;
  final String? actionStatus;
  final bool actionApproved;
  final bool actionRejected;
  final List<ChatAttachment> attachments;
  final bool needsAccessibility;
  final PendingContactSelection? contactDisambiguation;
  final String? selectedContactName;
  final bool disambiguationCancelled;

  bool get isUser => role == 'user';

  ChatMessage copyWith({
    String? content,
    bool? isNotice,
    bool? isTunnelError,
    String? spokenReply,
    String? detectedLang,
    String? audioBase64,
    AgentActionModel? action,
    String? actionStatus,
    bool? actionApproved,
    bool? actionRejected,
    List<ChatAttachment>? attachments,
    bool? needsAccessibility,
    PendingContactSelection? contactDisambiguation,
    String? selectedContactName,
    bool? disambiguationCancelled,
  }) {
    return ChatMessage(
      id: id,
      role: role,
      content: content ?? this.content,
      createdAt: createdAt,
      isNotice: isNotice ?? this.isNotice,
      isTunnelError: isTunnelError ?? this.isTunnelError,
      spokenReply: spokenReply ?? this.spokenReply,
      detectedLang: detectedLang ?? this.detectedLang,
      audioBase64: audioBase64 ?? this.audioBase64,
      action: action ?? this.action,
      actionStatus: actionStatus ?? this.actionStatus,
      actionApproved: actionApproved ?? this.actionApproved,
      actionRejected: actionRejected ?? this.actionRejected,
      attachments: attachments ?? this.attachments,
      needsAccessibility: needsAccessibility ?? this.needsAccessibility,
      contactDisambiguation:
          contactDisambiguation ?? this.contactDisambiguation,
      selectedContactName: selectedContactName ?? this.selectedContactName,
      disambiguationCancelled:
          disambiguationCancelled ?? this.disambiguationCancelled,
    );
  }

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    final dynamic rawId = json['id'];
    final int id =
        rawId is int ? rawId : (rawId is String ? int.tryParse(rawId) ?? 0 : 0);
    return ChatMessage(
      id: id,
      role: (json['role'] as String?) ?? 'assistant',
      content: (json['content'] as String?) ?? '',
      createdAt:
          DateTime.tryParse((json['created_at'] as String?) ?? '')?.toLocal() ??
              DateTime.now(),
    );
  }
}

/// Persisted or active NEO AI conversation thread.
class ChatConversation {
  const ChatConversation({
    required this.id,
    required this.title,
    required this.createdAt,
    required this.updatedAt,
    this.messages = const <ChatMessage>[],
  });

  final int id;
  final String title;
  final DateTime createdAt;
  final DateTime updatedAt;
  final List<ChatMessage> messages;

  ChatConversation copyWith({
    int? id,
    String? title,
    DateTime? createdAt,
    DateTime? updatedAt,
    List<ChatMessage>? messages,
  }) {
    return ChatConversation(
      id: id ?? this.id,
      title: title ?? this.title,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      messages: messages ?? this.messages,
    );
  }

  factory ChatConversation.fromJson(Map<String, dynamic> json) {
    final dynamic rawId = json['id'];
    final int id =
        rawId is int ? rawId : (rawId is String ? int.tryParse(rawId) ?? 0 : 0);
    final DateTime updated =
        DateTime.tryParse((json['updated_at'] as String?) ?? '')?.toLocal() ??
            DateTime.now();
    final DateTime created =
        DateTime.tryParse((json['created_at'] as String?) ?? '')?.toLocal() ??
            updated;
    return ChatConversation(
      id: id,
      title: (json['title'] as String?) ?? 'New Chat',
      createdAt: created,
      updatedAt: updated,
    );
  }
}

/// Classifies [timestamp] into Today, Yesterday, Previous 7 Days, or Older.
HistoryBucket classifyHistoryBucket(DateTime timestamp, {DateTime? now}) {
  final DateTime reference = (now ?? DateTime.now()).toLocal();
  final DateTime target = timestamp.toLocal();

  final DateTime todayStart =
      DateTime(reference.year, reference.month, reference.day);
  final DateTime targetDay = DateTime(target.year, target.month, target.day);
  final int diffDays = todayStart.difference(targetDay).inDays;

  if (diffDays <= 0) {
    return HistoryBucket.today;
  }
  if (diffDays == 1) {
    return HistoryBucket.yesterday;
  }
  if (diffDays <= 7) {
    return HistoryBucket.previous7Days;
  }
  return HistoryBucket.older;
}

/// Groups conversations into chronological buckets preserving section order.
Map<HistoryBucket, List<ChatConversation>> groupConversationsByBucket(
  List<ChatConversation> conversations, {
  DateTime? now,
}) {
  final Map<HistoryBucket, List<ChatConversation>> grouped =
      <HistoryBucket, List<ChatConversation>>{};

  for (final ChatConversation item in conversations) {
    final HistoryBucket bucket = classifyHistoryBucket(item.updatedAt, now: now);
    grouped.putIfAbsent(bucket, () => <ChatConversation>[]).add(item);
  }
  return grouped;
}

/// Formats a compact human-friendly timestamp matching clean sidebar tiles.
String formatConversationTime(DateTime timestamp, {DateTime? now}) {
  final DateTime reference = (now ?? DateTime.now()).toLocal();
  final DateTime local = timestamp.toLocal();
  final HistoryBucket bucket = classifyHistoryBucket(local, now: reference);

  switch (bucket) {
    case HistoryBucket.today:
      final int hour12 = local.hour % 12 == 0 ? 12 : local.hour % 12;
      final String minute = local.minute.toString().padLeft(2, '0');
      final String period = local.hour >= 12 ? 'PM' : 'AM';
      return '$hour12:$minute $period';
    case HistoryBucket.yesterday:
      return 'Yesterday';
    case HistoryBucket.previous7Days:
      const List<String> days = <String>[
        'Mon',
        'Tue',
        'Wed',
        'Thu',
        'Fri',
        'Sat',
        'Sun',
      ];
      return days[local.weekday - 1];
    case HistoryBucket.older:
      const List<String> months = <String>[
        'Jan',
        'Feb',
        'Mar',
        'Apr',
        'May',
        'Jun',
        'Jul',
        'Aug',
        'Sep',
        'Oct',
        'Nov',
        'Dec',
      ];
      return '${months[local.month - 1]} ${local.day}';
  }
}

/// Derives a concise sidebar title from the user's opening prompt.
String deriveConversationTitle(String prompt) {
  final String clean = prompt.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (clean.isEmpty) {
    return 'New Chat';
  }
  if (clean.length <= 42) {
    return clean;
  }
  return '${clean.substring(0, 39).trimRight()}...';
}
