import 'package:flutter/material.dart';

import '../../../core/theme/neo_colors.dart';
import '../../../shared/widgets/neo_motion.dart';
import '../../../shared/widgets/neo_pill_button.dart';
import '../models/health_schedule.dart';
import '../services/health_schedule_native_bridge.dart';

/// Modal bottom sheet for creating or editing a Smart Health Schedule.
Future<HealthSchedule?> showHealthScheduleEditorSheet(
  BuildContext context, {
  HealthSchedule? existing,
  required List<HealthSchedule> allExisting,
  required HealthPlatformDiagnostics diagnostics,
  required Future<bool> Function() onRequestDeviceAdmin,
  required Future<bool> Function() onDisableDeviceAdmin,
}) {
  return showModalBottomSheet<HealthSchedule>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    sheetAnimationStyle: NeoMotion.sheetAnimationStyle,
    builder: (BuildContext sheetContext) {
      return _ScheduleEditorSheet(
        existing: existing,
        allExisting: allExisting,
        diagnostics: diagnostics,
        onRequestDeviceAdmin: onRequestDeviceAdmin,
        onDisableDeviceAdmin: onDisableDeviceAdmin,
      );
    },
  );
}

class _ScheduleEditorSheet extends StatefulWidget {
  const _ScheduleEditorSheet({
    this.existing,
    required this.allExisting,
    required this.diagnostics,
    required this.onRequestDeviceAdmin,
    required this.onDisableDeviceAdmin,
  });

  final HealthSchedule? existing;
  final List<HealthSchedule> allExisting;
  final HealthPlatformDiagnostics diagnostics;
  final Future<bool> Function() onRequestDeviceAdmin;
  final Future<bool> Function() onDisableDeviceAdmin;

  @override
  State<_ScheduleEditorSheet> createState() => _ScheduleEditorSheetState();
}

class _ScheduleEditorSheetState extends State<_ScheduleEditorSheet> {
  final TextEditingController _nameController = TextEditingController();
  late HealthScheduleType _type;
  late TimeOfDay _time;
  late int _advanceMinutes;
  late HealthScheduleRepeatMode _repeatMode;
  late Set<int> _repeatDays;
  late int _intervalHours;
  late bool _lockScreenEnabled;
  late bool _enabled;
  late bool _deviceAdminActive;

  String? _validationError;
  List<HealthSchedule> _conflicts = <HealthSchedule>[];

  @override
  void initState() {
    super.initState();
    final HealthSchedule? e = widget.existing;
    _type = e?.type ?? HealthScheduleType.bedtime;
    _nameController.text = e?.name ?? _defaultNameForType(_type);
    _time = TimeOfDay(hour: e?.hour ?? 23, minute: e?.minute ?? 0);
    _advanceMinutes = e?.advanceMinutes ?? 10;
    _repeatMode = e?.repeatMode ?? HealthScheduleRepeatMode.daily;
    _repeatDays = Set<int>.from(e?.repeatDays ?? HealthSchedule.allDays);
    _intervalHours = e?.intervalHours ?? 2;
    _lockScreenEnabled = e?.actionType == HealthScheduleActionType.lockScreen;
    _enabled = e?.enabled ?? true;
    _deviceAdminActive = widget.diagnostics.isDeviceAdminActive;
    _recomputeConflicts();
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  String _defaultNameForType(HealthScheduleType type) {
    switch (type) {
      case HealthScheduleType.bedtime:
        return 'Bedtime';
      case HealthScheduleType.wakeUp:
        return 'Wake-Up Reminder';
      case HealthScheduleType.custom:
        return 'Drink Water';
    }
  }

  HealthSchedule _buildDraft() {
    final DateTime now = DateTime.now().toUtc();
    return HealthSchedule(
      id: widget.existing?.id ?? 'sched_${now.microsecondsSinceEpoch}',
      serverId: widget.existing?.serverId,
      ownerUserId: widget.existing?.ownerUserId,
      name: _nameController.text.trim(),
      type: _type,
      hour: _time.hour,
      minute: _time.minute,
      advanceMinutes: _advanceMinutes,
      repeatMode: _repeatMode,
      repeatDays: _repeatMode == HealthScheduleRepeatMode.daily
          ? HealthSchedule.allDays
          : (_repeatMode == HealthScheduleRepeatMode.weekdays
              ? HealthSchedule.weekdaySet
              : (_repeatMode == HealthScheduleRepeatMode.weekends
                  ? HealthSchedule.weekendSet
                  : _repeatDays)),
      intervalHours:
          _repeatMode == HealthScheduleRepeatMode.interval ? _intervalHours : 0,
      actionType: _lockScreenEnabled
          ? HealthScheduleActionType.lockScreen
          : HealthScheduleActionType.none,
      enabled: _enabled,
      timezone: widget.diagnostics.timezone.isNotEmpty
          ? widget.diagnostics.timezone
          : (widget.existing?.timezone ?? 'UTC'),
      createdAt: widget.existing?.createdAt ?? now,
      updatedAt: now,
      pendingSync: true,
    );
  }

  void _recomputeConflicts() {
    final ScheduleValidationResult result = HealthSchedule.validateCandidate(
      _buildDraft(),
      widget.allExisting,
    );
    _validationError = result.error;
    _conflicts = result.conflicts;
  }

  Future<void> _pickTime() async {
    final TimeOfDay? picked = await showTimePicker(
      context: context,
      initialTime: _time,
    );
    if (picked == null || !mounted) {
      return;
    }
    setState(() {
      _time = picked;
      _recomputeConflicts();
    });
  }

  Future<void> _handleLockToggle(bool nextValue) async {
    if (!nextValue) {
      setState(() => _lockScreenEnabled = false);
      return;
    }

    if (!widget.diagnostics.supportsScreenLock) {
      setState(() => _lockScreenEnabled = false);
      await showDialog<void>(
        context: context,
        builder: (BuildContext dlgContext) {
          return AlertDialog(
            title: const Text('Android-Only Screen Lock'),
            content: const Text(
              'iOS does not allow third-party apps to programmatically lock the entire device. Your health and bedtime notifications will still trigger cleanly on iOS; for automatic bedtime screen lockups, use Apple Screen Time Downtime in Settings.',
            ),
            actions: <Widget>[
              FilledButton(
                onPressed: () => Navigator.of(dlgContext).pop(),
                child: const Text('Understood'),
              ),
            ],
          );
        },
      );
      return;
    }

    if (_deviceAdminActive) {
      setState(() => _lockScreenEnabled = true);
      return;
    }

    final bool? proceed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dlgContext) {
        return AlertDialog(
          title: const Text('Allow Screen Lock Permission'),
          content: const Text(
            'When enabled, NEOERA will lock your Android phone screen automatically at your scheduled bedtime.\n\nAndroid requires explicit Device Administrator authorization for screen locking. You can disable this anytime in Smart Schedule or Android Settings.',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dlgContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dlgContext).pop(true),
              child: const Text('Continue to Android'),
            ),
          ],
        );
      },
    );

    if (proceed != true || !mounted) {
      return;
    }

    final bool activated = await widget.onRequestDeviceAdmin();
    if (!mounted) {
      return;
    }
    setState(() {
      _deviceAdminActive = activated;
      _lockScreenEnabled = activated;
    });

    if (!activated) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Device administrator was not enabled. Bedtime reminder will still notify without locking.',
          ),
        ),
      );
    }
  }

  void _submit() {
    final HealthSchedule draft = _buildDraft();
    final ScheduleValidationResult validation = HealthSchedule.validateCandidate(
      draft,
      widget.allExisting,
    );
    if (!validation.isValid) {
      setState(() {
        _validationError = validation.error;
        _conflicts = validation.conflicts;
      });
      return;
    }
    Navigator.of(context).pop(draft);
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color accent = isDark ? NeoColors.accentAmber : colorScheme.primary;
    final HealthSchedule preview = _buildDraft();

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          12,
          12,
          12,
          MediaQuery.viewInsetsOf(context).bottom + 12,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.86,
          ),
          child: Material(
            color: isDark ? NeoColors.darkSurfaceLow : colorScheme.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
              side: BorderSide(
                color: accent.withValues(alpha: isDark ? 0.32 : 0.24),
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color:
                            colorScheme.outlineVariant.withValues(alpha: 0.7),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    widget.existing == null
                        ? 'New Smart Schedule'
                        : 'Edit Smart Schedule',
                    style: textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[

                // Type selector
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: HealthScheduleType.values.map((HealthScheduleType item) {
                    final bool selected = _type == item;
                    return ChoiceChip(
                      selected: selected,
                      label: Text(item.label),
                      onSelected: (_) {
                        setState(() {
                          final String prevDefault = _defaultNameForType(_type);
                          _type = item;
                          if (_nameController.text.trim().isEmpty ||
                              _nameController.text.trim() == prevDefault) {
                            _nameController.text = _defaultNameForType(item);
                          }
                          if (item == HealthScheduleType.wakeUp &&
                              widget.existing == null) {
                            _time = const TimeOfDay(hour: 7, minute: 0);
                            _lockScreenEnabled = false;
                          } else if (item == HealthScheduleType.bedtime &&
                              widget.existing == null) {
                            _time = const TimeOfDay(hour: 23, minute: 0);
                          }
                          _recomputeConflicts();
                        });
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),

                // Name
                TextFormField(
                  controller: _nameController,
                  onChanged: (_) => setState(_recomputeConflicts),
                  decoration: const InputDecoration(
                    labelText: 'Schedule name',
                    hintText: 'e.g., Bedtime, Drink Water',
                  ),
                ),
                const SizedBox(height: 14),

                // Time tile
                Material(
                  color: isDark
                      ? NeoColors.darkSurfaceContainer
                      : colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(16),
                  child: InkWell(
                    onTap: _pickTime,
                    borderRadius: BorderRadius.circular(16),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      child: Row(
                        children: <Widget>[
                          Icon(Icons.schedule_rounded, color: accent),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  'Scheduled Time',
                                  style: textTheme.labelMedium?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                ),
                                Text(
                                  preview.formattedTime12,
                                  style: textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            'Change',
                            style: textTheme.labelLarge?.copyWith(color: accent),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),

                // Advance notification offset
                Text(
                  'Notify before',
                  style: textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <int>[0, 5, 10, 15, 30].map((int mins) {
                    return ChoiceChip(
                      selected: _advanceMinutes == mins,
                      label: Text(mins == 0 ? 'At time' : '$mins min'),
                      onSelected: (_) => setState(() => _advanceMinutes = mins),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 6),
                Text(
                  _advanceMinutes > 0
                      ? 'Advance reminder at ${preview.formattedAdvanceTime12}'
                      : 'Notification fires at ${preview.formattedTime12}',
                  style: textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 14),

                // Repeat selector
                Text(
                  'Repeat',
                  style: textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: HealthScheduleRepeatMode.values
                      .map((HealthScheduleRepeatMode mode) {
                    return ChoiceChip(
                      selected: _repeatMode == mode,
                      label: Text(mode.label),
                      onSelected: (_) {
                        setState(() {
                          _repeatMode = mode;
                          _recomputeConflicts();
                        });
                      },
                    );
                  }).toList(),
                ),
                if (_repeatMode == HealthScheduleRepeatMode.customDays) ...<Widget>[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    children: const <int, String>{
                      1: 'M',
                      2: 'T',
                      3: 'W',
                      4: 'T',
                      5: 'F',
                      6: 'S',
                      7: 'S',
                    }.entries.map((MapEntry<int, String> day) {
                      final bool active = _repeatDays.contains(day.key);
                      return FilterChip(
                        selected: active,
                        label: Text(day.value),
                        onSelected: (bool v) {
                          setState(() {
                            if (v) {
                              _repeatDays.add(day.key);
                            } else {
                              _repeatDays.remove(day.key);
                            }
                            _recomputeConflicts();
                          });
                        },
                      );
                    }).toList(),
                  ),
                ],
                if (_repeatMode == HealthScheduleRepeatMode.interval) ...<Widget>[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    children: <int>[1, 2, 3, 4, 6].map((int h) {
                      return ChoiceChip(
                        selected: _intervalHours == h,
                        label: Text('Every ${h}h'),
                        onSelected: (_) => setState(() => _intervalHours = h),
                      );
                    }).toList(),
                  ),
                ],
                const SizedBox(height: 14),

                // Optional Android screen lock switch
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Lock my phone at the scheduled time'),
                  subtitle: Text(
                    widget.diagnostics.supportsScreenLock
                        ? (_deviceAdminActive
                            ? 'Device Administrator active — locks phone screen cleanly at ${preview.formattedTime12}.'
                            : 'Android Device Administrator approval required when turned on.')
                        : 'Not supported on iOS; health reminders still fire normally.',
                    style: textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  value: _lockScreenEnabled,
                  onChanged: _handleLockToggle,
                ),
                if (widget.diagnostics.supportsScreenLock && _deviceAdminActive)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () async {
                        await widget.onDisableDeviceAdmin();
                        if (mounted) {
                          setState(() {
                            _deviceAdminActive = false;
                            _lockScreenEnabled = false;
                          });
                        }
                      },
                      icon: const Icon(Icons.admin_panel_settings_outlined, size: 18),
                      label: const Text('Disable Device Admin'),
                    ),
                  ),

                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Schedule active'),
                  value: _enabled,
                  onChanged: (bool value) => setState(() => _enabled = value),
                ),

                if (_validationError != null) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    _validationError!,
                    style: textTheme.bodySmall?.copyWith(color: colorScheme.error),
                  ),
                ] else if (_conflicts.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    'Overlaps with "${_conflicts.first.name}" (${_conflicts.first.formattedTime12}). Saving keeps both active.',
                    style: textTheme.bodySmall?.copyWith(color: accent),
                  ),
                ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => Navigator.of(context).pop(),
                          child: const Text('Cancel'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 2,
                        child: NeoPrimaryPillButton(
                          label: widget.existing == null
                              ? 'Save Schedule'
                              : 'Update Schedule',
                          onPressed: _submit,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
