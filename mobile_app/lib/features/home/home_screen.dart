import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/constants/neo_constants.dart';
import '../../core/router/neo_router.dart';
import '../../core/theme/neo_spacing.dart';
import '../../models/health_status.dart';
import '../../shared/models/neo_models.dart';
import '../../shared/providers/neo_providers.dart';
import '../../shared/widgets/neo_card.dart';
import '../../shared/widgets/neo_creature.dart';
import '../../shared/widgets/neo_empty_state.dart';
import '../../shared/widgets/neo_status_chip.dart';
import '../smart_widgets/smart_widget_models.dart';
import '../smart_widgets/smart_widget_renderer.dart';

/// Primary AI Assistant Home Dashboard prioritizing voice & natural-language commands.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  final TextEditingController _commandController = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(backendHealthProvider.notifier).refresh();
      }
    });
  }

  @override
  void dispose() {
    _commandController.dispose();
    super.dispose();
  }

  String _greeting() {
    final int hour = DateTime.now().hour;
    if (hour < 12) {
      return 'Good morning';
    }
    if (hour < 17) {
      return 'Good afternoon';
    }
    return 'Good evening';
  }

  void _sendCommand(String raw) {
    final String text = raw.trim();
    if (text.isEmpty) {
      return;
    }
    _commandController.clear();
    ref.read(chatProvider.notifier).startNewConversation();
    ref.read(chatProvider.notifier).submitMessage(text);
    context.push(NeoRoutes.chat);
  }

  void _showNotificationsSheet() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Notifications',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                const NeoEmptyState(
                  icon: Icons.notifications_none_rounded,
                  title: 'No live notifications',
                  description:
                      'Meeting reminders, automation confirmations, and backend alerts will appear here once connected.',
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final AuthSessionState auth = ref.watch(authProvider);
    final NeoLanguage language = ref.watch(languageProvider);
    final ChatState chat = ref.watch(chatProvider);
    final HealthCheckResult health = ref.watch(backendHealthProvider);
    final String backendUrl = ref.watch(backendUrlProvider);
    final List<NeoConversationThread> recent =
        chat.sortedThreads.take(3).toList();
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final String dateLabel = DateFormat('EEEE, MMM d').format(DateTime.now());

    return SafeArea(
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final double maxWidth =
              constraints.maxWidth > 720 ? 680 : constraints.maxWidth;
          return Center(
            child: SingleChildScrollView(
              padding: NeoSpacing.pagePadding,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxWidth),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _buildHeader(
                      context,
                      auth: auth,
                      language: language,
                      dateLabel: dateLabel,
                    ),
                    const SizedBox(height: 14),
                    _buildBackendStatusCard(
                      context,
                      health: health,
                      backendUrl: backendUrl,
                      colorScheme: colorScheme,
                      textTheme: textTheme,
                    ),
                    const SizedBox(height: 16),
                    _buildAssistantSpotlight(colorScheme, textTheme),
                    const SizedBox(height: 18),
                    Text('Suggested Prompts', style: textTheme.titleMedium),
                    const SizedBox(height: 10),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: NeoConstants.suggestedPrompts.map((item) {
                          return Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ActionChip(
                              avatar: Text(
                                item.language.shortCode,
                                style: textTheme.labelMedium?.copyWith(
                                  color: colorScheme.primary,
                                  fontSize: 10,
                                ),
                              ),
                              label: Text(item.title),
                              onPressed: () {
                                ref
                                    .read(languageProvider.notifier)
                                    .setLanguage(item.language);
                                _sendCommand(item.prompt);
                              },
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    const SizedBox(height: 22),
                    Text('Quick Access', style: textTheme.titleMedium),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: <Widget>[
                        _QuickIntegrationChip(
                          icon: Icons.calendar_today_outlined,
                          label: 'Calendar',
                          onTap: () => context.push(NeoRoutes.calendar),
                        ),
                        _QuickIntegrationChip(
                          icon: Icons.favorite_outline_rounded,
                          label: 'Health',
                          onTap: () => context.push(NeoRoutes.health),
                        ),
                        _QuickIntegrationChip(
                          icon: Icons.travel_explore_rounded,
                          label: 'Smart Search',
                          onTap: () => context.go(NeoRoutes.search),
                        ),
                        _QuickIntegrationChip(
                          icon: Icons.history_toggle_off_rounded,
                          label: 'Task Logs',
                          onTap: () =>
                              context.push(NeoRoutes.automationHistory),
                        ),
                      ],
                    ),
                    const SizedBox(height: 22),
                    Text(
                      'Today’s Reminders & Meetings',
                      style: textTheme.titleMedium,
                    ),
                    const SizedBox(height: 10),
                    SmartWidgetRenderer(
                      data: const CalendarWidgetData(
                        isConnected: false,
                        unconnectedReason:
                            'Connect Google Calendar in Automations to view today’s meetings and reminders.',
                      ),
                      onConnectTap: () => context.go(NeoRoutes.automations),
                    ),
                    const SizedBox(height: 22),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            'Recent Conversations',
                            style: textTheme.titleMedium,
                          ),
                        ),
                        if (recent.isNotEmpty)
                          TextButton(
                            onPressed: () => context.go(NeoRoutes.history),
                            child: const Text('View all'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (recent.isEmpty)
                      NeoEmptyState(
                        icon: Icons.chat_bubble_outline_rounded,
                        title: 'No conversations yet',
                        description:
                            'Ask NEO above or start a voice session to begin.',
                        actionLabel: 'Open Conversation',
                        onAction: () {
                          ref
                              .read(chatProvider.notifier)
                              .startNewConversation();
                          context.push(NeoRoutes.chat);
                        },
                      )
                    else
                      ...recent.map((NeoConversationThread thread) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: NeoCard(
                            onTap: () {
                              ref
                                  .read(chatProvider.notifier)
                                  .openConversation(thread.id);
                              context.push(NeoRoutes.chat);
                            },
                            child: Row(
                              children: <Widget>[
                                Icon(
                                  thread.isPinned
                                      ? Icons.push_pin_rounded
                                      : Icons.chat_outlined,
                                  size: 20,
                                  color: colorScheme.primary,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Text(
                                        thread.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: textTheme.titleMedium,
                                      ),
                                      Text(
                                        '${thread.messages.length} message(s) • ${thread.language.shortCode}',
                                        style: textTheme.bodySmall,
                                      ),
                                    ],
                                  ),
                                ),
                                const Icon(Icons.chevron_right_rounded),
                              ],
                            ),
                          ),
                        );
                      }),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildHeader(
    BuildContext context, {
    required AuthSessionState auth,
    required NeoLanguage language,
    required String dateLabel,
  }) {
    final TextTheme textTheme = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(dateLabel, style: textTheme.bodySmall),
              const SizedBox(height: 2),
              Text(
                '${_greeting()}, ${auth.isAuthenticated ? auth.displayName : 'welcome back'}',
                style: textTheme.headlineSmall,
              ),
            ],
          ),
        ),
        NeoStatusChip(
          label: language.shortCode,
          tone: NeoStatusTone.info,
          onTap: () => context.go(NeoRoutes.profile),
        ),
        const SizedBox(width: 6),
        IconButton(
          tooltip: 'Notifications',
          onPressed: _showNotificationsSheet,
          icon: const Badge(
            smallSize: 7,
            child: Icon(Icons.notifications_none_rounded),
          ),
        ),
      ],
    );
  }

  Widget _buildBackendStatusCard(
    BuildContext context, {
    required HealthCheckResult health,
    required String backendUrl,
    required ColorScheme colorScheme,
    required TextTheme textTheme,
  }) {
    final bool checking = health.state == BackendHealthState.checking;
    final NeoStatusTone tone = switch (health.state) {
      BackendHealthState.healthy => NeoStatusTone.success,
      BackendHealthState.degraded || BackendHealthState.checking =>
        NeoStatusTone.warning,
      BackendHealthState.error || BackendHealthState.unknown =>
        NeoStatusTone.neutral,
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Text('Backend & Database', style: textTheme.labelLarge),
                      const SizedBox(width: 8),
                      NeoStatusChip(label: health.shortLabel, tone: tone),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Server: ${health.serverStatus} • DB: ${health.databaseStatus} ($backendUrl)',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Refresh connection',
              onPressed: checking
                  ? null
                  : () => ref.read(backendHealthProvider.notifier).refresh(),
              icon: checking
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAssistantSpotlight(
    ColorScheme colorScheme,
    TextTheme textTheme,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          children: <Widget>[
            Row(
              children: <Widget>[
                GestureDetector(
                  onTap: () => context.push(NeoRoutes.voice),
                  child: const NeoCreature(size: 62, mood: CreatureMood.idle),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text('Ask NEO anything', style: textTheme.titleLarge),
                      const SizedBox(height: 3),
                      Text(
                        'Speak in Tamil, English, or mixed Tamil-English, or type a command below.',
                        style: textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: <Widget>[
                Expanded(
                  child: TextField(
                    controller: _commandController,
                    textInputAction: TextInputAction.send,
                    onSubmitted: _sendCommand,
                    decoration: const InputDecoration(
                      hintText: 'Ask a question, search, or set a reminder...',
                      prefixIcon: Icon(Icons.auto_awesome_outlined, size: 19),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  tooltip: 'Voice Assistant',
                  onPressed: () => context.push(NeoRoutes.voice),
                  icon: const Icon(Icons.mic_rounded),
                ),
                const SizedBox(width: 4),
                IconButton.filled(
                  tooltip: 'Send command',
                  onPressed: () => _sendCommand(_commandController.text),
                  icon: const Icon(Icons.arrow_upward_rounded),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickIntegrationChip extends StatelessWidget {
  const _QuickIntegrationChip({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ActionChip(
      avatar: Icon(icon, size: 17),
      label: Text(label),
      onPressed: onTap,
    );
  }
}
