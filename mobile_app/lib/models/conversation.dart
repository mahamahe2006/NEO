import 'package:flutter/material.dart';

/// Immutable representation of a quick action card on the Home screen.
class QuickActionItem {
  const QuickActionItem({
    required this.title,
    required this.subtitle,
    required this.promptTemplate,
    required this.icon,
    this.category = 'Top picks',
  });

  final String title;
  final String subtitle;
  final String promptTemplate;
  final IconData icon;
  final String category;
}

/// Interactive button option inside a conversational choice card.
class ChoiceOption {
  const ChoiceOption({
    required this.label,
    required this.value,
    this.icon = Icons.auto_awesome_rounded,
  });

  final String label;
  final String value;
  final IconData icon;
}

/// Interactive preference card embedded in an assistant message.
class InteractivePromptCard {
  const InteractivePromptCard({
    required this.question,
    required this.options,
    this.selectedValue,
  });

  final String question;
  final List<ChoiceOption> options;
  final String? selectedValue;

  InteractivePromptCard copyWith({String? selectedValue}) {
    return InteractivePromptCard(
      question: question,
      options: options,
      selectedValue: selectedValue ?? this.selectedValue,
    );
  }
}

/// Sender role for a session message.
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
    this.choiceCard,
    this.sourceLabel,
  });

  final String id;
  final MessageRole role;
  final String content;
  final DateTime createdAt;
  final InteractivePromptCard? choiceCard;
  final String? sourceLabel;

  ChatMessage copyWith({
    String? content,
    InteractivePromptCard? choiceCard,
    String? sourceLabel,
  }) {
    return ChatMessage(
      id: id,
      role: role,
      content: content ?? this.content,
      createdAt: createdAt,
      choiceCard: choiceCard ?? this.choiceCard,
      sourceLabel: sourceLabel ?? this.sourceLabel,
    );
  }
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
