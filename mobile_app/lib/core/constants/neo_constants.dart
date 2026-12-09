import 'package:flutter/material.dart';

/// Supported assistant languages in NEO.
enum NeoLanguage {
  english('English', 'EN'),
  tamil('தமிழ் (Tamil)', 'TA'),
  tanglish('Tamil + English', 'TA/EN');

  const NeoLanguage(this.label, this.shortCode);
  final String label;
  final String shortCode;
}

/// Search categories available in Smart Search.
enum SearchCategory {
  web('Web'),
  news('News'),
  technical('Technical'),
  education('Education'),
  products('Products'),
  general('General');

  const SearchCategory(this.label);
  final String label;
}

/// Metadata describing an automation integration category.
class AutomationCategoryMeta {
  const AutomationCategoryMeta({
    required this.id,
    required this.name,
    required this.description,
    required this.icon,
    required this.permissionLabel,
    this.requiresDevicePermission = false,
  });

  final String id;
  final String name;
  final String description;
  final IconData icon;
  final String permissionLabel;
  final bool requiresDevicePermission;
}

/// Application-wide constants, prompts, and automation catalog for NEO.
class NeoConstants {
  NeoConstants._();

  static const String appName = 'NEO';
  static const String appFullName = 'NEO AI';
  static const String appTagline = 'Your Multilingual Personal AI Assistant';

  static const List<({String title, String prompt, NeoLanguage language})>
      suggestedPrompts = <({String title, String prompt, NeoLanguage language})>[
    (
      title: 'Today’s focus plan',
      prompt: 'Plan my day and prioritize my top tasks.',
      language: NeoLanguage.english,
    ),
    (
      title: 'தமிழ் AI தேடல்',
      prompt: 'Search the latest AI developments and explain in Tamil.',
      language: NeoLanguage.tamil,
    ),
    (
      title: 'Tanglish reminder',
      prompt: 'Nalaiku morning 9 AM ku team meeting remind pannu.',
      language: NeoLanguage.tanglish,
    ),
    (
      title: 'Weather & commute',
      prompt: 'Check today’s weather and commute conditions.',
      language: NeoLanguage.english,
    ),
  ];

  static const List<AutomationCategoryMeta> automationCategories =
      <AutomationCategoryMeta>[
    AutomationCategoryMeta(
      id: 'google_meet',
      name: 'Google Meet',
      description: 'Create and join scheduled video meetings',
      icon: Icons.videocam_outlined,
      permissionLabel: 'Google Account OAuth',
    ),
    AutomationCategoryMeta(
      id: 'calendar',
      name: 'Calendar',
      description: 'Read events, schedule meetings, and set reminders',
      icon: Icons.calendar_today_outlined,
      permissionLabel: 'Calendar Access',
    ),
    AutomationCategoryMeta(
      id: 'gmail',
      name: 'Gmail',
      description: 'Summarize inbox threads and draft confirmed replies',
      icon: Icons.mail_outline_rounded,
      permissionLabel: 'Gmail OAuth Scope',
    ),
    AutomationCategoryMeta(
      id: 'phone_calling',
      name: 'Phone Calling',
      description: 'Initiate confirmed calls using Android Contacts',
      icon: Icons.call_outlined,
      permissionLabel: 'Contacts & Phone',
      requiresDevicePermission: true,
    ),
    AutomationCategoryMeta(
      id: 'health',
      name: 'Health',
      description: 'Sync authorized steps, sleep, activity, and heart rate',
      icon: Icons.favorite_outline_rounded,
      permissionLabel: 'Health Connect',
      requiresDevicePermission: true,
    ),
    AutomationCategoryMeta(
      id: 'reminders',
      name: 'Reminders',
      description: 'Create, edit, and complete personal reminders',
      icon: Icons.alarm_rounded,
      permissionLabel: 'Notifications',
      requiresDevicePermission: true,
    ),
    AutomationCategoryMeta(
      id: 'notes',
      name: 'Notes',
      description: 'Capture quick voice notes and structured summaries',
      icon: Icons.sticky_note_2_outlined,
      permissionLabel: 'Local / Account Sync',
    ),
    AutomationCategoryMeta(
      id: 'web_search',
      name: 'Web Search',
      description: 'Live web citations and AI-synthesized answers',
      icon: Icons.travel_explore_rounded,
      permissionLabel: 'Backend Search API',
    ),
    AutomationCategoryMeta(
      id: 'maps',
      name: 'Maps',
      description: 'Route lookup, travel estimates, and map handoff',
      icon: Icons.map_outlined,
      permissionLabel: 'Location (Optional)',
      requiresDevicePermission: true,
    ),
    AutomationCategoryMeta(
      id: 'weather',
      name: 'Weather',
      description: 'Current conditions, humidity, wind, and forecast',
      icon: Icons.wb_sunny_outlined,
      permissionLabel: 'Weather API',
    ),
  ];
}
