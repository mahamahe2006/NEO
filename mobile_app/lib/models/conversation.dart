import 'package:flutter/material.dart';

/// Immutable representation of a quick action card on the Home screen.
class QuickActionItem {
  const QuickActionItem({
    required this.title,
    required this.subtitle,
    required this.promptTemplate,
    required this.icon,
  });

  final String title;
  final String subtitle;
  final String promptTemplate;
  final IconData icon;
}

/// Sender role for a local session message.
enum MessageRole {
  user,
  assistant,
  systemNotice,
}

/// Single chat message stored in the local session.
class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.role,
    required this.content,
    required this.createdAt,
  });

  final String id;
  final MessageRole role;
  final String content;
  final DateTime createdAt;
}

/// Local conversation container created only from real user interaction.
class Conversation {
  const Conversation({
    required this.id,
    required this.title,
    required this.messages,
    required this.createdAt,
    required this.updatedAt,
    this.isPinned = false,
  });

  final String id;
  final String title;
  final List<ChatMessage> messages;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isPinned;

  Conversation copyWith({
    String? title,
    List<ChatMessage>? messages,
    DateTime? updatedAt,
    bool? isPinned,
  }) {
    return Conversation(
      id: id,
      title: title ?? this.title,
      messages: messages ?? this.messages,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      isPinned: isPinned ?? this.isPinned,
    );
  }
}
