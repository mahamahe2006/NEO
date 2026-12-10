import 'package:flutter/material.dart';

import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../models/conversation.dart';
import '../../models/health_status.dart';
import '../../providers/app_state_provider.dart';
import '../../widgets/empty_state_view.dart';
import '../../widgets/neo_brand_badge.dart';
import '../../widgets/quick_action_card.dart';

/// Primary Home screen featuring greeting, branding, quick actions, and recent chats.
class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    required this.controller,
  });

  final AppStateController controller;

  String _timeGreeting() {
    final int hour = DateTime.now().hour;
    if (hour < 12) {
      return 'Good morning';
    }
    if (hour < 17) {
      return 'Good afternoon';
    }
    return 'Good evening';
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final List<Conversation> recent = controller.conversations.take(3).toList();
    final List<Color> actionAccents = <Color>[
      AppTheme.primaryBlue,
      AppTheme.accentPurple,
      AppTheme.accentIndigo,
      const Color(0xFF2DD4BF),
    ];

    return SafeArea(
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final double maxWidth =
              constraints.maxWidth > 680 ? 640 : constraints.maxWidth;
          final int crossAxisCount = constraints.maxWidth > 520 ? 4 : 2;

          return Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxWidth),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _buildHeader(context, colorScheme, textTheme),
                    const SizedBox(height: 16),
                    _buildConnectionCard(context, colorScheme, textTheme),
                    const SizedBox(height: 18),
                    _buildPrimaryActionBanner(colorScheme, textTheme),
                    const SizedBox(height: 24),
                    Text(
                      'Quick Actions',
                      style: textTheme.titleLarge?.copyWith(
                        color: colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 12),
                    _buildQuickActionsGrid(crossAxisCount, actionAccents),
                    const SizedBox(height: 24),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            'Recent Conversations',
                            style: textTheme.titleLarge?.copyWith(
                              color: colorScheme.onSurface,
                            ),
                          ),
                        ),
                        if (controller.conversations.isNotEmpty)
                          TextButton(
                            onPressed: () =>
                                controller.selectTab(AppTab.history),
                            child: const Text('View all'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (recent.isEmpty)
                      EmptyStateView(
                        icon: Icons.chat_bubble_outline_rounded,
                        title: 'No conversations yet',
                        description:
                            'Start a new chat or select a quick action above to begin.',
                        actionLabel: 'Start New Chat',
                        onAction: () => controller.startNewChat(),
                      )
                    else
                      ...recent.map((Conversation conversation) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Card(
                            clipBehavior: Clip.antiAlias,
                            child: ListTile(
                              onTap: () =>
                                  controller.openConversation(conversation.id),
                              leading: CircleAvatar(
                                backgroundColor: colorScheme.primary.withValues(
                                  alpha: 0.14,
                                ),
                                child: Icon(
                                  conversation.isPinned
                                      ? Icons.push_pin_rounded
                                      : Icons.chat_outlined,
                                  color: colorScheme.primary,
                                  size: 20,
                                ),
                              ),
                              title: Text(
                                conversation.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                '${conversation.messages.length} message(s)',
                              ),
                              trailing: const Icon(Icons.chevron_right_rounded),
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
    BuildContext context,
    ColorScheme colorScheme,
    TextTheme textTheme,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const NeoBrandEmblem(size: 50, iconSize: 25),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                _timeGreeting(),
                style: textTheme.bodyMedium?.copyWith(
                  color: colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                AppConstants.appName,
                style: textTheme.headlineSmall?.copyWith(
                  color: colorScheme.onSurface,
                ),
              ),
              Text(
                AppConstants.appSubtitle,
                style: textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        ConnectionStatusPill(
          label: controller.connectionShortLabel,
          healthState: controller.healthResult.state,
        ),
      ],
    );
  }

  Widget _buildConnectionCard(
    BuildContext context,
    ColorScheme colorScheme,
    TextTheme textTheme,
  ) {
    final HealthCheckResult health = controller.healthResult;
    final bool checking = health.state == BackendHealthState.checking;

    final Color statusColor;
    final IconData statusIcon;
    switch (health.state) {
      case BackendHealthState.healthy:
        statusColor = const Color(0xFF34D399);
        statusIcon = Icons.cloud_done_rounded;
      case BackendHealthState.degraded:
        statusColor = const Color(0xFFFBBF24);
        statusIcon = Icons.warning_amber_rounded;
      case BackendHealthState.checking:
        statusColor = colorScheme.primary;
        statusIcon = Icons.sync_rounded;
      case BackendHealthState.error:
      case BackendHealthState.unknown:
        statusColor = colorScheme.secondary;
        statusIcon = Icons.cloud_off_rounded;
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: checking
                      ? SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: statusColor,
                          ),
                        )
                      : Icon(statusIcon, color: statusColor, size: 18),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Backend & Database Status',
                        style: textTheme.labelLarge?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Server: ${health.serverStatus} • DB: ${health.databaseStatus}',
                        style: textTheme.titleMedium?.copyWith(
                          color: colorScheme.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh connection',
                  onPressed: checking ? null : controller.checkBackendHealth,
                  icon: const Icon(Icons.refresh_rounded),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Endpoint: ${controller.backendBaseUrl}/api/health',
              style: textTheme.bodySmall?.copyWith(
                color: colorScheme.primary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              health.message,
              style: textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPrimaryActionBanner(
    ColorScheme colorScheme,
    TextTheme textTheme,
  ) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: <Color>[
            AppTheme.primaryBlue.withValues(alpha: 0.16),
            AppTheme.accentPurple.withValues(alpha: 0.14),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: AppTheme.primaryBlue.withValues(alpha: 0.28),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'How can I help you today?',
            style: textTheme.titleLarge?.copyWith(
              color: colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Explore everyday writing, learning, coding, and summarization workflows. Backend & AI engine integration coming next.',
            style: textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: <Widget>[
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => controller.startNewChat(),
                  icon: const Icon(Icons.add_comment_rounded, size: 19),
                  label: const Text('New Chat'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => controller.selectTab(AppTab.voice),
                  icon: const Icon(Icons.mic_rounded, size: 19),
                  label: const Text('Voice Assistant'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildQuickActionsGrid(
    int crossAxisCount,
    List<Color> actionAccents,
  ) {
    final List<QuickActionItem> actions = AppConstants.quickActions;
    final List<Widget> rows = <Widget>[];

    for (int start = 0; start < actions.length; start += crossAxisCount) {
      final int end = (start + crossAxisCount).clamp(0, actions.length);
      final List<Widget> rowChildren = <Widget>[];

      for (int i = start; i < start + crossAxisCount; i++) {
        if (i > start) {
          rowChildren.add(const SizedBox(width: 12));
        }
        if (i < end) {
          final QuickActionItem item = actions[i];
          rowChildren.add(
            Expanded(
              child: QuickActionCard(
                item: item,
                accentColor: actionAccents[i % actionAccents.length],
                onTap: () => controller.startNewChat(
                  initialDraft: item.promptTemplate,
                ),
              ),
            ),
          );
        } else {
          rowChildren.add(const Expanded(child: SizedBox.shrink()));
        }
      }

      if (rows.isNotEmpty) {
        rows.add(const SizedBox(height: 12));
      }
      rows.add(
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: rowChildren,
          ),
        ),
      );
    }

    return Column(children: rows);
  }
}
