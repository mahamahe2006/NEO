import 'package:flutter/material.dart';

import '../../core/theme/neo_spacing.dart';
import '../../shared/widgets/neo_status_chip.dart';
import 'smart_widget_models.dart';

/// Unified renderer turning typed [SmartWidgetData] into consistent,
/// accessible, context-aware NEO interactive cards.
class SmartWidgetRenderer extends StatelessWidget {
  const SmartWidgetRenderer({
    super.key,
    required this.data,
    this.onConnectTap,
    this.onOpenMeeting,
    this.onToggleReminder,
    this.onEditReminder,
    this.onRelatedQuestionTap,
    this.onOpenMap,
    this.onOpenEmail,
  });

  final SmartWidgetData data;
  final VoidCallback? onConnectTap;
  final ValueChanged<CalendarEventSummary>? onOpenMeeting;
  final ValueChanged<ReminderWidgetData>? onToggleReminder;
  final ValueChanged<ReminderWidgetData>? onEditReminder;
  final ValueChanged<String>? onRelatedQuestionTap;
  final VoidCallback? onOpenMap;
  final VoidCallback? onOpenEmail;

  @override
  Widget build(BuildContext context) {
    return switch (data) {
      final WeatherWidgetData weather => _WeatherCard(
          data: weather,
          onConnectTap: onConnectTap,
        ),
      final CalendarWidgetData calendar => _CalendarCard(
          data: calendar,
          onConnectTap: onConnectTap,
          onOpenMeeting: onOpenMeeting,
        ),
      final ReminderWidgetData reminder => _ReminderCard(
          data: reminder,
          onToggle: onToggleReminder,
          onEdit: onEditReminder,
        ),
      final SearchWidgetData search => _SearchCard(
          data: search,
          onConnectTap: onConnectTap,
          onRelatedQuestionTap: onRelatedQuestionTap,
        ),
      final HealthWidgetData health => _HealthCard(
          data: health,
          onConnectTap: onConnectTap,
        ),
      final NavigationWidgetData nav => _NavigationCard(
          data: nav,
          onConnectTap: onConnectTap,
          onOpenMap: onOpenMap,
        ),
      final EmailWidgetData email => _EmailCard(
          data: email,
          onConnectTap: onConnectTap,
          onOpenEmail: onOpenEmail,
        ),
    };
  }
}

class _UnconnectedWidgetBody extends StatelessWidget {
  const _UnconnectedWidgetBody({
    required this.icon,
    required this.title,
    required this.message,
    this.onConnectTap,
  });

  final IconData icon;
  final String title;
  final String message;
  final VoidCallback? onConnectTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;

    return Card(
      child: Padding(
        padding: NeoSpacing.cardPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(icon, size: 19, color: colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(child: Text(title, style: textTheme.titleMedium)),
                const NeoStatusChip(
                  label: 'Not Connected',
                  tone: NeoStatusTone.warning,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(message, style: textTheme.bodyMedium),
            if (onConnectTap != null) ...<Widget>[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: onConnectTap,
                icon: const Icon(Icons.settings_input_component_rounded, size: 17),
                label: const Text('Configure in Automations'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _WeatherCard extends StatelessWidget {
  const _WeatherCard({required this.data, this.onConnectTap});
  final WeatherWidgetData data;
  final VoidCallback? onConnectTap;

  @override
  Widget build(BuildContext context) {
    if (!data.isConnected) {
      return _UnconnectedWidgetBody(
        icon: Icons.wb_sunny_outlined,
        title: 'Weather',
        message: data.unconnectedReason ??
            'Weather service is not connected yet. Connect a live weather API in Automations to display real conditions.',
        onConnectTap: onConnectTap,
      );
    }

    final TextTheme textTheme = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: NeoSpacing.cardPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                const Icon(Icons.wb_sunny_outlined, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    data.location ?? 'Current Weather',
                    style: textTheme.titleMedium,
                  ),
                ),
                Text(data.temperature ?? '--', style: textTheme.headlineSmall),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '${data.condition ?? ''} • Humidity ${data.humidity ?? '--'} • Wind ${data.windSpeed ?? '--'}',
              style: textTheme.bodyMedium,
            ),
            if (data.forecastSummary != null) ...<Widget>[
              const SizedBox(height: 6),
              Text(data.forecastSummary!, style: textTheme.bodySmall),
            ],
          ],
        ),
      ),
    );
  }
}

class _CalendarCard extends StatelessWidget {
  const _CalendarCard({
    required this.data,
    this.onConnectTap,
    this.onOpenMeeting,
  });

  final CalendarWidgetData data;
  final VoidCallback? onConnectTap;
  final ValueChanged<CalendarEventSummary>? onOpenMeeting;

  @override
  Widget build(BuildContext context) {
    if (!data.isConnected) {
      return _UnconnectedWidgetBody(
        icon: Icons.calendar_today_outlined,
        title: 'Calendar & Meetings',
        message: data.unconnectedReason ??
            'Google Calendar is not connected yet. Authorize Calendar to view real meetings.',
        onConnectTap: onConnectTap,
      );
    }

    final TextTheme textTheme = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: NeoSpacing.cardPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('Upcoming Meetings', style: textTheme.titleMedium),
            const SizedBox(height: 10),
            if (data.events.isEmpty)
              Text('No upcoming meetings scheduled.', style: textTheme.bodyMedium)
            else
              ...data.events.map((CalendarEventSummary event) {
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(event.title, style: textTheme.titleMedium),
                  subtitle: Text(
                    '${event.dateLabel} • ${event.timeLabel} • ${event.attendees.length} attendee(s)',
                  ),
                  trailing: TextButton(
                    onPressed:
                        onOpenMeeting == null ? null : () => onOpenMeeting!(event),
                    child: const Text('Open'),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}

class _ReminderCard extends StatelessWidget {
  const _ReminderCard({
    required this.data,
    this.onToggle,
    this.onEdit,
  });

  final ReminderWidgetData data;
  final ValueChanged<ReminderWidgetData>? onToggle;
  final ValueChanged<ReminderWidgetData>? onEdit;

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: NeoSpacing.cardPadding,
        child: Row(
          children: <Widget>[
            Checkbox(
              value: data.isCompleted,
              onChanged: onToggle == null ? null : (_) => onToggle!(data),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    data.title,
                    style: textTheme.titleMedium?.copyWith(
                      decoration: data.isCompleted
                          ? TextDecoration.lineThrough
                          : null,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(data.dueLabel, style: textTheme.bodySmall),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Edit reminder',
              onPressed: onEdit == null ? null : () => onEdit!(data),
              icon: const Icon(Icons.edit_outlined, size: 19),
            ),
          ],
        ),
      ),
    );
  }
}

class _SearchCard extends StatelessWidget {
  const _SearchCard({
    required this.data,
    this.onConnectTap,
    this.onRelatedQuestionTap,
  });

  final SearchWidgetData data;
  final VoidCallback? onConnectTap;
  final ValueChanged<String>? onRelatedQuestionTap;

  @override
  Widget build(BuildContext context) {
    if (!data.isConnected) {
      return _UnconnectedWidgetBody(
        icon: Icons.travel_explore_rounded,
        title: 'Smart Search: "${data.query}"',
        message: data.unconnectedReason ??
            'Live search API is not connected yet. NEO never fabricates sources or citations.',
        onConnectTap: onConnectTap,
      );
    }

    final TextTheme textTheme = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: NeoSpacing.cardPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('AI Summary', style: textTheme.titleMedium),
            if (data.aiSummary != null) ...<Widget>[
              const SizedBox(height: 6),
              Text(data.aiSummary!, style: textTheme.bodyLarge),
            ],
            if (data.sources.isNotEmpty) ...<Widget>[
              const SizedBox(height: 12),
              Text('Retrieved Sources', style: textTheme.labelLarge),
              const SizedBox(height: 6),
              ...data.sources.map((SearchSourceItem s) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text('${s.title} (${s.domain})', style: textTheme.bodySmall),
                );
              }),
            ],
            if (data.relatedQuestions.isNotEmpty) ...<Widget>[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: data.relatedQuestions.map((String q) {
                  return ActionChip(
                    label: Text(q),
                    onPressed: onRelatedQuestionTap == null
                        ? null
                        : () => onRelatedQuestionTap!(q),
                  );
                }).toList(),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _HealthCard extends StatelessWidget {
  const _HealthCard({required this.data, this.onConnectTap});
  final HealthWidgetData data;
  final VoidCallback? onConnectTap;

  @override
  Widget build(BuildContext context) {
    if (!data.isConnected) {
      return _UnconnectedWidgetBody(
        icon: Icons.favorite_outline_rounded,
        title: 'Health Connect',
        message: data.unconnectedReason ??
            'Health Connect authorization is required to read steps, sleep, activity, or heart rate.',
        onConnectTap: onConnectTap,
      );
    }

    final TextTheme textTheme = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: NeoSpacing.cardPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('Health Summary', style: textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(
              'Steps: ${data.steps ?? '--'} • Sleep: ${data.sleep ?? '--'}',
              style: textTheme.bodyLarge,
            ),
            if (data.activitySummary != null) ...<Widget>[
              const SizedBox(height: 4),
              Text(data.activitySummary!, style: textTheme.bodyMedium),
            ],
          ],
        ),
      ),
    );
  }
}

class _NavigationCard extends StatelessWidget {
  const _NavigationCard({
    required this.data,
    this.onConnectTap,
    this.onOpenMap,
  });

  final NavigationWidgetData data;
  final VoidCallback? onConnectTap;
  final VoidCallback? onOpenMap;

  @override
  Widget build(BuildContext context) {
    if (!data.isConnected) {
      return _UnconnectedWidgetBody(
        icon: Icons.map_outlined,
        title: 'Navigation & Maps',
        message: data.unconnectedReason ??
            'Maps & routing integration is not connected yet.',
        onConnectTap: onConnectTap,
      );
    }

    final TextTheme textTheme = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: NeoSpacing.cardPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(data.destination ?? 'Route', style: textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              '${data.routeSummary ?? ''} • ETA ${data.estimatedDuration ?? '--'}',
              style: textTheme.bodyMedium,
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: onOpenMap,
              icon: const Icon(Icons.directions_outlined, size: 18),
              label: const Text('Open Map'),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmailCard extends StatelessWidget {
  const _EmailCard({
    required this.data,
    this.onConnectTap,
    this.onOpenEmail,
  });

  final EmailWidgetData data;
  final VoidCallback? onConnectTap;
  final VoidCallback? onOpenEmail;

  @override
  Widget build(BuildContext context) {
    if (!data.isConnected) {
      return _UnconnectedWidgetBody(
        icon: Icons.mail_outline_rounded,
        title: 'Gmail',
        message: data.unconnectedReason ??
            'Gmail integration is not connected yet. Connect your account to inspect inbox threads.',
        onConnectTap: onConnectTap,
      );
    }

    final TextTheme textTheme = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: NeoSpacing.cardPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(data.subject ?? 'Email', style: textTheme.titleMedium),
            const SizedBox(height: 2),
            Text(
              'From ${data.sender ?? '--'} • ${data.receivedDate ?? ''}',
              style: textTheme.bodySmall,
            ),
            if (data.summary != null) ...<Widget>[
              const SizedBox(height: 8),
              Text(data.summary!, style: textTheme.bodyMedium),
            ],
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: onOpenEmail,
              icon: const Icon(Icons.open_in_new_rounded, size: 17),
              label: const Text('Open Email'),
            ),
          ],
        ),
      ),
    );
  }
}
