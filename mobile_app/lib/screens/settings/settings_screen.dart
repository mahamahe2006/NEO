import 'package:flutter/material.dart';

import '../../core/config/api_config.dart';
import '../../core/constants/app_constants.dart';
import '../../providers/app_state_provider.dart';
import '../../widgets/neo_brand_badge.dart';

/// Settings screen covering profile, language, theme, voice, and privacy controls.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    super.key,
    required this.controller,
  });

  final AppStateController controller;

  void _showLanguageDialog(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext context) {
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'Preferred Language',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              ...AppConstants.supportedLanguages.map((String lang) {
                final bool selected = lang == controller.selectedLanguage;
                return ListTile(
                  title: Text(lang),
                  trailing: selected
                      ? Icon(
                          Icons.check_circle_rounded,
                          color: Theme.of(context).colorScheme.primary,
                        )
                      : null,
                  onTap: () {
                    controller.setLanguage(lang);
                    Navigator.pop(context);
                  },
                );
              }),
            ],
          ),
        );
      },
    );
  }

  Future<void> _confirmClearHistory(BuildContext context) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('Clear Session History?'),
          content: const Text(
            'This clears all conversations stored in your current local session.',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Clear'),
            ),
          ],
        );
      },
    );

    if (confirmed == true) {
      controller.clearAllConversations();
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
        children: <Widget>[
          Text(
            'Settings',
            style: textTheme.headlineSmall?.copyWith(
              color: colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 16),
          _buildProfileCard(colorScheme, textTheme),
          const SizedBox(height: 20),
          _SectionLabel(label: 'Appearance & Language'),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                children: <Widget>[
                  ListTile(
                    leading: const Icon(Icons.translate_rounded),
                    title: const Text('Language Preference'),
                    subtitle: Text(controller.selectedLanguage),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => _showLanguageDialog(context),
                  ),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'Theme Preference',
                          style: textTheme.titleMedium,
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: SegmentedButton<ThemeMode>(
                            segments: const <ButtonSegment<ThemeMode>>[
                              ButtonSegment<ThemeMode>(
                                value: ThemeMode.dark,
                                label: Text('Dark'),
                                icon: Icon(Icons.dark_mode_outlined),
                              ),
                              ButtonSegment<ThemeMode>(
                                value: ThemeMode.system,
                                label: Text('System'),
                                icon: Icon(Icons.brightness_auto_outlined),
                              ),
                              ButtonSegment<ThemeMode>(
                                value: ThemeMode.light,
                                label: Text('Light'),
                                icon: Icon(Icons.light_mode_outlined),
                              ),
                            ],
                            selected: <ThemeMode>{controller.themeMode},
                            onSelectionChanged: (Set<ThemeMode> selection) {
                              controller.setThemeMode(selection.first);
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          _SectionLabel(label: 'Voice Settings'),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: <Widget>[
                SwitchListTile(
                  secondary: const Icon(Icons.volume_up_outlined),
                  title: const Text('Voice Responses'),
                  subtitle: const Text('UI preference for future voice output'),
                  value: controller.voiceRepliesEnabled,
                  onChanged: controller.setVoiceRepliesEnabled,
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: <Widget>[
                          Text('Speech Speed', style: textTheme.titleMedium),
                          Text(
                            '${controller.speechSpeed.toStringAsFixed(1)}x',
                            style: textTheme.bodyMedium?.copyWith(
                              color: colorScheme.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      Slider(
                        value: controller.speechSpeed,
                        min: 0.5,
                        max: 2.0,
                        divisions: 6,
                        label: '${controller.speechSpeed.toStringAsFixed(1)}x',
                        onChanged: controller.setSpeechSpeed,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          _SectionLabel(label: 'Privacy & Memory'),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: <Widget>[
                SwitchListTile(
                  secondary: const Icon(Icons.psychology_outlined),
                  title: const Text('Personal Memory'),
                  subtitle: const Text(
                    'Allow NEO AI to remember preferences once connected',
                  ),
                  value: controller.memoryEnabled,
                  onChanged: controller.setMemoryEnabled,
                ),
                const Divider(height: 1),
                SwitchListTile(
                  secondary: const Icon(Icons.history_toggle_off_rounded),
                  title: const Text('Save Conversation History'),
                  subtitle: const Text(
                    'Keep local conversations during this app session',
                  ),
                  value: controller.saveHistoryEnabled,
                  onChanged: controller.setSaveHistoryEnabled,
                ),
                const Divider(height: 1),
                ListTile(
                  leading: Icon(
                    Icons.delete_outline_rounded,
                    color: colorScheme.error,
                  ),
                  title: const Text('Clear Local Conversations'),
                  subtitle: Text(
                    '${controller.conversations.length} conversation(s) in current session',
                  ),
                  onTap: controller.conversations.isEmpty
                      ? null
                      : () => _confirmClearHistory(context),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          _SectionLabel(label: 'Connection'),
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              leading: const Icon(Icons.dns_outlined),
              title: const Text('Configured Backend Target'),
              subtitle: Text(
                '${ApiConfig.baseUrl} (${controller.connectionService.shortLabel})',
              ),
              trailing: ConnectionStatusPill(
                label: controller.connectionService.shortLabel,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProfileCard(ColorScheme colorScheme, TextTheme textTheme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: <Widget>[
            CircleAvatar(
              radius: 26,
              backgroundColor: colorScheme.primary.withValues(alpha: 0.16),
              child: Icon(
                Icons.person_outline_rounded,
                size: 28,
                color: colorScheme.primary,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'Personal Profile',
                    style: textTheme.titleMedium?.copyWith(
                      color: colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Not signed in — Local UI mode',
                    style: textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            ConnectionStatusPill(
              label: controller.connectionService.shortLabel,
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: Theme.of(context).textTheme.labelLarge?.copyWith(
        color: Theme.of(context).colorScheme.primary,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}
