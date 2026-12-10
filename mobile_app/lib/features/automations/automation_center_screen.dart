import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/router/neo_router.dart';
import '../../core/services/permission_service.dart';
import '../../core/theme/neo_spacing.dart';
import '../../shared/models/neo_models.dart';
import '../../shared/providers/neo_providers.dart';
import '../../shared/widgets/neo_status_chip.dart';

/// Automation Center listing all 10 integration categories with connection
/// status, permission status, enable/disable switches, and configure sheets.
class AutomationCenterScreen extends ConsumerWidget {
  const AutomationCenterScreen({super.key});

  (String, NeoStatusTone) _permissionMeta(NeoPermissionState state) {
    return switch (state) {
      NeoPermissionState.granted => ('Permission Granted', NeoStatusTone.success),
      NeoPermissionState.denied => ('Permission Denied', NeoStatusTone.warning),
      NeoPermissionState.permanentlyDenied =>
        ('Blocked in Settings', NeoStatusTone.error),
      NeoPermissionState.unavailableOnPlatform =>
        ('Device Only', NeoStatusTone.neutral),
      NeoPermissionState.unknown => ('Not Requested', NeoStatusTone.neutral),
    };
  }

  void _openConfigureSheet(
    BuildContext context,
    WidgetRef ref,
    AutomationCategoryState item,
  ) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Icon(item.meta.icon, size: 24),
                    const SizedBox(width: 10),
                    Text(
                      item.meta.name,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  item.meta.description,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 12),
                Text(
                  'Required Authorization: ${item.meta.permissionLabel}',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                const SizedBox(height: 6),
                Text(
                  'OAuth & server tool connectors run through the PHP backend. In UI-only mode, enabling a device-level category checks runtime permission cleanly without faking cloud authorization.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 16),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(sheetContext),
                        child: const Text('Close'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        onPressed: () {
                          ref
                              .read(automationProvider.notifier)
                              .recordLocalTaskRequest(
                                taskName: 'Verify ${item.meta.name} connector',
                                category: item.meta.name,
                              );
                          Navigator.pop(sheetContext);
                          context.push(NeoRoutes.automationHistory);
                        },
                        child: const Text('Log Test Check'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AutomationState state = ref.watch(automationProvider);
    final TextTheme textTheme = Theme.of(context).textTheme;

    return SafeArea(
      child: ListView(
        padding: NeoSpacing.pagePadding,
        children: <Widget>[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Expanded(
                child: Text('Automation Center', style: textTheme.headlineSmall),
              ),
              TextButton.icon(
                onPressed: () => context.push(NeoRoutes.automationHistory),
                icon: const Icon(Icons.receipt_long_outlined, size: 18),
                label: const Text('Task History'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Manage integrations, runtime permissions, and execution rules.',
            style: textTheme.bodyMedium,
          ),
          const SizedBox(height: 16),
          ...state.categories.map((AutomationCategoryState item) {
            final (String permLabel, NeoStatusTone permTone) =
                _permissionMeta(item.permissionState);
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Card(
                child: Padding(
                  padding: NeoSpacing.cardPadding,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: Theme.of(context)
                                  .colorScheme
                                  .primary
                                  .withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(
                              item.meta.icon,
                              size: 21,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(item.meta.name, style: textTheme.titleMedium),
                                Text(
                                  item.meta.description,
                                  style: textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          Switch(
                            value: item.isEnabled,
                            onChanged: (bool value) => ref
                                .read(automationProvider.notifier)
                                .toggleCategory(item.meta.id, value),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: <Widget>[
                          NeoStatusChip(
                            label: item.isConnected
                                ? 'Connected'
                                : 'Backend Not Connected',
                            tone: item.isConnected
                                ? NeoStatusTone.success
                                : NeoStatusTone.warning,
                          ),
                          NeoStatusChip(label: permLabel, tone: permTone),
                        ],
                      ),
                      if (item.recentActivity != null) ...<Widget>[
                        const SizedBox(height: 8),
                        Text(
                          'Activity: ${item.recentActivity}',
                          style: textTheme.bodySmall,
                        ),
                      ],
                      const SizedBox(height: 10),
                      Align(
                        alignment: Alignment.centerRight,
                        child: OutlinedButton(
                          onPressed: () =>
                              _openConfigureSheet(context, ref, item),
                          child: const Text('Configure'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}
