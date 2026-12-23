import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../services/authentication/auth_service.dart';
import '../models/health_schedule.dart';
import '../services/health_notification_service.dart';
import '../services/health_schedule_api_service.dart';
import '../services/health_schedule_intent_validator.dart';
import '../services/health_schedule_native_bridge.dart';
import '../services/health_schedule_storage.dart';

/// Immutable state for Health & Wellness -> Smart Schedule.
class HealthScheduleState {
  const HealthScheduleState({
    this.schedules = const <HealthSchedule>[],
    this.diagnostics = const HealthPlatformDiagnostics(),
    this.scopeKey = 'guest',
    this.isLoading = false,
    this.isSyncing = false,
    this.notificationPermOutcome,
    this.lastSyncError,
    this.statusMessage,
  });

  final List<HealthSchedule> schedules;
  final HealthPlatformDiagnostics diagnostics;
  final String scopeKey;
  final bool isLoading;
  final bool isSyncing;
  final NotificationPermissionOutcome? notificationPermOutcome;
  final String? lastSyncError;
  final String? statusMessage;

  List<HealthSchedule> get visibleSchedules =>
      schedules.where((HealthSchedule s) => !s.pendingDelete).toList();

  HealthScheduleState copyWith({
    List<HealthSchedule>? schedules,
    HealthPlatformDiagnostics? diagnostics,
    String? scopeKey,
    bool? isLoading,
    bool? isSyncing,
    NotificationPermissionOutcome? notificationPermOutcome,
    bool clearPermOutcome = false,
    String? lastSyncError,
    bool clearSyncError = false,
    String? statusMessage,
    bool clearStatusMessage = false,
  }) {
    return HealthScheduleState(
      schedules: schedules ?? this.schedules,
      diagnostics: diagnostics ?? this.diagnostics,
      scopeKey: scopeKey ?? this.scopeKey,
      isLoading: isLoading ?? this.isLoading,
      isSyncing: isSyncing ?? this.isSyncing,
      notificationPermOutcome: clearPermOutcome
          ? null
          : (notificationPermOutcome ?? this.notificationPermOutcome),
      lastSyncError:
          clearSyncError ? null : (lastSyncError ?? this.lastSyncError),
      statusMessage:
          clearStatusMessage ? null : (statusMessage ?? this.statusMessage),
    );
  }
}

/// Coordinates user-scoped persistence, OS notification scheduling, Android exact-alarm
/// & DevicePolicyManager screen-lock orchestration, and PHP backend synchronization.
class HealthScheduleNotifier extends Notifier<HealthScheduleState> {
  HealthScheduleStore get _store => ref.read(healthScheduleStoreProvider);
  HealthNotificationScheduler get _notifications =>
      ref.read(healthNotificationSchedulerProvider);
  HealthScheduleNativeBridge get _nativeBridge =>
      ref.read(healthScheduleNativeBridgeProvider);
  HealthScheduleApiService get _api =>
      ref.read(healthScheduleApiServiceProvider);

  String _scopeForAuth(AuthSession auth) =>
      auth.isAuthenticated && auth.user != null
          ? 'user_${auth.user!.id}'
          : 'guest';

  @override
  HealthScheduleState build() {
    final AuthSession initialAuth = ref.read(authSessionProvider);
    final String initialScope = _scopeForAuth(initialAuth);

    ref.listen<AuthSession>(
      authSessionProvider,
      (AuthSession? previous, AuthSession next) {
        final String nextScope = _scopeForAuth(next);
        final bool prevAuthed = previous?.isAuthenticated ?? false;
        if (nextScope != state.scopeKey || prevAuthed != next.isAuthenticated) {
          unawaited(
            _onAuthScopeActive(
              nextScope,
              isAuthenticated: next.isAuthenticated,
            ),
          );
        }
      },
    );

    Future<void>.microtask(
      () => _onAuthScopeActive(
        initialScope,
        isAuthenticated: initialAuth.isAuthenticated,
      ),
    );
    return HealthScheduleState(scopeKey: initialScope, isLoading: true);
  }

  Future<void> _onAuthScopeActive(
    String targetScope, {
    required bool isAuthenticated,
  }) async {
    if (!ref.mounted) {
      return;
    }
    final HealthNotificationScheduler notifications = _notifications;
    final HealthScheduleNativeBridge nativeBridge = _nativeBridge;
    final HealthScheduleStore store = _store;

    state = HealthScheduleState(scopeKey: targetScope, isLoading: true);

    // Cancel pending OS alarms/notifications whenever switching users or signing out
    // so previous account's reminders/screen locks can never fire for another user.
    await notifications.cancelAll();
    await nativeBridge.cancelAllNativeAlarms();
    if (!ref.mounted) {
      return;
    }

    final String deviceTz = await nativeBridge.getDeviceTimezone();
    await notifications.ensureInitialized(deviceTimezone: deviceTz);
    if (!ref.mounted) {
      return;
    }

    final List<HealthSchedule> local = await store.loadSchedules(targetScope);
    final HealthPlatformDiagnostics diag = await nativeBridge.getDiagnostics();
    if (!ref.mounted || state.scopeKey != targetScope) {
      return;
    }

    state = state.copyWith(
      scopeKey: targetScope,
      schedules: local,
      diagnostics: diag,
      isLoading: false,
      clearSyncError: true,
    );

    if (isAuthenticated) {
      await _syncWithBackendInternal(targetScope);
      if (!ref.mounted || state.scopeKey != targetScope) {
        return;
      }
    }
    await _reconcileDeviceAlarmsAndNotifications();
  }

  Future<void> refreshDiagnosticsAndReschedule() async {
    final HealthPlatformDiagnostics diag = await _nativeBridge.getDiagnostics();
    // Detect timezone update on active schedules and re-align triggers cleanly.
    final String currentTz = diag.timezone.isNotEmpty ? diag.timezone : 'UTC';
    bool timezoneChanged = false;
    final List<HealthSchedule> updated = state.schedules.map((HealthSchedule s) {
      if (!s.pendingDelete && s.timezone != currentTz) {
        timezoneChanged = true;
        return s.copyWith(
          timezone: currentTz,
          updatedAt: DateTime.now().toUtc(),
          pendingSync: true,
        );
      }
      return s;
    }).toList();

    if (timezoneChanged) {
      await _store.saveSchedules(state.scopeKey, updated);
    }

    state = state.copyWith(
      diagnostics: diag,
      schedules: timezoneChanged ? updated : state.schedules,
    );

    await _reconcileDeviceAlarmsAndNotifications();
  }

  Future<NotificationPermissionOutcome> requestNotificationPermission() async {
    final NotificationPermissionOutcome outcome =
        await _notifications.ensureNotificationPermission();
    final HealthPlatformDiagnostics diag = await _nativeBridge.getDiagnostics();
    state = state.copyWith(
      notificationPermOutcome: outcome,
      diagnostics: diag,
    );
    if (outcome.granted) {
      await _reconcileDeviceAlarmsAndNotifications();
    }
    return outcome;
  }

  Future<bool> openExactAlarmSettings() async {
    final bool opened = await _nativeBridge.openExactAlarmSettings();
    return opened;
  }

  Future<bool> openAppNotificationSettings() =>
      _nativeBridge.openAppNotificationSettings();

  Future<bool> openBatteryOptimizationSettings() =>
      _nativeBridge.openBatteryOptimizationSettings();

  Future<bool> requestDeviceAdminActivation() async {
    final bool activated = await _nativeBridge.requestDeviceAdminActivation();
    final HealthPlatformDiagnostics diag = await _nativeBridge.getDiagnostics();
    state = state.copyWith(
      diagnostics: diag,
      statusMessage: activated
          ? 'Screen lock administrator enabled cleanly.'
          : 'Device administrator activation was not granted. Reminders still work normally without auto-lock.',
    );
    await _reconcileDeviceAlarmsAndNotifications();
    return activated;
  }

  Future<bool> disableDeviceAdmin() async {
    final bool disabled = await _nativeBridge.disableDeviceAdmin();
    final List<HealthSchedule> clearedLockActions =
        state.schedules.map((HealthSchedule s) {
      if (s.actionType == HealthScheduleActionType.lockScreen) {
        return s.copyWith(
          actionType: HealthScheduleActionType.none,
          updatedAt: DateTime.now().toUtc(),
          pendingSync: true,
        );
      }
      return s;
    }).toList();
    await _store.saveSchedules(state.scopeKey, clearedLockActions);
    final HealthPlatformDiagnostics diag = await _nativeBridge.getDiagnostics();
    state = state.copyWith(
      schedules: clearedLockActions,
      diagnostics: diag,
      statusMessage: disabled
          ? 'Automatic screen lock disabled and device admin removed.'
          : 'Cleared automatic screen lock from schedules.',
    );
    await _reconcileDeviceAlarmsAndNotifications();
    unawaited(_syncIfAuthenticated());
    return disabled;
  }

  /// Creates or updates a schedule locally first, cancels previous alarms/notifications,
  /// schedules new ones, and synchronizes to PHP if signed in.
  Future<({bool saved, String message, bool permissionDenied})> saveSchedule(
    HealthSchedule draft, {
    bool requestPermissionsIfNeeded = true,
  }) async {
    final ScheduleValidationResult validation = HealthSchedule.validateCandidate(
      draft,
      state.visibleSchedules,
    );
    if (!validation.isValid) {
      return (
        saved: false,
        message: validation.error!,
        permissionDenied: false,
      );
    }

    final HealthPlatformDiagnostics diag = await _nativeBridge.getDiagnostics();
    String effectiveTz = draft.timezone.trim();
    if (effectiveTz.isEmpty || effectiveTz == 'UTC') {
      effectiveTz = diag.timezone.isNotEmpty ? diag.timezone : 'UTC';
    }

    HealthSchedule candidate = draft.copyWith(
      ownerUserId: ref.read(authSessionProvider).user?.id,
      timezone: effectiveTz,
      updatedAt: DateTime.now().toUtc(),
      pendingSync: true,
    );

    // Enforce OS safety: never allow lock_screen without active Device Admin on Android.
    String? downgradeNote;
    if (candidate.actionType == HealthScheduleActionType.lockScreen) {
      if (!diag.supportsScreenLock) {
        candidate = candidate.copyWith(actionType: HealthScheduleActionType.none);
        downgradeNote =
            'Automatic full-device screen lock is unavailable on this platform; saved reminder without lock.';
      } else if (!diag.isDeviceAdminActive) {
        candidate = candidate.copyWith(actionType: HealthScheduleActionType.none);
        downgradeNote =
            'Device administrator is not active, so reminder was saved without screen lock.';
      }
    }

    NotificationPermissionOutcome? permOutcome;
    if (candidate.enabled && requestPermissionsIfNeeded) {
      permOutcome = await _notifications.ensureNotificationPermission();
    }

    final List<HealthSchedule> nextList = List<HealthSchedule>.from(state.schedules);
    final int existingIdx =
        nextList.indexWhere((HealthSchedule s) => s.id == candidate.id);
    if (existingIdx >= 0) {
      final HealthSchedule previous = nextList[existingIdx];
      await _notifications.cancelForSchedule(previous);
      candidate = candidate.copyWith(
        serverId: candidate.serverId ?? previous.serverId,
      );
      nextList[existingIdx] = candidate;
    } else {
      nextList.insert(0, candidate);
    }

    await _store.saveSchedules(state.scopeKey, nextList);
    state = state.copyWith(
      schedules: nextList,
      diagnostics: diag,
      notificationPermOutcome: permOutcome,
      statusMessage: downgradeNote ?? 'Saved "${candidate.name}" cleanly.',
    );

    await _reconcileDeviceAlarmsAndNotifications();
    await _syncIfAuthenticated();

    final bool denied = permOutcome != null && !permOutcome.granted;
    final String finalMsg = downgradeNote ??
        (denied
            ? (permOutcome.message ??
                'Saved schedule, but notifications are disabled.')
            : 'Saved "${candidate.name}" (${candidate.formattedTime12}).');
    return (saved: true, message: finalMsg, permissionDenied: denied);
  }

  Future<void> toggleSchedule(String id, bool enabled) async {
    final int idx = state.schedules.indexWhere((HealthSchedule s) => s.id == id);
    if (idx < 0) {
      return;
    }
    final HealthSchedule current = state.schedules[idx];
    await _notifications.cancelForSchedule(current);

    final HealthSchedule updated = current.copyWith(
      enabled: enabled,
      updatedAt: DateTime.now().toUtc(),
      pendingSync: true,
    );
    final List<HealthSchedule> nextList = List<HealthSchedule>.from(state.schedules)
      ..[idx] = updated;

    await _store.saveSchedules(state.scopeKey, nextList);
    state = state.copyWith(
      schedules: nextList,
      statusMessage: enabled
          ? 'Enabled "${updated.name}".'
          : 'Disabled "${updated.name}" and cancelled pending alerts.',
    );

    await _reconcileDeviceAlarmsAndNotifications();

    final AuthSession auth = ref.read(authSessionProvider);
    if (auth.isAuthenticated && updated.serverId != null) {
      try {
        final HealthSchedule? remote = await _api.toggleSchedule(
          updated.serverId!,
          enabled: enabled,
        );
        if (remote != null) {
          _replaceSyncedItem(updated.id, remote);
        }
      } catch (_) {
        // Offline-safe: stays queued with pendingSync=true.
      }
    }
  }

  Future<void> deleteSchedule(String id) async {
    final int idx = state.schedules.indexWhere((HealthSchedule s) => s.id == id);
    if (idx < 0) {
      return;
    }
    final HealthSchedule target = state.schedules[idx];
    await _notifications.cancelForSchedule(target);

    final AuthSession auth = ref.read(authSessionProvider);
    final List<HealthSchedule> nextList = List<HealthSchedule>.from(state.schedules);

    if (!auth.isAuthenticated || target.serverId == null) {
      nextList.removeAt(idx);
    } else {
      nextList[idx] = target.copyWith(
        enabled: false,
        pendingDelete: true,
        pendingSync: true,
        updatedAt: DateTime.now().toUtc(),
      );
    }

    await _store.saveSchedules(state.scopeKey, nextList);
    state = state.copyWith(
      schedules: nextList,
      statusMessage: 'Deleted "${target.name}" and cancelled pending alerts.',
    );

    await _reconcileDeviceAlarmsAndNotifications();
    await _syncIfAuthenticated();
  }

  Future<({bool applied, String message})> applyValidatedIntent(
    ValidatedScheduleIntent intent, {
    bool userConfirmedLock = false,
  }) async {
    final String deviceTz = state.diagnostics.timezone.isNotEmpty
        ? state.diagnostics.timezone
        : await _nativeBridge.getDeviceTimezone();

    switch (intent.kind) {
      case SmartScheduleIntentKind.toggle:
      case SmartScheduleIntentKind.delete:
        final HealthSchedule? match = _findMatchingSchedule(intent.scheduleType);
        if (match == null) {
          return (
            applied: false,
            message: 'No existing ${intent.scheduleType.label.toLowerCase()} schedule found to modify.',
          );
        }
        if (intent.kind == SmartScheduleIntentKind.delete) {
          await deleteSchedule(match.id);
          return (applied: true, message: 'Removed "${match.name}".');
        }
        final bool nextEnabled = intent.enabled ?? false;
        await toggleSchedule(match.id, nextEnabled);
        return (
          applied: true,
          message: nextEnabled
              ? 'Enabled "${match.name}".'
              : 'Disabled "${match.name}" and cancelled pending notifications.',
        );

      case SmartScheduleIntentKind.update:
        final HealthSchedule? existing = _findMatchingSchedule(intent.scheduleType);
        final int targetHour = intent.hour ?? existing?.hour ?? 23;
        final int targetMin = intent.minute ?? existing?.minute ?? 0;
        final HealthScheduleActionType resolvedAction =
            (intent.actionType == HealthScheduleActionType.lockScreen &&
                    !userConfirmedLock)
                ? HealthScheduleActionType.none
                : (intent.actionType ?? existing?.actionType ?? HealthScheduleActionType.none);
        final DateTime now = DateTime.now().toUtc();
        final HealthSchedule next = (existing ??
                HealthSchedule(
                  id: 'sched_${now.microsecondsSinceEpoch}',
                  name: intent.name,
                  type: intent.scheduleType,
                  hour: targetHour,
                  minute: targetMin,
                  timezone: deviceTz,
                  createdAt: now,
                  updatedAt: now,
                ))
            .copyWith(
          name: intent.name.isNotEmpty ? intent.name : null,
          hour: targetHour,
          minute: targetMin,
          advanceMinutes: intent.advanceMinutes ?? existing?.advanceMinutes ?? 10,
          repeatMode: intent.repeatMode ?? existing?.repeatMode ?? HealthScheduleRepeatMode.daily,
          repeatDays: intent.repeatDays ?? existing?.repeatDays ?? HealthSchedule.allDays,
          intervalHours: intent.intervalHours ?? existing?.intervalHours ?? 0,
          actionType: resolvedAction,
          enabled: intent.enabled ?? true,
          timezone: deviceTz,
        );
        final res = await saveSchedule(next);
        return (applied: res.saved, message: res.message);

      case SmartScheduleIntentKind.create:
        final DateTime now = DateTime.now().toUtc();
        final HealthScheduleActionType resolvedAction =
            (intent.actionType == HealthScheduleActionType.lockScreen &&
                    !userConfirmedLock)
                ? HealthScheduleActionType.none
                : (intent.actionType ?? HealthScheduleActionType.none);
        final HealthSchedule created = HealthSchedule(
          id: 'sched_${now.microsecondsSinceEpoch}',
          name: intent.name,
          type: intent.scheduleType,
          hour: intent.hour ?? 23,
          minute: intent.minute ?? 0,
          advanceMinutes: intent.advanceMinutes ?? 10,
          repeatMode: intent.repeatMode ?? HealthScheduleRepeatMode.daily,
          repeatDays: intent.repeatDays ?? HealthSchedule.allDays,
          intervalHours: intent.intervalHours ?? 0,
          actionType: resolvedAction,
          enabled: intent.enabled ?? true,
          timezone: deviceTz,
          createdAt: now,
          updatedAt: now,
        );
        final res = await saveSchedule(created);
        return (applied: res.saved, message: res.message);
    }
  }

  HealthSchedule? _findMatchingSchedule(HealthScheduleType type) {
    for (final HealthSchedule s in state.visibleSchedules) {
      if (s.type == type) {
        return s;
      }
    }
    return state.visibleSchedules.isNotEmpty ? state.visibleSchedules.first : null;
  }

  Future<void> syncWithBackend() async {
    final AuthSession auth = ref.read(authSessionProvider);
    if (!auth.isAuthenticated) {
      return;
    }
    await _syncWithBackendInternal(state.scopeKey);
    await _reconcileDeviceAlarmsAndNotifications();
  }

  Future<void> _syncIfAuthenticated() async {
    if (ref.read(authSessionProvider).isAuthenticated) {
      await _syncWithBackendInternal(state.scopeKey);
    }
  }

  Future<void> _syncWithBackendInternal(String expectedScope) async {
    if (state.scopeKey != expectedScope) {
      return;
    }
    state = state.copyWith(isSyncing: true, clearSyncError: true);
    try {
      final List<HealthSchedule> working =
          List<HealthSchedule>.from(state.schedules);

      // 1. Flush pending deletes
      for (int i = working.length - 1; i >= 0; i--) {
        final HealthSchedule item = working[i];
        if (item.pendingDelete) {
          if (item.serverId != null) {
            await _api.deleteSchedule(item.serverId!);
          }
          working.removeAt(i);
        }
      }

      // 2. Push pending creates/updates cleanly using client_id upsert
      for (int i = 0; i < working.length; i++) {
        final HealthSchedule item = working[i];
        if (item.pendingSync && !item.pendingDelete) {
          final HealthSchedule? synced = await _api.upsertSchedule(item);
          if (synced != null) {
            working[i] = synced.copyWith(pendingSync: false, pendingDelete: false);
          }
        }
      }

      // 3. Pull canonical server schedules & merge without creating duplicates
      final List<HealthSchedule> remote = await _api.fetchSchedules();
      final Map<String, HealthSchedule> byId = <String, HealthSchedule>{
        for (final HealthSchedule r in remote)
          r.id: r.copyWith(pendingSync: false, pendingDelete: false),
      };
      for (final HealthSchedule localItem in working) {
        if (localItem.pendingSync) {
          byId[localItem.id] = localItem;
        }
      }

      final List<HealthSchedule> merged = byId.values.toList()
        ..sort((HealthSchedule a, HealthSchedule b) => b.updatedAt.compareTo(a.updatedAt));

      if (state.scopeKey != expectedScope) {
        return;
      }
      await _store.saveSchedules(expectedScope, merged);
      state = state.copyWith(
        schedules: merged,
        isSyncing: false,
        clearSyncError: true,
      );
    } catch (_) {
      if (state.scopeKey == expectedScope) {
        state = state.copyWith(
          isSyncing: false,
          lastSyncError: 'Offline mode: schedules remain active locally.',
        );
      }
    }
  }

  void _replaceSyncedItem(String localId, HealthSchedule remote) {
    final List<HealthSchedule> next = state.schedules
        .map(
          (HealthSchedule s) => s.id == localId
              ? remote.copyWith(pendingSync: false, pendingDelete: false)
              : s,
        )
        .toList();
    unawaited(_store.saveSchedules(state.scopeKey, next));
    state = state.copyWith(schedules: next);
  }

  Future<void> _reconcileDeviceAlarmsAndNotifications() async {
    if (!ref.mounted) {
      return;
    }
    final HealthPlatformDiagnostics diag = state.diagnostics;
    final bool canUseExact = diag.isIos || diag.canScheduleExactAlarms;
    final List<HealthSchedule> activeSchedules = state.visibleSchedules
        .where((HealthSchedule s) => s.enabled)
        .toList();

    await _notifications.syncScheduleNotifications(
      schedules: activeSchedules,
      canUseExactAlarms: canUseExact,
      deviceTimezone: diag.timezone,
    );
    if (!ref.mounted) {
      return;
    }

    await _nativeBridge.syncNativeActionAlarms(
      scopeKey: state.scopeKey,
      schedules: activeSchedules,
    );
  }

  /// Exposes pending notification IDs cleanly for diagnostics & QA tests.
  Future<List<int>> getPendingNotificationIds() =>
      _notifications.getPendingNotificationIds();
}

final healthScheduleProvider =
    NotifierProvider<HealthScheduleNotifier, HealthScheduleState>(
  HealthScheduleNotifier.new,
);
