import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/neo_colors.dart';
import '../../../shared/widgets/neo_brand_pill.dart';
import '../../../shared/widgets/neo_pill_button.dart';
import '../../../shared/widgets/neo_scaffold_frame.dart';
import '../models/health_schedule.dart';
import '../providers/health_schedule_provider.dart';
import '../services/health_notification_service.dart';
import '../services/health_schedule_native_bridge.dart';
import '../widgets/schedule_editor_sheet.dart';

/// AI Settings -> Health & Wellness -> Smart Schedule screen.
/// Supports creating, editing, toggling, and deleting bedtime, wake-up, and custom
/// wellness reminders with advance local notifications and optional Android screen lock.
class SmartHealthScheduleScreen extends ConsumerStatefulWidget {
  const SmartHealthScheduleScreen({super.key});

  @override
  ConsumerState<SmartHealthScheduleScreen> createState() =>
      _SmartHealthScheduleScreenState();
}

class _SmartHealthScheduleScreenState
    extends ConsumerState<SmartHealthScheduleScreen>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Future<void>.microtask(
      () => ref
          .read(healthScheduleProvider.notifier)
          .refreshDiagnosticsAndReschedule(),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      unawaited(
        ref
            .read(healthScheduleProvider.notifier)
            .refreshDiagnosticsAndReschedule(),
      );
    }
  }

  Future<void> _openEditor({HealthSchedule? existing}) async {
    final HealthScheduleState currentState = ref.read(healthScheduleProvider);
    final HealthScheduleNotifier notifier =
        ref.read(healthScheduleProvider.notifier);

    final HealthSchedule? draft = await showHealthScheduleEditorSheet(
      context,
      existing: existing,
      allExisting: currentState.visibleSchedules,
      diagnostics: currentState.diagnostics,
      onRequestDeviceAdmin: notifier.requestDeviceAdminActivation,
      onDisableDeviceAdmin: notifier.disableDeviceAdmin,
    );

    if (draft == null || !mounted) {
      return;
    }

    final ({bool saved, String message, bool permissionDenied}) result =
        await notifier.saveSchedule(draft);
    if (!mounted) {
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(result.message)),
    );
  }

  Future<void> _explainAndRequestNotifications() async {
    final bool? proceed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dlgContext) {
        return AlertDialog(
          title: const Text('Notification Permission'),
          content: const Text(
            'NEOERA uses local notifications so advance bedtime reminders (e.g., 10 minutes before sleep) and wellness alerts arrive reliably even when the app is closed.',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dlgContext).pop(false),
              child: const Text('Not now'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dlgContext).pop(true),
              child: const Text('Allow'),
            ),
          ],
        );
      },
    );
    if (proceed != true || !mounted) {
      return;
    }

    final NotificationPermissionOutcome outcome = await ref
        .read(healthScheduleProvider.notifier)
        .requestNotificationPermission();
    if (!mounted) {
      return;
    }

    if (!outcome.granted && outcome.permanentlyDenied) {
      final bool? openSettings = await showDialog<bool>(
        context: context,
        builder: (BuildContext dlgContext) {
          return AlertDialog(
            title: const Text('Enable in System Settings'),
            content: Text(
              outcome.message ??
                  'Notifications are turned off in system settings.',
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(dlgContext).pop(false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dlgContext).pop(true),
                child: const Text('Open Settings'),
              ),
            ],
          );
        },
      );
      if (openSettings == true) {
        await ref
            .read(healthScheduleProvider.notifier)
            .openAppNotificationSettings();
      }
    }
  }

  Future<void> _explainAndOpenExactAlarms() async {
    final bool? open = await showDialog<bool>(
      context: context,
      builder: (BuildContext dlgContext) {
        return AlertDialog(
          title: const Text('Exact Timing Access'),
          content: const Text(
            'Android 12+ restricts exact alarms unless allowed in Special App Access.\n\nIf denied, NEOERA still delivers your health reminders using approximate battery-friendly timing, though bedtime lock timing may shift by a few minutes.',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dlgContext).pop(false),
              child: const Text('Keep Approximate'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dlgContext).pop(true),
              child: const Text('Open Settings'),
            ),
          ],
        );
      },
    );
    if (open == true) {
      await ref.read(healthScheduleProvider.notifier).openExactAlarmSettings();
    }
  }

  Future<void> _confirmDelete(HealthSchedule schedule) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dlgContext) {
        return AlertDialog(
          title: const Text('Delete Schedule?'),
          content: Text(
            'Remove "${schedule.name}" (${schedule.formattedTime12}) and cancel all pending reminders?',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dlgContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dlgContext).pop(true),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );
    if (confirmed == true) {
      await ref
          .read(healthScheduleProvider.notifier)
          .deleteSchedule(schedule.id);
    }
  }

  IconData _iconForType(HealthScheduleType type) {
    switch (type) {
      case HealthScheduleType.bedtime:
        return Icons.bedtime_outlined;
      case HealthScheduleType.wakeUp:
        return Icons.wb_sunny_outlined;
      case HealthScheduleType.custom:
        return Icons.favorite_outline_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final HealthScheduleState state = ref.watch(healthScheduleProvider);
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color accent = isDark ? NeoColors.accentAmber : colorScheme.primary;
    final HealthPlatformDiagnostics diag = state.diagnostics;
    final List<HealthSchedule> items = state.visibleSchedules;

    return NeoScaffoldFrame(
      child: Stack(
        children: <Widget>[
          Column(
            children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Row(
              children: <Widget>[
                NeoCircleIconButton(
                  icon: Icons.arrow_back_rounded,
                  tooltip: 'Back',
                  onPressed: () {
                    if (context.canPop()) {
                      context.pop();
                    } else {
                      context.go('/chat');
                    }
                  },
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Smart Schedule',
                        style: textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        'AI Settings • Health & Wellness',
                        style: textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                NeoCircleIconButton(
                  icon: state.isSyncing
                      ? Icons.sync_rounded
                      : Icons.refresh_rounded,
                  tooltip: 'Refresh permissions & sync',
                  onPressed: () async {
                    final notifier = ref.read(healthScheduleProvider.notifier);
                    await notifier.refreshDiagnosticsAndReschedule();
                    await notifier.syncWithBackend();
                  },
                ),
              ],
            ),
          ),

          Expanded(
            child: state.isLoading
                ? const Center(child: CircularProgressIndicator())
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                    children: <Widget>[
                      // Concise system status strip
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: isDark
                              ? NeoColors.darkSurfaceLow
                              : colorScheme.surface,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: colorScheme.outlineVariant
                                .withValues(alpha: 0.45),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              'Device Readiness (${diag.timezone})',
                              style: textTheme.labelLarge?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: <Widget>[
                                ActionChip(
                                  avatar: Icon(
                                    diag.notificationsEnabled
                                        ? Icons.notifications_active_outlined
                                        : Icons.notifications_off_outlined,
                                    size: 16,
                                    color: diag.notificationsEnabled
                                        ? accent
                                        : colorScheme.error,
                                  ),
                                  label: Text(
                                    diag.notificationsEnabled
                                        ? 'Notifications On'
                                        : 'Allow Notifications',
                                  ),
                                  onPressed: _explainAndRequestNotifications,
                                ),
                                if (diag.isAndroid)
                                  ActionChip(
                                    avatar: Icon(
                                      diag.canScheduleExactAlarms
                                          ? Icons.alarm_on_rounded
                                          : Icons.alarm_outlined,
                                      size: 16,
                                      color: diag.canScheduleExactAlarms
                                          ? accent
                                          : colorScheme.onSurfaceVariant,
                                    ),
                                    label: Text(
                                      diag.canScheduleExactAlarms
                                          ? 'Exact Timing On'
                                          : 'Enable Exact Timing',
                                    ),
                                    onPressed: _explainAndOpenExactAlarms,
                                  ),
                                if (diag.isAndroid)
                                  ActionChip(
                                    avatar: Icon(
                                      diag.isDeviceAdminActive
                                          ? Icons.lock_outline_rounded
                                          : Icons.lock_open_rounded,
                                      size: 16,
                                      color: diag.isDeviceAdminActive
                                          ? accent
                                          : colorScheme.onSurfaceVariant,
                                    ),
                                    label: Text(
                                      diag.isDeviceAdminActive
                                          ? 'Screen Lock Ready'
                                          : 'Screen Lock Off',
                                    ),
                                    onPressed: () async {
                                      final notifier = ref.read(
                                        healthScheduleProvider.notifier,
                                      );
                                      if (diag.isDeviceAdminActive) {
                                        await notifier.disableDeviceAdmin();
                                      } else {
                                        await notifier
                                            .requestDeviceAdminActivation();
                                      }
                                    },
                                  ),
                              ],
                            ),
                            if (diag.isAndroid &&
                                !diag.isBatteryOptimizationIgnored) ...<Widget>[
                              const SizedBox(height: 8),
                              GestureDetector(
                                onTap: () => ref
                                    .read(healthScheduleProvider.notifier)
                                    .openBatteryOptimizationSettings(),
                                child: Text(
                                  'Tip: Disable battery optimization if your device delays alarms while asleep.',
                                  style: textTheme.bodySmall?.copyWith(
                                    color: accent,
                                    decoration: TextDecoration.underline,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),

                      if (state.lastSyncError != null) ...<Widget>[
                        const SizedBox(height: 10),
                        Text(
                          state.lastSyncError!,
                          style: textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],

                      const SizedBox(height: 16),

                      if (items.isEmpty)
                        Container(
                          padding: const EdgeInsets.all(22),
                          decoration: BoxDecoration(
                            color: isDark
                                ? NeoColors.darkSurfaceLow
                                : colorScheme.surface,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: colorScheme.outlineVariant
                                  .withValues(alpha: 0.45),
                            ),
                          ),
                          child: Column(
                            children: <Widget>[
                              Icon(
                                Icons.bedtime_outlined,
                                size: 36,
                                color: accent,
                              ),
                              const SizedBox(height: 10),
                              Text(
                                'No Health Schedules Yet',
                                style: textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Set up a bedtime wind-down reminder, wake-up routine, or custom hydration schedule.',
                                textAlign: TextAlign.center,
                                style: textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 16),
                              NeoPrimaryPillButton(
                                label: 'Create Bedtime Schedule',
                                onPressed: () => _openEditor(),
                              ),
                            ],
                          ),
                        )
                      else
                        ...items.map((HealthSchedule item) {
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? NeoColors.darkSurfaceLow
                                    : colorScheme.surface,
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(
                                  color: item.enabled
                                      ? accent.withValues(alpha: 0.40)
                                      : colorScheme.outlineVariant
                                          .withValues(alpha: 0.45),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Row(
                                    children: <Widget>[
                                      Icon(
                                        _iconForType(item.type),
                                        color: item.enabled
                                            ? accent
                                            : colorScheme.onSurfaceVariant,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: <Widget>[
                                            Text(
                                              item.name,
                                              style: textTheme.titleMedium
                                                  ?.copyWith(
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            Text(
                                              '${item.formattedTime12} • ${item.repeatSummary}',
                                              style: textTheme.bodySmall
                                                  ?.copyWith(
                                                color: colorScheme
                                                    .onSurfaceVariant,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Switch.adaptive(
                                        value: item.enabled,
                                        onChanged: (bool val) => ref
                                            .read(
                                              healthScheduleProvider.notifier,
                                            )
                                            .toggleSchedule(item.id, val),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: <Widget>[
                                      Text(
                                        item.advanceMinutes > 0
                                            ? 'Notify ${item.advanceMinutes}m before (${item.formattedAdvanceTime12})'
                                            : 'Notify at ${item.formattedTime12}',
                                        style: textTheme.bodySmall?.copyWith(
                                          color: colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                      if (item.actionType ==
                                          HealthScheduleActionType.lockScreen)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: accent.withValues(
                                              alpha: 0.14,
                                            ),
                                            borderRadius:
                                                BorderRadius.circular(99),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: <Widget>[
                                              Icon(
                                                Icons.lock_outline_rounded,
                                                size: 13,
                                                color: accent,
                                              ),
                                              const SizedBox(width: 4),
                                              Text(
                                                'Lock screen',
                                                style: textTheme.labelSmall
                                                    ?.copyWith(
                                                  color: accent,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.end,
                                    children: <Widget>[
                                      TextButton.icon(
                                        onPressed: () =>
                                            _openEditor(existing: item),
                                        icon: const Icon(
                                          Icons.edit_outlined,
                                          size: 17,
                                        ),
                                        label: const Text('Edit'),
                                      ),
                                      TextButton.icon(
                                        onPressed: () => _confirmDelete(item),
                                        icon: Icon(
                                          Icons.delete_outline_rounded,
                                          size: 17,
                                          color: colorScheme.error,
                                        ),
                                        label: Text(
                                          'Delete',
                                          style: TextStyle(
                                            color: colorScheme.error,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          );
                        }),
                    ],
                  ),
          ),
        ],
      ),
          Positioned(
            right: 16,
            bottom: 16,
            child: SafeArea(
              child: FloatingActionButton.extended(
                onPressed: () => _openEditor(),
                backgroundColor: accent,
                foregroundColor: isDark ? NeoColors.darkOnPrimary : Colors.white,
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add Schedule'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
