import 'package:flutter/material.dart';

import '../../models/conversation.dart';

/// Shared application-wide UI constants for NEO AI.
class AppConstants {
  AppConstants._();

  static const String appName = 'NEO AI';
  static const String appSubtitle = 'Your Personal AI Assistant';

  static const List<String> supportedLanguages = <String>[
    'English (US)',
    'English (UK)',
    'Hindi',
    'Spanish',
    'French',
    'German',
    'Japanese',
  ];

  static const List<QuickActionItem> quickActions = <QuickActionItem>[
    QuickActionItem(
      title: 'Write',
      subtitle: 'Draft emails, notes & posts',
      promptTemplate: 'Help me write ',
      icon: Icons.edit_note_rounded,
    ),
    QuickActionItem(
      title: 'Learn',
      subtitle: 'Explain concepts step by step',
      promptTemplate: 'Explain this topic clearly: ',
      icon: Icons.school_rounded,
    ),
    QuickActionItem(
      title: 'Code',
      subtitle: 'Debug, review & build solutions',
      promptTemplate: 'Help me write or debug code for ',
      icon: Icons.code_rounded,
    ),
    QuickActionItem(
      title: 'Summarize',
      subtitle: 'Distill key ideas quickly',
      promptTemplate: 'Summarize the key points of: ',
      icon: Icons.summarize_rounded,
    ),
  ];

  static const List<String> starterPrompts = <String>[
    'Plan my day and prioritize top tasks',
    'Draft a concise professional email',
    'Break down a complex technical topic',
  ];
}
