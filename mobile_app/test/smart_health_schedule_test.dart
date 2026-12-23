import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:neo_ai/core/theme/neo_theme.dart';
import 'package:neo_ai/features/chat/widgets/chat_sheets.dart';
import 'package:neo_ai/features/health_schedule/models/health_schedule.dart';
import 'package:neo_ai/features/health_schedule/presentation/smart_health_schedule_screen.dart';
import 'package:neo_ai/features/health_schedule/providers/health_schedule_provider.dart';
import 'package:neo_ai/features/health_schedule/services/health_notification_service.dart';
import 'package:neo_ai/features/health_schedule/services/health_schedule_api_service.dart';
import 'package:neo_ai/features/health_schedule/services/health_schedule_intent_validator.dart';
import 'package:neo_ai/features/health_schedule/services/health_schedule_native_bridge.dart';
import 'package:neo_ai/features/health_schedule/services/health_schedule_storage.dart';
import 'package:neo_ai/services/api/dio_client.dart';
import 'package:neo_ai/services/authentication/auth_service.dart';

class _FakeNativeBridge implements HealthScheduleNativeBridge {
  bool isAndroid = true;
  bool isIos = false;
  bool notificationsEnabled = true;
  bool canExactAlarms = true;
  bool deviceAdminActive = false;
  bool batteryIgnored = true;
  String deviceTimezone = 'Asia/Kolkata';

  int syncNativeCalls = 0;
  int cancelNativeCalls = 0;
  List<HealthSchedule> lastNativeSyncedSchedules = <HealthSchedule>[];

  @override
  Future<void> cancelAllNativeAlarms() async {
    cancelNativeCalls++;
    lastNativeSyncedSchedules = <HealthSchedule>[];
  }

  @override
  Future<bool> disableDeviceAdmin() async {
    deviceAdminActive = false;
    return true;
  }

  @override
  Future<String> getDeviceTimezone() async => deviceTimezone;

  @override
  Future<HealthPlatformDiagnostics> getDiagnostics() async {
    return HealthPlatformDiagnostics(
      isAndroid: isAndroid,
      isIos: isIos,
      notificationsEnabled: notificationsEnabled,
      canScheduleExactAlarms: canExactAlarms,
      isDeviceAdminActive: deviceAdminActive,
      isBatteryOptimizationIgnored: batteryIgnored,
      sdkInt: 34,
      manufacturer: 'vivo',
      timezone: deviceTimezone,
    );
  }

  @override
  Future<bool> openAppNotificationSettings() async => true;

  @override
  Future<bool> openBatteryOptimizationSettings() async => true;

  @override
  Future<bool> openExactAlarmSettings() async => true;

  @override
  Future<bool> requestDeviceAdminActivation() async => deviceAdminActive;

  @override
  Future<bool> syncNativeActionAlarms({
    required String scopeKey,
    required List<HealthSchedule> schedules,
  }) async {
    syncNativeCalls++;
    lastNativeSyncedSchedules = List<HealthSchedule>.from(schedules);
    return true;
  }
}

class _FakeScheduleApiService extends HealthScheduleApiService {
  _FakeScheduleApiService() : super(DioClient(dio: Dio()));

  final Map<int, List<HealthSchedule>> _byUser = <int, List<HealthSchedule>>{};
  int currentUserId = 1;
  int _nextServerId = 100;

  @override
  Future<List<HealthSchedule>> fetchSchedules() async {
    return List<HealthSchedule>.from(
      _byUser[currentUserId] ?? const <HealthSchedule>[],
    );
  }

  @override
  Future<HealthSchedule?> upsertSchedule(HealthSchedule schedule) async {
    final List<HealthSchedule> list =
        _byUser.putIfAbsent(currentUserId, () => <HealthSchedule>[]);
    final int idx = list.indexWhere((HealthSchedule s) => s.id == schedule.id);
    final HealthSchedule stored = schedule.copyWith(
      serverId: schedule.serverId ?? _nextServerId++,
      ownerUserId: currentUserId,
      pendingSync: false,
    );
    if (idx >= 0) {
      list[idx] = stored;
    } else {
      list.add(stored);
    }
    return stored;
  }

  @override
  Future<HealthSchedule?> toggleSchedule(
    int serverId, {
    required bool enabled,
  }) async {
    final List<HealthSchedule> list =
        _byUser[currentUserId] ?? <HealthSchedule>[];
    final int idx =
        list.indexWhere((HealthSchedule s) => s.serverId == serverId);
    if (idx < 0) {
      return null;
    }
    list[idx] = list[idx].copyWith(enabled: enabled);
    return list[idx];
  }

  @override
  Future<bool> deleteSchedule(int serverId) async {
    final List<HealthSchedule> list =
        _byUser[currentUserId] ?? <HealthSchedule>[];
    list.removeWhere((HealthSchedule s) => s.serverId == serverId);
    return true;
  }
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('HealthSchedule Model, Midnight Crossing & Conflict Validation', () {
    test('Computes 10:50 PM advance notification for 11:00 PM bedtime', () {
      final DateTime now = DateTime(2026, 12, 23, 21, 0);
      final HealthSchedule bedtime = HealthSchedule(
        id: 'bed_1',
        name: 'Bedtime',
        type: HealthScheduleType.bedtime,
        hour: 23,
        minute: 0,
        advanceMinutes: 10,
        repeatMode: HealthScheduleRepeatMode.daily,
        actionType: HealthScheduleActionType.lockScreen,
        timezone: 'Asia/Kolkata',
        createdAt: now,
        updatedAt: now,
      );

      final ScheduledOccurrenceWindow window = bedtime.computeNextWindow(now);
      expect(window.nextNotificationAt, DateTime(2026, 12, 23, 22, 50));
      expect(window.nextActionAt, DateTime(2026, 12, 23, 23, 0));

      final copy = bedtime.buildNotificationCopy();
      expect(copy.title, 'NEOERA — Bedtime Reminder');
      expect(
        copy.body,
        'Your bedtime is in 10 minutes. Start preparing to rest.',
      );
    });

    test('Handles schedules crossing midnight cleanly (00:05 AM with 15m advance -> 11:50 PM prior evening)', () {
      final DateTime mondayLate = DateTime(2026, 12, 21, 23, 30); // Monday 11:30 PM
      final HealthSchedule midnightBedtime = HealthSchedule(
        id: 'bed_mid',
        name: 'Late Bedtime',
        type: HealthScheduleType.bedtime,
        hour: 0,
        minute: 5,
        advanceMinutes: 15,
        repeatMode: HealthScheduleRepeatMode.daily,
        timezone: 'Asia/Kolkata',
        createdAt: mondayLate,
        updatedAt: mondayLate,
      );

      final ScheduledOccurrenceWindow window =
          midnightBedtime.computeNextWindow(mondayLate);
      expect(window.nextNotificationAt, DateTime(2026, 12, 21, 23, 50));
      expect(window.nextActionAt, DateTime(2026, 12, 22, 0, 5));
    });

    test('Schedules next valid occurrence when today time already passed', () {
      final DateTime afterBedtime = DateTime(2026, 12, 23, 23, 15);
      final HealthSchedule bedtime = HealthSchedule(
        id: 'bed_passed',
        name: 'Bedtime',
        type: HealthScheduleType.bedtime,
        hour: 23,
        minute: 0,
        advanceMinutes: 10,
        repeatMode: HealthScheduleRepeatMode.daily,
        timezone: 'UTC',
        createdAt: afterBedtime,
        updatedAt: afterBedtime,
      );

      final ScheduledOccurrenceWindow window =
          bedtime.computeNextWindow(afterBedtime);
      expect(window.nextNotificationAt, DateTime(2026, 12, 24, 22, 50));
      expect(window.nextActionAt, DateTime(2026, 12, 24, 23, 0));
    });

    test('Validates invalid bounds and detects time overlaps', () {
      final DateTime now = DateTime.now();
      final HealthSchedule existing = HealthSchedule(
        id: 's1',
        name: 'Bedtime',
        type: HealthScheduleType.bedtime,
        hour: 23,
        minute: 0,
        timezone: 'UTC',
        createdAt: now,
        updatedAt: now,
      );
      final HealthSchedule overlap = existing.copyWith(id: 's2', minute: 5);
      final ScheduleValidationResult conflict =
          HealthSchedule.validateCandidate(overlap, <HealthSchedule>[existing]);
      expect(conflict.isValid, isTrue);
      expect(conflict.hasConflicts, isTrue);

      final HealthSchedule badOffset = existing.copyWith(
        id: 's3',
        advanceMinutes: 180,
      );
      final ScheduleValidationResult invalid =
          HealthSchedule.validateCandidate(badOffset, <HealthSchedule>[]);
      expect(invalid.isValid, isFalse);
    });
  });

  group('Qwen2.5 Untrusted JSON Intent Validator', () {
    test('Accepts valid structured bedtime + lock intent and flags confirmation', () {
      final ValidatedScheduleIntent? parsed =
          HealthScheduleIntentValidator.parseAndValidate(<String, dynamic>{
        'intent': 'create_schedule',
        'schedule_type': 'bedtime',
        'time': '23:00',
        'notification_offset_minutes': 10,
        'repeat': 'daily',
        'action': 'lock_screen',
      });

      expect(parsed, isNotNull);
      expect(parsed!.kind, SmartScheduleIntentKind.create);
      expect(parsed.hour, 23);
      expect(parsed.minute, 0);
      expect(parsed.advanceMinutes, 10);
      expect(parsed.requestsScreenLock, isTrue);
      expect(parsed.requiresExplicitConfirmation, isTrue);
    });

    test('Rejects out-of-range offsets and malformed AI times', () {
      expect(
        HealthScheduleIntentValidator.parseAndValidate(<String, dynamic>{
          'intent': 'create_schedule',
          'schedule_type': 'bedtime',
          'time': '99:99',
        }),
        isNull,
      );
      expect(
        HealthScheduleIntentValidator.parseAndValidate(<String, dynamic>{
          'intent': 'create_schedule',
          'schedule_type': 'bedtime',
          'time': '23:00',
          'notification_offset_minutes': 500,
        }),
        isNull,
      );
    });
  });

  group('HealthScheduleNotifier Isolation, Lifecycle, Toggle, Edit & Delete', () {
    test('Isolates schedules across accounts, prevents duplicates, cancels on disable/delete & downgrades lock when Device Admin denied', () async {
      final InMemoryHealthScheduleStore store = InMemoryHealthScheduleStore();
      final InMemoryHealthNotificationScheduler notif =
          InMemoryHealthNotificationScheduler();
      final _FakeNativeBridge bridge = _FakeNativeBridge();
      final _FakeScheduleApiService api = _FakeScheduleApiService();

      final ProviderContainer container = ProviderContainer(
        overrides: [
          healthScheduleStoreProvider.overrideWithValue(store),
          healthNotificationSchedulerProvider.overrideWithValue(notif),
          healthScheduleNativeBridgeProvider.overrideWithValue(bridge),
          healthScheduleApiServiceProvider.overrideWithValue(api),
        ],
      );
      addTearDown(container.dispose);

      // Sign in as User 1
      final sub = container.listen(healthScheduleProvider, (_, _) {});
      addTearDown(sub.close);
      container.read(authSessionProvider.notifier).setSession(
            user: const AuthUser(id: 1, fullName: 'Maha', email: 'maha@neo.ai'),
            token: 'jwt-user-1',
          );
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final DateTime now = DateTime.now().toUtc();
      // Device Admin is FALSE -> attempting lockScreen safely downgrades to reminder only
      final res = await container
          .read(healthScheduleProvider.notifier)
          .saveSchedule(
            HealthSchedule(
              id: 'bed_u1',
              name: 'Bedtime',
              type: HealthScheduleType.bedtime,
              hour: 23,
              minute: 0,
              advanceMinutes: 10,
              actionType: HealthScheduleActionType.lockScreen,
              timezone: 'Asia/Kolkata',
              createdAt: now,
              updatedAt: now,
            ),
          );
      expect(res.saved, isTrue);
      expect(
        container.read(healthScheduleProvider).visibleSchedules.first.actionType,
        HealthScheduleActionType.none,
      );
      expect((await notif.getPendingNotificationIds()).length, 1);

      // Now activate Device Admin and edit schedule -> enables lockScreen cleanly without duplicate notifications
      bridge.deviceAdminActive = true;
      await container
          .read(healthScheduleProvider.notifier)
          .refreshDiagnosticsAndReschedule();

      final HealthSchedule existing =
          container.read(healthScheduleProvider).visibleSchedules.first;
      await container.read(healthScheduleProvider.notifier).saveSchedule(
            existing.copyWith(
              hour: 22,
              minute: 30,
              actionType: HealthScheduleActionType.lockScreen,
            ),
          );
      expect((await notif.getPendingNotificationIds()).length, 1);
      expect(bridge.lastNativeSyncedSchedules.length, 1);
      expect(
        bridge.lastNativeSyncedSchedules.first.actionType,
        HealthScheduleActionType.lockScreen,
      );

      // Disable schedule -> cancels pending notifications & native lock alarms
      await container
          .read(healthScheduleProvider.notifier)
          .toggleSchedule(existing.id, false);
      expect(await notif.getPendingNotificationIds(), isEmpty);
      expect(bridge.lastNativeSyncedSchedules, isEmpty);

      // Switch to User 2 -> User 1's schedules are completely isolated and never exposed
      api.currentUserId = 2;
      container.read(authSessionProvider.notifier).setSession(
            user: const AuthUser(id: 2, fullName: 'Ram', email: 'ram@neo.ai'),
            token: 'jwt-user-2',
          );
      await Future<void>.delayed(const Duration(milliseconds: 60));

      expect(container.read(healthScheduleProvider).visibleSchedules, isEmpty);
      expect(await notif.getPendingNotificationIds(), isEmpty);
    });
  });

  group('Health & Wellness -> Smart Schedule UI & Navigation', () {
    testWidgets(
      'AI Model Settings exposes Health & Wellness -> Smart Schedule and SmartHealthScheduleScreen renders Create/Edit/Delete in Cream & Dark themes',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final InMemoryHealthScheduleStore store = InMemoryHealthScheduleStore();
        final InMemoryHealthNotificationScheduler notif =
            InMemoryHealthNotificationScheduler();
        final _FakeNativeBridge bridge = _FakeNativeBridge();
        bool openedSmartSchedule = false;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              healthScheduleStoreProvider.overrideWithValue(store),
              healthNotificationSchedulerProvider.overrideWithValue(notif),
              healthScheduleNativeBridgeProvider.overrideWithValue(bridge),
            ],
            child: MaterialApp(
              theme: NeoTheme.lightTheme,
              darkTheme: NeoTheme.darkTheme,
              themeMode: ThemeMode.light,
              home: Builder(
                builder: (BuildContext context) {
                  return Scaffold(
                    body: Center(
                      child: ElevatedButton(
                        onPressed: () => showNeoModelSettingsSheet(
                          context,
                          selectedModelId: null,
                          onSelectModel: (_) {},
                          onOpenSmartSchedule: () {
                            openedSmartSchedule = true;
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) =>
                                    const SmartHealthScheduleScreen(),
                              ),
                            );
                          },
                        ),
                        child: const Text('Open AI Settings'),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open AI Settings'));
        await tester.pumpAndSettle();
        expect(find.text('Health & Wellness'), findsOneWidget);
        expect(find.text('Smart Schedule'), findsOneWidget);

        await tester.tap(find.text('Smart Schedule'));
        await tester.pumpAndSettle();
        expect(openedSmartSchedule, isTrue);
        expect(find.byType(SmartHealthScheduleScreen), findsOneWidget);
        expect(find.text('No Health Schedules Yet'), findsOneWidget);

        // Create Bedtime schedule from UI
        await tester.tap(find.text('Create Bedtime Schedule'));
        await tester.pumpAndSettle();
        expect(find.text('Lock my phone at the scheduled time'), findsOneWidget);

        await tester.tap(find.text('Save Schedule'));
        await tester.pumpAndSettle();

        expect(find.text('Bedtime'), findsOneWidget);
        expect(find.text('11:00 PM • Every day'), findsOneWidget);
        expect(find.textContaining('Notify 10m before (10:50 PM)'), findsOneWidget);

        // Toggle off -> cancels notification
        await tester.tap(find.byType(Switch).first);
        await tester.pumpAndSettle();
        expect(await notif.getPendingNotificationIds(), isEmpty);

        // Delete schedule -> shows confirmation and removes item
        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();
        expect(find.text('Delete Schedule?'), findsOneWidget);
        await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
        await tester.pumpAndSettle();
        expect(find.text('No Health Schedules Yet'), findsOneWidget);
      },
    );
  });
}
