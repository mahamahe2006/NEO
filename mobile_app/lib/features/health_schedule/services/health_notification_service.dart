import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../models/health_schedule.dart';
import 'health_schedule_native_bridge.dart';

/// Tracks scheduled local notification IDs for verification and clean cancellation.
class ScheduledNotificationEntry {
  const ScheduledNotificationEntry({
    required this.id,
    required this.scheduleId,
    required this.scheduledAt,
    required this.title,
    required this.body,
    required this.usedExactAlarm,
  });

  final int id;
  final String scheduleId;
  final DateTime scheduledAt;
  final String title;
  final String body;
  final bool usedExactAlarm;
}

/// Result of requesting or inspecting OS notification permissions.
class NotificationPermissionOutcome {
  const NotificationPermissionOutcome({
    required this.granted,
    required this.permanentlyDenied,
    this.message,
  });

  final bool granted;
  final bool permanentlyDenied;
  final String? message;
}

/// Abstract local notification scheduler (backed by `flutter_local_notifications` in production).
abstract class HealthNotificationScheduler {
  Future<void> ensureInitialized({String? deviceTimezone});
  Future<NotificationPermissionOutcome> ensureNotificationPermission();
  Future<bool> areNotificationsEnabled();
  Future<List<ScheduledNotificationEntry>> syncScheduleNotifications({
    required List<HealthSchedule> schedules,
    required bool canUseExactAlarms,
    String? deviceTimezone,
  });
  Future<void> cancelForSchedule(HealthSchedule schedule);
  Future<void> cancelAll();
  Future<List<int>> getPendingNotificationIds();
}

/// Production notification scheduler using `flutter_local_notifications` + `timezone`.
class LocalHealthNotificationService implements HealthNotificationScheduler {
  LocalHealthNotificationService({
    FlutterLocalNotificationsPlugin? plugin,
  }) : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  static const String _channelId = 'neo_health_reminders';
  static const String _channelName = 'Health & Bedtime Reminders';
  static const String _channelDescription =
      'Advance reminders for bedtime, wake-up, hydration, and daily wellness schedules.';

  final FlutterLocalNotificationsPlugin _plugin;
  bool _initialized = false;
  bool _timezonesInitialized = false;
  final Set<int> _trackedIds = <int>{};

  void _ensureTimezonesLoaded(String? deviceTimezone) {
    if (!_timezonesInitialized) {
      tz_data.initializeTimeZones();
      _timezonesInitialized = true;
    }
    final String candidate = (deviceTimezone ?? '').trim();
    if (candidate.isNotEmpty) {
      try {
        tz.setLocalLocation(tz.getLocation(candidate));
        return;
      } catch (_) {
        // Fall through to UTC if unknown zone ID.
      }
    }
  }

  @override
  Future<void> ensureInitialized({String? deviceTimezone}) async {
    _ensureTimezonesLoaded(deviceTimezone);
    if (_initialized) {
      return;
    }

    const AndroidInitializationSettings androidSettings =
        AndroidInitializationSettings('@mipmap/ic_launcher');
    const DarwinInitializationSettings iosSettings =
        DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    const InitializationSettings initSettings = InitializationSettings(
      android: androidSettings,
      iOS: iosSettings,
    );

    await _plugin.initialize(settings: initSettings);

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      final AndroidFlutterLocalNotificationsPlugin? androidImpl = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      await androidImpl?.createNotificationChannel(
        const AndroidNotificationChannel(
          _channelId,
          _channelName,
          description: _channelDescription,
          importance: Importance.high,
        ),
      );
    }

    _initialized = true;
  }

  @override
  Future<bool> areNotificationsEnabled() async {
    if (kIsWeb) {
      return false;
    }
    await ensureInitialized();
    if (defaultTargetPlatform == TargetPlatform.android) {
      final AndroidFlutterLocalNotificationsPlugin? androidImpl = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      final bool? enabled = await androidImpl?.areNotificationsEnabled();
      return enabled ?? true;
    }
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      final NotificationsEnabledOptions? opts = await _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >()
          ?.checkPermissions();
      return opts?.isEnabled ?? false;
    }
    return false;
  }

  @override
  Future<NotificationPermissionOutcome> ensureNotificationPermission() async {
    if (kIsWeb) {
      return const NotificationPermissionOutcome(
        granted: false,
        permanentlyDenied: false,
        message: 'Local schedule reminders require the mobile app.',
      );
    }
    await ensureInitialized();

    if (defaultTargetPlatform == TargetPlatform.android) {
      final PermissionStatus current = await Permission.notification.status;
      if (current.isGranted) {
        return const NotificationPermissionOutcome(
          granted: true,
          permanentlyDenied: false,
        );
      }
      final PermissionStatus requested = await Permission.notification.request();
      if (requested.isGranted) {
        return const NotificationPermissionOutcome(
          granted: true,
          permanentlyDenied: false,
        );
      }
      return NotificationPermissionOutcome(
        granted: false,
        permanentlyDenied: requested.isPermanentlyDenied,
        message: requested.isPermanentlyDenied
            ? 'Notification permission is permanently denied. Enable Notifications in Android Settings so NEOERA can deliver bedtime and wellness reminders.'
            : 'Notification permission was denied. Your schedule is saved, but reminders will not appear until notifications are allowed.',
      );
    }

    if (defaultTargetPlatform == TargetPlatform.iOS) {
      final bool? granted = await _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >()
          ?.requestPermissions(alert: true, badge: true, sound: true);
      if (granted == true) {
        return const NotificationPermissionOutcome(
          granted: true,
          permanentlyDenied: false,
        );
      }
      return const NotificationPermissionOutcome(
        granted: false,
        permanentlyDenied: true,
        message:
            'Notifications are disabled in iOS Settings. Enable notifications for NEOERA to receive reminders.',
      );
    }

    return const NotificationPermissionOutcome(
      granted: false,
      permanentlyDenied: false,
    );
  }

  static List<int> allNotificationIdsForSchedule(HealthSchedule schedule) {
    final List<int> ids = <int>[schedule.notificationRequestId];
    for (int day = 1; day <= 7; day++) {
      ids.add(_slotId(schedule.id, day));
    }
    return ids;
  }

  static int _slotId(String scheduleId, int weekday) {
    int hash = 0x811C9DC5;
    final String key = '$scheduleId:notify:d$weekday';
    for (int i = 0; i < key.length; i++) {
      hash ^= key.codeUnitAt(i);
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return (hash & 0x7FFFFFFF).clamp(1000, 0x7FFFFFFE);
  }

  @override
  Future<void> cancelForSchedule(HealthSchedule schedule) async {
    await ensureInitialized();
    for (final int id in allNotificationIdsForSchedule(schedule)) {
      await _plugin.cancel(id: id);
      _trackedIds.remove(id);
    }
  }

  @override
  Future<void> cancelAll() async {
    await ensureInitialized();
    for (final int id in _trackedIds.toList()) {
      await _plugin.cancel(id: id);
    }
    _trackedIds.clear();
    if (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS)) {
      await _plugin.cancelAllPendingNotifications();
    }
  }

  @override
  Future<List<int>> getPendingNotificationIds() async {
    await ensureInitialized();
    final List<PendingNotificationRequest> pending =
        await _plugin.pendingNotificationRequests();
    return pending.map((PendingNotificationRequest e) => e.id).toList();
  }

  @override
  Future<List<ScheduledNotificationEntry>> syncScheduleNotifications({
    required List<HealthSchedule> schedules,
    required bool canUseExactAlarms,
    String? deviceTimezone,
  }) async {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS)) {
      return <ScheduledNotificationEntry>[];
    }

    await ensureInitialized(deviceTimezone: deviceTimezone);
    // Cancel all previously scheduled health notifications first so disabled, deleted,
    // or updated schedules never leave stale or duplicate alerts behind.
    await cancelAll();

    final tz.Location location = tz.local;
    final tz.TZDateTime nowTz = tz.TZDateTime.now(location);
    final DateTime nowLocal = DateTime(
      nowTz.year,
      nowTz.month,
      nowTz.day,
      nowTz.hour,
      nowTz.minute,
      nowTz.second,
    );

    final AndroidScheduleMode scheduleMode = canUseExactAlarms
        ? AndroidScheduleMode.exactAllowWhileIdle
        : AndroidScheduleMode.inexactAllowWhileIdle;

    final NotificationDetails details = NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: _channelDescription,
        importance: Importance.high,
        priority: Priority.high,
        visibility: NotificationVisibility.public,
        category: AndroidNotificationCategory.reminder,
      ),
      iOS: const DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      ),
    );

    final List<ScheduledNotificationEntry> scheduledEntries =
        <ScheduledNotificationEntry>[];

    for (final HealthSchedule schedule in schedules) {
      if (!schedule.enabled || schedule.pendingDelete) {
        continue;
      }

      final ({String title, String body}) copy = schedule.buildNotificationCopy();

      if (schedule.repeatMode == HealthScheduleRepeatMode.once ||
          schedule.repeatMode == HealthScheduleRepeatMode.interval) {
        final ScheduledOccurrenceWindow window = schedule.computeNextWindow(
          nowLocal,
        );
        final DateTime? target = window.nextNotificationAt;
        if (target == null) {
          continue;
        }
        final tz.TZDateTime tzTarget = tz.TZDateTime(
          location,
          target.year,
          target.month,
          target.day,
          target.hour,
          target.minute,
        );
        final int id = schedule.notificationRequestId;
        await _plugin.zonedSchedule(
          id: id,
          title: copy.title,
          body: copy.body,
          scheduledDate: tzTarget,
          notificationDetails: details,
          androidScheduleMode: scheduleMode,
          payload: schedule.id,
        );
        _trackedIds.add(id);
        scheduledEntries.add(
          ScheduledNotificationEntry(
            id: id,
            scheduleId: schedule.id,
            scheduledAt: target,
            title: copy.title,
            body: copy.body,
            usedExactAlarm: canUseExactAlarms,
          ),
        );
        continue;
      }

      // Weekly / Daily / Weekdays / Weekends: schedule one repeating weekly trigger per
      // effective weekday, shifting notification day back by 1 when advanceMinutes crosses midnight.
      final Set<int> activeDays = schedule.effectiveDays.isEmpty
          ? HealthSchedule.allDays
          : schedule.effectiveDays;
      final int actionMinutesOfDay = schedule.hour * 60 + schedule.minute;
      final int rawNotifyMinutes = actionMinutesOfDay - schedule.advanceMinutes;
      final int notifyDayShift = rawNotifyMinutes < 0 ? -1 : 0;
      final int wrappedNotifyMinutes = (rawNotifyMinutes % 1440 + 1440) % 1440;
      final int notifyHour = wrappedNotifyMinutes ~/ 60;
      final int notifyMinute = wrappedNotifyMinutes % 60;

      for (final int actionWeekday in activeDays) {
        final int notifyWeekday =
            ((actionWeekday - 1 + notifyDayShift) % 7 + 7) % 7 + 1;
        tz.TZDateTime candidate = tz.TZDateTime(
          location,
          nowTz.year,
          nowTz.month,
          nowTz.day,
          notifyHour,
          notifyMinute,
        );
        while (candidate.weekday != notifyWeekday || !candidate.isAfter(nowTz)) {
          candidate = candidate.add(const Duration(days: 1));
        }

        final int id = _slotId(schedule.id, actionWeekday);
        await _plugin.zonedSchedule(
          id: id,
          title: copy.title,
          body: copy.body,
          scheduledDate: candidate,
          notificationDetails: details,
          androidScheduleMode: scheduleMode,
          matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
          payload: schedule.id,
        );
        _trackedIds.add(id);
        scheduledEntries.add(
          ScheduledNotificationEntry(
            id: id,
            scheduleId: schedule.id,
            scheduledAt: DateTime(
              candidate.year,
              candidate.month,
              candidate.day,
              candidate.hour,
              candidate.minute,
            ),
            title: copy.title,
            body: copy.body,
            usedExactAlarm: canUseExactAlarms,
          ),
        );
      }
    }

    return scheduledEntries;
  }
}

/// Test double recording scheduled notification operations cleanly without platform channels.
class InMemoryHealthNotificationScheduler
    implements HealthNotificationScheduler {
  bool permissionGranted = true;
  bool permanentlyDenied = false;
  final Map<int, ScheduledNotificationEntry> active =
      <int, ScheduledNotificationEntry>{};

  @override
  Future<void> ensureInitialized({String? deviceTimezone}) async {}

  @override
  Future<bool> areNotificationsEnabled() async => permissionGranted;

  @override
  Future<NotificationPermissionOutcome> ensureNotificationPermission() async {
    return NotificationPermissionOutcome(
      granted: permissionGranted,
      permanentlyDenied: !permissionGranted && permanentlyDenied,
      message: permissionGranted
          ? null
          : 'Notification permission denied in test.',
    );
  }

  @override
  Future<void> cancelAll() async {
    active.clear();
  }

  @override
  Future<void> cancelForSchedule(HealthSchedule schedule) async {
    active.removeWhere(
      (int _, ScheduledNotificationEntry e) => e.scheduleId == schedule.id,
    );
  }

  @override
  Future<List<int>> getPendingNotificationIds() async => active.keys.toList();

  @override
  Future<List<ScheduledNotificationEntry>> syncScheduleNotifications({
    required List<HealthSchedule> schedules,
    required bool canUseExactAlarms,
    String? deviceTimezone,
  }) async {
    active.clear();
    final DateTime now = DateTime.now();
    final List<ScheduledNotificationEntry> list = <ScheduledNotificationEntry>[];
    for (final HealthSchedule s in schedules) {
      if (!s.enabled || s.pendingDelete) {
        continue;
      }
      final ScheduledOccurrenceWindow win = s.computeNextWindow(now);
      final DateTime? at = win.nextNotificationAt;
      if (at == null) {
        continue;
      }
      final ({String title, String body}) copy = s.buildNotificationCopy();
      final ScheduledNotificationEntry entry = ScheduledNotificationEntry(
        id: s.notificationRequestId,
        scheduleId: s.id,
        scheduledAt: at,
        title: copy.title,
        body: copy.body,
        usedExactAlarm: canUseExactAlarms,
      );
      active[entry.id] = entry;
      list.add(entry);
    }
    return list;
  }
}

final healthNotificationSchedulerProvider = Provider<HealthNotificationScheduler>(
  (Ref ref) {
    // Keep reference to native bridge available for timezone lookups by provider.
    ref.watch(healthScheduleNativeBridgeProvider);
    return LocalHealthNotificationService();
  },
);
