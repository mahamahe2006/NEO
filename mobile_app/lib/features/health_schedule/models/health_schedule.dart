import 'dart:convert';

/// Category of Smart Health Schedule.
enum HealthScheduleType {
  bedtime('bedtime', 'Bedtime'),
  wakeUp('wake_up', 'Wake-Up'),
  custom('custom', 'Custom Health');

  const HealthScheduleType(this.apiValue, this.label);

  final String apiValue;
  final String label;

  static HealthScheduleType fromString(String? raw) {
    switch ((raw ?? '').trim().toLowerCase()) {
      case 'bedtime':
      case 'sleep':
        return HealthScheduleType.bedtime;
      case 'wake_up':
      case 'wakeup':
      case 'wake':
        return HealthScheduleType.wakeUp;
      default:
        return HealthScheduleType.custom;
    }
  }
}

/// Optional automated device action executed at the scheduled target time.
enum HealthScheduleActionType {
  none('none', 'Reminder only'),
  lockScreen('lock_screen', 'Lock phone screen');

  const HealthScheduleActionType(this.apiValue, this.label);

  final String apiValue;
  final String label;

  static HealthScheduleActionType fromString(String? raw) {
    switch ((raw ?? '').trim().toLowerCase()) {
      case 'lock_screen':
      case 'lock':
      case 'lock_phone':
        return HealthScheduleActionType.lockScreen;
      default:
        return HealthScheduleActionType.none;
    }
  }
}

/// Supported recurrence rules for health reminders and bedtime schedules.
enum HealthScheduleRepeatMode {
  daily('daily', 'Every day'),
  weekdays('weekdays', 'Weekdays'),
  weekends('weekends', 'Weekends'),
  customDays('custom', 'Custom days'),
  once('once', 'Once'),
  interval('interval', 'Every few hours');

  const HealthScheduleRepeatMode(this.apiValue, this.label);

  final String apiValue;
  final String label;

  static HealthScheduleRepeatMode fromString(String? raw) {
    switch ((raw ?? '').trim().toLowerCase()) {
      case 'daily':
      case 'every_day':
        return HealthScheduleRepeatMode.daily;
      case 'weekdays':
        return HealthScheduleRepeatMode.weekdays;
      case 'weekends':
        return HealthScheduleRepeatMode.weekends;
      case 'custom':
      case 'custom_days':
        return HealthScheduleRepeatMode.customDays;
      case 'interval':
      case 'hourly':
        return HealthScheduleRepeatMode.interval;
      case 'once':
        return HealthScheduleRepeatMode.once;
      default:
        return HealthScheduleRepeatMode.daily;
    }
  }
}

/// Exact next fire timestamps computed cleanly across midnight and DST boundaries.
class ScheduledOccurrenceWindow {
  const ScheduledOccurrenceWindow({
    required this.nextActionAt,
    required this.nextNotificationAt,
  });

  final DateTime? nextActionAt;
  final DateTime? nextNotificationAt;
}

/// Conflict or validation report for a [HealthSchedule] candidate.
class ScheduleValidationResult {
  const ScheduleValidationResult({
    this.error,
    this.conflicts = const <HealthSchedule>[],
  });

  final String? error;
  final List<HealthSchedule> conflicts;

  bool get isValid => error == null;
  bool get hasConflicts => conflicts.isNotEmpty;
}

/// Immutable user-scoped Smart Health Schedule synced locally and optionally to PHP/MySQL.
class HealthSchedule {
  const HealthSchedule({
    required this.id,
    this.serverId,
    this.ownerUserId,
    required this.name,
    required this.type,
    required this.hour,
    required this.minute,
    this.advanceMinutes = 10,
    this.repeatMode = HealthScheduleRepeatMode.daily,
    this.repeatDays = const <int>{1, 2, 3, 4, 5, 6, 7},
    this.intervalHours = 0,
    this.actionType = HealthScheduleActionType.none,
    this.enabled = true,
    required this.timezone,
    required this.createdAt,
    required this.updatedAt,
    this.pendingSync = false,
    this.pendingDelete = false,
  });

  final String id;
  final int? serverId;
  final int? ownerUserId;
  final String name;
  final HealthScheduleType type;
  final int hour;
  final int minute;
  final int advanceMinutes;
  final HealthScheduleRepeatMode repeatMode;

  /// ISO weekday numbers: 1 = Monday .. 7 = Sunday.
  final Set<int> repeatDays;
  final int intervalHours;
  final HealthScheduleActionType actionType;
  final bool enabled;
  final String timezone;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool pendingSync;
  final bool pendingDelete;

  static const Set<int> allDays = <int>{1, 2, 3, 4, 5, 6, 7};
  static const Set<int> weekdaySet = <int>{1, 2, 3, 4, 5};
  static const Set<int> weekendSet = <int>{6, 7};

  /// Deterministic positive 31-bit notification ID so updates/cancellations never leak duplicates.
  int get notificationRequestId => _stablePositiveHash('$id:notify');

  /// Deterministic positive 31-bit alarm ID for the scheduled action (e.g. screen lock).
  int get actionRequestId => _stablePositiveHash('$id:action');

  String get formattedTime24 =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

  String get formattedTime12 => _format12Hour(hour, minute);

  String get formattedAdvanceTime12 {
    if (advanceMinutes <= 0) {
      return formattedTime12;
    }
    final int totalMinutes = ((hour * 60 + minute - advanceMinutes) % 1440 + 1440) % 1440;
    return _format12Hour(totalMinutes ~/ 60, totalMinutes % 60);
  }

  String get repeatSummary {
    switch (repeatMode) {
      case HealthScheduleRepeatMode.daily:
        return 'Every day';
      case HealthScheduleRepeatMode.weekdays:
        return 'Weekdays';
      case HealthScheduleRepeatMode.weekends:
        return 'Weekends';
      case HealthScheduleRepeatMode.once:
        return 'One time';
      case HealthScheduleRepeatMode.interval:
        return intervalHours <= 1
            ? 'Every hour'
            : 'Every $intervalHours hours';
      case HealthScheduleRepeatMode.customDays:
        if (repeatDays.length == 7) {
          return 'Every day';
        }
        const Map<int, String> names = <int, String>{
          1: 'Mon',
          2: 'Tue',
          3: 'Wed',
          4: 'Thu',
          5: 'Fri',
          6: 'Sat',
          7: 'Sun',
        };
        final List<int> sorted = repeatDays.toList()..sort();
        return sorted.map((int d) => names[d] ?? '').where((String s) => s.isNotEmpty).join(', ');
    }
  }

  Set<int> get effectiveDays {
    switch (repeatMode) {
      case HealthScheduleRepeatMode.daily:
        return allDays;
      case HealthScheduleRepeatMode.weekdays:
        return weekdaySet;
      case HealthScheduleRepeatMode.weekends:
        return weekendSet;
      case HealthScheduleRepeatMode.customDays:
        return repeatDays;
      case HealthScheduleRepeatMode.once:
      case HealthScheduleRepeatMode.interval:
        return const <int>{};
    }
  }

  /// Computes the next valid local/zone occurrence of both notification and action,
  /// properly supporting schedules crossing midnight (e.g., 12:05 AM bedtime with 15m advance = 11:50 PM prior day)
  /// and skipping times that already elapsed today.
  ScheduledOccurrenceWindow computeNextWindow(DateTime now) {
    if (!enabled) {
      return const ScheduledOccurrenceWindow(
        nextActionAt: null,
        nextNotificationAt: null,
      );
    }

    if (repeatMode == HealthScheduleRepeatMode.interval && intervalHours > 0) {
      final DateTime anchor = DateTime(now.year, now.month, now.day, hour, minute);
      DateTime candidateAction = anchor;
      while (!candidateAction.isAfter(now)) {
        candidateAction = candidateAction.add(Duration(hours: intervalHours));
      }
      DateTime? candidateNotify;
      if (advanceMinutes > 0) {
        candidateNotify = candidateAction.subtract(Duration(minutes: advanceMinutes));
        if (!candidateNotify.isAfter(now)) {
          final DateTime nextAction = candidateAction.add(Duration(hours: intervalHours));
          candidateNotify = nextAction.subtract(Duration(minutes: advanceMinutes));
        }
      } else {
        candidateNotify = candidateAction;
      }
      return ScheduledOccurrenceWindow(
        nextActionAt: candidateAction,
        nextNotificationAt: candidateNotify,
      );
    }

    DateTime? nextAction;
    DateTime? nextNotification;

    if (repeatMode == HealthScheduleRepeatMode.once) {
      DateTime actionToday = DateTime(now.year, now.month, now.day, hour, minute);
      if (!actionToday.isAfter(now)) {
        actionToday = DateTime(now.year, now.month, now.day + 1, hour, minute);
      }
      nextAction = actionToday;
      final DateTime notifyAt = actionToday.subtract(
        Duration(minutes: advanceMinutes),
      );
      nextNotification = notifyAt.isAfter(now) ? notifyAt : actionToday;
      return ScheduledOccurrenceWindow(
        nextActionAt: nextAction,
        nextNotificationAt: nextNotification,
      );
    }

    final Set<int> activeWeekdays = effectiveDays.isEmpty ? allDays : effectiveDays;

    // Scan up to 14 days ahead so midnight-crossing notification offsets on boundary days are caught.
    for (int dayOffset = 0; dayOffset <= 14; dayOffset++) {
      final DateTime candidateAction = DateTime(
        now.year,
        now.month,
        now.day + dayOffset,
        hour,
        minute,
      );
      if (!activeWeekdays.contains(candidateAction.weekday)) {
        continue;
      }
      if (nextAction == null && candidateAction.isAfter(now)) {
        nextAction = candidateAction;
      }
      final DateTime candidateNotify = candidateAction.subtract(
        Duration(minutes: advanceMinutes),
      );
      if (nextNotification == null && candidateNotify.isAfter(now)) {
        nextNotification = candidateNotify;
      }
      if (nextAction != null && nextNotification != null) {
        break;
      }
    }

    return ScheduledOccurrenceWindow(
      nextActionAt: nextAction,
      nextNotificationAt: nextNotification,
    );
  }

  /// Validates schedule bounds and checks for time/day overlaps against [existing].
  static ScheduleValidationResult validateCandidate(
    HealthSchedule candidate,
    List<HealthSchedule> existing,
  ) {
    if (candidate.name.trim().isEmpty) {
      return const ScheduleValidationResult(error: 'Schedule name is required.');
    }
    if (candidate.hour < 0 || candidate.hour > 23) {
      return const ScheduleValidationResult(error: 'Invalid hour selected.');
    }
    if (candidate.minute < 0 || candidate.minute > 59) {
      return const ScheduleValidationResult(error: 'Invalid minute selected.');
    }
    if (candidate.advanceMinutes < 0 || candidate.advanceMinutes > 120) {
      return const ScheduleValidationResult(
        error: 'Advance notification must be between 0 and 120 minutes.',
      );
    }
    if (candidate.repeatMode == HealthScheduleRepeatMode.customDays &&
        candidate.repeatDays.isEmpty) {
      return const ScheduleValidationResult(
        error: 'Select at least one day for custom repeat.',
      );
    }
    if (candidate.repeatMode == HealthScheduleRepeatMode.interval &&
        (candidate.intervalHours < 1 || candidate.intervalHours > 12)) {
      return const ScheduleValidationResult(
        error: 'Repeat interval must be between 1 and 12 hours.',
      );
    }

    final int candidateMinutes = candidate.hour * 60 + candidate.minute;
    final List<HealthSchedule> conflicts = <HealthSchedule>[];

    for (final HealthSchedule other in existing) {
      if (other.id == candidate.id || other.pendingDelete || !other.enabled) {
        continue;
      }
      final int otherMinutes = other.hour * 60 + other.minute;
      final bool daysOverlap = candidate.repeatMode == HealthScheduleRepeatMode.interval ||
          other.repeatMode == HealthScheduleRepeatMode.interval ||
          candidate.effectiveDays.isEmpty ||
          other.effectiveDays.isEmpty ||
          candidate.effectiveDays.intersection(other.effectiveDays).isNotEmpty;

      if (!daysOverlap) {
        continue;
      }
      final int diff = (candidateMinutes - otherMinutes).abs();
      final int wrapDiff = diff > 720 ? 1440 - diff : diff;
      if (wrapDiff == 0 ||
          (candidate.type == HealthScheduleType.bedtime &&
              other.type == HealthScheduleType.bedtime &&
              wrapDiff < 15)) {
        conflicts.add(other);
      }
    }

    return ScheduleValidationResult(conflicts: conflicts);
  }

  /// Generates clean user-facing notification copy matching the exact prompt specification.
  ({String title, String body}) buildNotificationCopy() {
    switch (type) {
      case HealthScheduleType.bedtime:
        return (
          title: 'NEOERA — Bedtime Reminder',
          body: advanceMinutes > 0
              ? 'Your bedtime is in $advanceMinutes minutes. Start preparing to rest.'
              : 'It is bedtime now. Time to rest and unwind.',
        );
      case HealthScheduleType.wakeUp:
        return (
          title: 'NEOERA — Wake-Up Reminder',
          body: advanceMinutes > 0
              ? 'Your wake-up schedule ($formattedTime12) starts in $advanceMinutes minutes.'
              : 'Good morning. Time to wake up and start your day.',
        );
      case HealthScheduleType.custom:
        final String cleanName = name.trim().isEmpty ? 'Health Reminder' : name.trim();
        return (
          title: 'NEOERA — $cleanName',
          body: advanceMinutes > 0
              ? '$cleanName is scheduled in $advanceMinutes minutes ($formattedTime12).'
              : '$cleanName — time for your scheduled health routine.',
        );
    }
  }

  HealthSchedule copyWith({
    String? id,
    int? serverId,
    bool clearServerId = false,
    int? ownerUserId,
    String? name,
    HealthScheduleType? type,
    int? hour,
    int? minute,
    int? advanceMinutes,
    HealthScheduleRepeatMode? repeatMode,
    Set<int>? repeatDays,
    int? intervalHours,
    HealthScheduleActionType? actionType,
    bool? enabled,
    String? timezone,
    DateTime? createdAt,
    DateTime? updatedAt,
    bool? pendingSync,
    bool? pendingDelete,
  }) {
    return HealthSchedule(
      id: id ?? this.id,
      serverId: clearServerId ? null : (serverId ?? this.serverId),
      ownerUserId: ownerUserId ?? this.ownerUserId,
      name: name ?? this.name,
      type: type ?? this.type,
      hour: hour ?? this.hour,
      minute: minute ?? this.minute,
      advanceMinutes: advanceMinutes ?? this.advanceMinutes,
      repeatMode: repeatMode ?? this.repeatMode,
      repeatDays: repeatDays ?? this.repeatDays,
      intervalHours: intervalHours ?? this.intervalHours,
      actionType: actionType ?? this.actionType,
      enabled: enabled ?? this.enabled,
      timezone: timezone ?? this.timezone,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      pendingSync: pendingSync ?? this.pendingSync,
      pendingDelete: pendingDelete ?? this.pendingDelete,
    );
  }

  Map<String, dynamic> toJson() {
    final List<int> days = repeatDays.toList()..sort();
    return <String, dynamic>{
      'id': id,
      'client_id': id,
      'server_id': serverId,
      'owner_user_id': ownerUserId,
      'name': name,
      'schedule_type': type.apiValue,
      'hour': hour,
      'minute': minute,
      'scheduled_time': formattedTime24,
      'advance_minutes': advanceMinutes,
      'repeat_mode': repeatMode.apiValue,
      'repeat_days': days,
      'interval_hours': intervalHours,
      'action_type': actionType.apiValue,
      'enabled': enabled,
      'timezone': timezone,
      'created_at': createdAt.toUtc().toIso8601String(),
      'updated_at': updatedAt.toUtc().toIso8601String(),
      'pending_sync': pendingSync,
      'pending_delete': pendingDelete,
    };
  }

  Map<String, dynamic> toApiPayload() {
    final List<int> days = repeatDays.toList()..sort();
    return <String, dynamic>{
      'client_id': id,
      'name': name.trim(),
      'schedule_type': type.apiValue,
      'scheduled_time': formattedTime24,
      'advance_minutes': advanceMinutes,
      'repeat_mode': repeatMode.apiValue,
      'repeat_days': days,
      'interval_hours': intervalHours,
      'action_type': actionType.apiValue,
      'enabled': enabled,
      'timezone': timezone,
    };
  }

  factory HealthSchedule.fromJson(Map<String, dynamic> json) {
    final String rawTime = (json['scheduled_time'] ?? '').toString();
    int parsedHour = json['hour'] is num ? (json['hour'] as num).toInt() : 23;
    int parsedMinute = json['minute'] is num ? (json['minute'] as num).toInt() : 0;
    if (rawTime.contains(':')) {
      final List<String> parts = rawTime.split(':');
      if (parts.length >= 2) {
        parsedHour = (int.tryParse(parts[0].trim()) ?? parsedHour).clamp(0, 23);
        parsedMinute = (int.tryParse(parts[1].trim()) ?? parsedMinute).clamp(0, 59);
      }
    }

    final Set<int> parsedDays = _parseDays(json['repeat_days']);
    final HealthScheduleRepeatMode parsedRepeat = HealthScheduleRepeatMode.fromString(
      (json['repeat_mode'] ?? '').toString(),
    );

    final int? parsedServerId = json['server_id'] is num
        ? (json['server_id'] as num).toInt()
        : (json['id'] is num ? (json['id'] as num).toInt() : null);

    final String clientId = (json['client_id'] ?? '').toString().trim();
    final String rawId = (json['id'] ?? '').toString().trim();
    final String resolvedId = clientId.isNotEmpty
        ? clientId
        : (rawId.isNotEmpty && int.tryParse(rawId) == null
            ? rawId
            : 'srv_${parsedServerId ?? DateTime.now().microsecondsSinceEpoch}');

    return HealthSchedule(
      id: resolvedId,
      serverId: parsedServerId,
      ownerUserId: json['owner_user_id'] is num
          ? (json['owner_user_id'] as num).toInt()
          : (json['user_id'] is num ? (json['user_id'] as num).toInt() : null),
      name: (json['name'] ?? 'Health Reminder').toString(),
      type: HealthScheduleType.fromString(json['schedule_type']?.toString()),
      hour: parsedHour,
      minute: parsedMinute,
      advanceMinutes: (json['advance_minutes'] is num
              ? (json['advance_minutes'] as num).toInt()
              : 10)
          .clamp(0, 120),
      repeatMode: parsedRepeat,
      repeatDays: parsedDays.isEmpty && parsedRepeat == HealthScheduleRepeatMode.daily
          ? allDays
          : parsedDays,
      intervalHours: (json['interval_hours'] is num
              ? (json['interval_hours'] as num).toInt()
              : 0)
          .clamp(0, 12),
      actionType: HealthScheduleActionType.fromString(json['action_type']?.toString()),
      enabled: json['enabled'] == true || json['enabled'] == 1 || json['enabled'] == '1',
      timezone: (json['timezone'] ?? 'UTC').toString(),
      createdAt: _parseDate(json['created_at']) ?? DateTime.now().toUtc(),
      updatedAt: _parseDate(json['updated_at']) ?? DateTime.now().toUtc(),
      pendingSync: json['pending_sync'] == true,
      pendingDelete: json['pending_delete'] == true,
    );
  }

  static String encodeList(List<HealthSchedule> items) =>
      jsonEncode(items.map((HealthSchedule e) => e.toJson()).toList());

  static List<HealthSchedule> decodeList(String? raw) {
    if (raw == null || raw.trim().isEmpty) {
      return <HealthSchedule>[];
    }
    try {
      final dynamic decoded = jsonDecode(raw);
      if (decoded is! List<dynamic>) {
        return <HealthSchedule>[];
      }
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(HealthSchedule.fromJson)
          .toList();
    } catch (_) {
      return <HealthSchedule>[];
    }
  }

  static Set<int> _parseDays(dynamic raw) {
    if (raw is String && raw.trim().isNotEmpty) {
      try {
        raw = jsonDecode(raw);
      } catch (_) {
        return <int>{};
      }
    }
    if (raw is List<dynamic>) {
      return raw
          .map((dynamic e) => e is num ? e.toInt() : int.tryParse(e.toString()))
          .whereType<int>()
          .where((int d) => d >= 1 && d <= 7)
          .toSet();
    }
    return <int>{};
  }

  static DateTime? _parseDate(dynamic raw) {
    if (raw is String && raw.trim().isNotEmpty) {
      return DateTime.tryParse(raw.trim());
    }
    return null;
  }

  static String _format12Hour(int h24, int min) {
    final String suffix = h24 >= 12 ? 'PM' : 'AM';
    final int h12 = h24 % 12 == 0 ? 12 : h24 % 12;
    return '$h12:${min.toString().padLeft(2, '0')} $suffix';
  }

  static int _stablePositiveHash(String value) {
    // 32-bit FNV-1a masked cleanly into positive 31-bit Android PendingIntent ID range.
    int hash = 0x811C9DC5;
    for (int i = 0; i < value.length; i++) {
      hash ^= value.codeUnitAt(i);
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return (hash & 0x7FFFFFFF).clamp(1000, 0x7FFFFFFE);
  }
}
