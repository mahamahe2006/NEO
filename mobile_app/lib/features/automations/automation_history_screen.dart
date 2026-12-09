import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/theme/neo_spacing.dart';
import '../../shared/models/neo_models.dart';
import '../../shared/providers/neo_providers.dart';
import '../../shared/widgets/neo_empty_state.dart';
import '../../shared/widgets/neo_status_chip.dart';

/// Displays automation execution logs, 7 task lifecycle statuses, steps,
/// error explanations, and safe retry actions.
class AutomationHistoryScreen extends ConsumerWidget {
  const AutomationHistoryScreen({super.key});

  NeoStatusTone _toneForStatus(AutomationTaskStatus status) {
    return switch (status) {
      AutomationTaskStatus.completed => NeoStatusTone.success,
      AutomationTaskStatus.failed => NeoStatusTone.error,
      AutomationTaskStatus.waitingForConfirmation => NeoStatusTone.warning,
      AutomationTaskStatus.requested ||
      AutomationTaskStatus.processing ||
      AutomationTaskStatus.executing =>
        NeoStatusTone.info,
      AutomationTaskStatus.cancelled => NeoStatusTone.neutral,
    };
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AutomationState state = ref.watch(automationProvider);
    final TextTheme textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Automation History')),
      body: SafeArea(
        child: state.tasks.isEmpty
            ? Center(
                child: Padding(
                  padding: NeoSpacing.pagePadding,
                  child: const NeoEmptyState(
                    icon: Icons.receipt_long_outlined,
                    title: 'No automation tasks executed yet',
                    description:
                        'When you trigger an automation or run a connector check, every step and status (Requested through Completed/Failed) appears here.',
                  ),
                ),
              )
            : ListView.separated(
                padding: NeoSpacing.pagePadding,
                itemCount: state.tasks.length,
                separatorBuilder: (_, _) => const SizedBox(height: 12),
                itemBuilder: (BuildContext context, int index) {
                  final AutomationTaskRecord task = state.tasks[index];
                  final String timeLabel =
                      DateFormat('MMM d, HH:mm').format(task.requestedAt);

                  return Card(
                    child: Padding(
                      padding: NeoSpacing.cardPadding,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              Expanded(
                                child: Text(
                                  task.taskName,
                                  style: textTheme.titleMedium,
                                ),
                              ),
                              NeoStatusChip(
                                label: task.status.label,
                                tone: _toneForStatus(task.status),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${task.category} • Requested $timeLabel',
                            style: textTheme.bodySmall,
                          ),
                          const SizedBox(height: 10),
                          Text('Execution Steps', style: textTheme.labelLarge),
                          const SizedBox(height: 4),
                          ...task.steps.map(
                            (String step) =>
                                Text(step, style: textTheme.bodySmall),
                          ),
                          if (task.completedActions.isNotEmpty) ...<Widget>[
                            const SizedBox(height: 8),
                            Text(
                              'Completed: ${task.completedActions.join(', ')}',
                              style: textTheme.bodySmall,
                            ),
                          ],
                          if (task.failedActions.isNotEmpty) ...<Widget>[
                            const SizedBox(height: 4),
                            Text(
                              'Failed: ${task.failedActions.join(', ')}',
                              style: textTheme.bodySmall?.copyWith(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ],
                          if (task.errorExplanation != null) ...<Widget>[
                            const SizedBox(height: 6),
                            Text(
                              task.errorExplanation!,
                              style: textTheme.bodyMedium,
                            ),
                          ],
                          if (task.isRetrySafe &&
                              task.status == AutomationTaskStatus.failed) ...<Widget>[
                            const SizedBox(height: 10),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: <Widget>[
                                TextButton(
                                  onPressed: () => ref
                                      .read(automationProvider.notifier)
                                      .cancelTask(task.id),
                                  child: const Text('Cancel'),
                                ),
                                const SizedBox(width: 8),
                                OutlinedButton.icon(
                                  onPressed: () => ref
                                      .read(automationProvider.notifier)
                                      .retryTask(task.id),
                                  icon: const Icon(
                                    Icons.refresh_rounded,
                                    size: 17,
                                  ),
                                  label: const Text('Retry Safely'),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }
}
