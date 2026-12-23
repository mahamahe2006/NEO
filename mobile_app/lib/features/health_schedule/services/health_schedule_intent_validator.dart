import '../models/health_schedule.dart';

/// Intent operations recognized from Qwen2.5 / PHP NLU payloads for Smart Health Scheduling.
enum SmartScheduleIntentKind {
  create,
  update,
  toggle,
  delete,
}

/// Validated, safe-to-confirm Smart Health Schedule command parsed from untrusted AI JSON.
class ValidatedScheduleIntent {
  const ValidatedScheduleIntent({
    required this.kind,
    required this.scheduleType,
    required this.name,
    this.hour,
    this.minute,
    this.advanceMinutes,
    this.repeatMode,
    this.repeatDays,
    this.intervalHours,
    this.actionType,
    this.enabled,
    this.requiresExplicitConfirmation = false,
  });

  final SmartScheduleIntentKind kind;
  final HealthScheduleType scheduleType;
  final String name;
  final int? hour;
  final int? minute;
  final int? advanceMinutes;
  final HealthScheduleRepeatMode? repeatMode;
  final Set<int>? repeatDays;
  final int? intervalHours;
  final HealthScheduleActionType? actionType;
  final bool? enabled;
  final bool requiresExplicitConfirmation;

  bool get requestsScreenLock => actionType == HealthScheduleActionType.lockScreen;
}

/// Validates and sanitizes untrusted AI / backend JSON payloads before touching
/// device notifications, exact alarms, or Android DevicePolicyManager locks.
class HealthScheduleIntentValidator {
  HealthScheduleIntentValidator._();

  static ValidatedScheduleIntent? parseAndValidate(Map<String, dynamic> payload) {
    final String rawIntent = (payload['intent'] ?? '').toString().trim().toLowerCase();
    final SmartScheduleIntentKind kind;
    switch (rawIntent) {
      case 'create_schedule':
      case 'create_health_schedule':
        kind = SmartScheduleIntentKind.create;
        break;
      case 'update_schedule':
      case 'update_health_schedule':
        kind = SmartScheduleIntentKind.update;
        break;
      case 'toggle_schedule':
      case 'disable_schedule':
      case 'enable_schedule':
        kind = SmartScheduleIntentKind.toggle;
        break;
      case 'delete_schedule':
      case 'remove_schedule':
        kind = SmartScheduleIntentKind.delete;
        break;
      default:
        return null;
    }

    final HealthScheduleType scheduleType = HealthScheduleType.fromString(
      payload['schedule_type']?.toString(),
    );

    final String rawName = (payload['name'] ?? '').toString().trim();
    final String safeName = rawName.isNotEmpty
        ? rawName.substring(0, rawName.length > 80 ? 80 : rawName.length)
        : scheduleType.label;

    int? hour;
    int? minute;
    final String rawTime = (payload['time'] ?? payload['scheduled_time'] ?? '')
        .toString()
        .trim();
    if (rawTime.isNotEmpty) {
      final ({int hour, int minute})? parsed = _parseTime24Or12(rawTime);
      if (parsed == null) {
        return null;
      }
      hour = parsed.hour;
      minute = parsed.minute;
    }

    int? advanceMinutes;
    final dynamic rawOffset =
        payload['notification_offset_minutes'] ?? payload['advance_minutes'];
    if (rawOffset != null) {
      final int? parsedOffset =
          rawOffset is num ? rawOffset.toInt() : int.tryParse(rawOffset.toString());
      if (parsedOffset == null || parsedOffset < 0 || parsedOffset > 120) {
        return null;
      }
      advanceMinutes = parsedOffset;
    }

    int? intervalHours;
    final dynamic rawInterval = payload['interval_hours'];
    if (rawInterval != null) {
      final int? parsedInterval = rawInterval is num
          ? rawInterval.toInt()
          : int.tryParse(rawInterval.toString());
      if (parsedInterval == null || parsedInterval < 1 || parsedInterval > 12) {
        return null;
      }
      intervalHours = parsedInterval;
    }

    HealthScheduleRepeatMode? repeatMode;
    if (payload['repeat'] != null || payload['repeat_mode'] != null) {
      repeatMode = HealthScheduleRepeatMode.fromString(
        (payload['repeat'] ?? payload['repeat_mode']).toString(),
      );
    } else if (intervalHours != null) {
      repeatMode = HealthScheduleRepeatMode.interval;
    }

    Set<int>? repeatDays;
    final dynamic rawDays = payload['repeat_days'];
    if (rawDays is List) {
      repeatDays = rawDays
          .map((dynamic e) => e is num ? e.toInt() : int.tryParse(e.toString()))
          .whereType<int>()
          .where((int d) => d >= 1 && d <= 7)
          .toSet();
    }

    final HealthScheduleActionType? actionType = payload.containsKey('action') ||
            payload.containsKey('action_type')
        ? HealthScheduleActionType.fromString(
            (payload['action'] ?? payload['action_type']).toString(),
          )
        : null;

    bool? enabled;
    if (rawIntent == 'disable_schedule') {
      enabled = false;
    } else if (rawIntent == 'enable_schedule') {
      enabled = true;
    } else if (payload.containsKey('enabled')) {
      enabled = payload['enabled'] == true || payload['enabled'] == 1;
    }

    if (kind == SmartScheduleIntentKind.create && hour == null) {
      if (scheduleType == HealthScheduleType.bedtime) {
        hour = 23;
        minute = 0;
      } else if (scheduleType == HealthScheduleType.wakeUp) {
        hour = 7;
        minute = 0;
      } else if (intervalHours != null) {
        hour = 9;
        minute = 0;
      } else {
        return null;
      }
    }

    // Require explicit interactive confirmation for sensitive screen lock actions
    // or creation/modification triggered from natural language.
    final bool needsConfirm =
        actionType == HealthScheduleActionType.lockScreen ||
        kind == SmartScheduleIntentKind.create ||
        kind == SmartScheduleIntentKind.update;

    return ValidatedScheduleIntent(
      kind: kind,
      scheduleType: scheduleType,
      name: safeName,
      hour: hour,
      minute: minute,
      advanceMinutes: advanceMinutes,
      repeatMode: repeatMode,
      repeatDays: repeatDays,
      intervalHours: intervalHours,
      actionType: actionType,
      enabled: enabled,
      requiresExplicitConfirmation: needsConfirm,
    );
  }

  static ({int hour, int minute})? _parseTime24Or12(String raw) {
    final RegExp rx = RegExp(
      r'^(\d{1,2})(?::(\d{2}))?\s*(am|pm|a\.m\.|p\.m\.)?$',
      caseSensitive: false,
    );
    final RegExpMatch? m = rx.firstMatch(raw.trim());
    if (m == null) {
      return null;
    }
    int? h = int.tryParse(m.group(1)!);
    final int min = int.tryParse(m.group(2) ?? '0') ?? -1;
    final String meridiem = (m.group(3) ?? '').toLowerCase().replaceAll('.', '');
    if (h == null || min < 0 || min > 59) {
      return null;
    }
    if (meridiem.isNotEmpty) {
      if (h < 1 || h > 12) {
        return null;
      }
      if (meridiem == 'pm' && h != 12) {
        h += 12;
      } else if (meridiem == 'am' && h == 12) {
        h = 0;
      }
    } else if (h < 0 || h > 23) {
      return null;
    }
    return (hour: h, minute: min);
  }
}
