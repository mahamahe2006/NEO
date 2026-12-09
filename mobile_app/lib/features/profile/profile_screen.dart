import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/config/api_config.dart';
import '../../core/constants/neo_constants.dart';
import '../../core/router/neo_router.dart';
import '../../core/theme/neo_spacing.dart';
import '../../shared/providers/neo_providers.dart';
import '../../shared/widgets/neo_confirm_dialog.dart';
import '../../shared/widgets/neo_status_chip.dart';

/// Profile & Settings screen covering language, voice, AI, connected accounts,
/// privacy/permissions, notifications, theme, and session management.
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AuthSessionState auth = ref.watch(authProvider);
    final ThemeMode themeMode = ref.watch(themeModeProvider);
    final NeoLanguage language = ref.watch(languageProvider);
    final PreferencesState prefs = ref.watch(preferencesProvider);
    final TextTheme textTheme = Theme.of(context).textTheme;

    return SafeArea(
      child: ListView(
        padding: NeoSpacing.pagePadding,
        children: <Widget>[
          Text('Profile & Settings', style: textTheme.headlineSmall),
          const SizedBox(height: 14),
          Card(
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor:
                    Theme.of(context).colorScheme.primary.withValues(alpha: 0.14),
                child: Icon(
                  Icons.person_outline_rounded,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
              title: Text(auth.displayName),
              subtitle: Text(
                auth.isAuthenticated
                    ? auth.email
                    : 'Local UI Preview — Backend not signed in',
              ),
              trailing: NeoStatusChip(
                label: auth.isAuthenticated ? 'Signed In' : 'Offline UI',
                tone: auth.isAuthenticated
                    ? NeoStatusTone.success
                    : NeoStatusTone.neutral,
              ),
            ),
          ),
          const SizedBox(height: 18),
          Text('Language & Theme', style: textTheme.labelLarge),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: <Widget>[
                ListTile(
                  leading: const Icon(Icons.translate_rounded),
                  title: const Text('Assistant Language'),
                  subtitle: Text(language.label),
                  trailing: DropdownButton<NeoLanguage>(
                    value: language,
                    underline: const SizedBox.shrink(),
                    onChanged: (NeoLanguage? next) {
                      if (next != null) {
                        ref.read(languageProvider.notifier).setLanguage(next);
                      }
                    },
                    items: NeoLanguage.values.map((NeoLanguage l) {
                      return DropdownMenuItem<NeoLanguage>(
                        value: l,
                        child: Text(l.shortCode),
                      );
                    }).toList(),
                  ),
                ),
                const Divider(height: 1),
                Padding(
                  padding: NeoSpacing.cardPadding,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text('Theme Preference', style: textTheme.titleMedium),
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
                          selected: <ThemeMode>{themeMode},
                          onSelectionChanged: (Set<ThemeMode> sel) {
                            ref
                                .read(themeModeProvider.notifier)
                                .setThemeMode(sel.first);
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Text('Voice & AI Preferences', style: textTheme.labelLarge),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: <Widget>[
                SwitchListTile(
                  secondary: const Icon(Icons.volume_up_outlined),
                  title: const Text('Voice Responses'),
                  value: prefs.voiceRepliesEnabled,
                  onChanged: (bool v) =>
                      ref.read(preferencesProvider.notifier).setVoiceReplies(v),
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: <Widget>[
                          Text('Speech Speed', style: textTheme.titleMedium),
                          Text('${prefs.speechSpeed.toStringAsFixed(1)}x'),
                        ],
                      ),
                      Slider(
                        value: prefs.speechSpeed,
                        min: 0.5,
                        max: 2.0,
                        divisions: 6,
                        onChanged: (double v) =>
                            ref.read(preferencesProvider.notifier).setSpeechSpeed(v),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  secondary: const Icon(Icons.psychology_outlined),
                  title: const Text('Personal Memory'),
                  subtitle: const Text(
                    'Remember preferences once PHP + PostgreSQL connect',
                  ),
                  value: prefs.memoryEnabled,
                  onChanged: (bool v) =>
                      ref.read(preferencesProvider.notifier).setMemory(v),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Text('Privacy, Accounts & Notifications', style: textTheme.labelLarge),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: <Widget>[
                SwitchListTile(
                  secondary: const Icon(Icons.notifications_none_rounded),
                  title: const Text('Notifications'),
                  value: prefs.notificationsEnabled,
                  onChanged: (bool v) =>
                      ref.read(preferencesProvider.notifier).setNotifications(v),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  secondary: const Icon(Icons.history_toggle_off_rounded),
                  title: const Text('Save Conversation History'),
                  value: prefs.saveHistoryEnabled,
                  onChanged: (bool v) =>
                      ref.read(preferencesProvider.notifier).setSaveHistory(v),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.link_rounded),
                  title: const Text('Connected Accounts & Permissions'),
                  subtitle: const Text('Manage in Automation Center'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => context.go(NeoRoutes.automations),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.dns_outlined),
                  title: const Text('PHP Backend Endpoint'),
                  subtitle: Text(ApiConfig.baseUrl),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          OutlinedButton.icon(
            onPressed: () async {
              final bool ok = await showNeoConfirmDialog(
                context,
                title: 'Return to Sign In?',
                message: 'Exit local preview and return to the sign-in screen?',
                confirmLabel: 'Sign Out',
              );
              if (ok && context.mounted) {
                await ref.read(authProvider.notifier).signOut();
                if (context.mounted) {
                  context.go(NeoRoutes.login);
                }
              }
            },
            icon: const Icon(Icons.logout_rounded),
            label: const Text('Account / Sign Out'),
          ),
        ],
      ),
    );
  }
}
