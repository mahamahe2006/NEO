import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/health_schedule.dart';

/// Live OS permission and capability snapshot for Android/iOS Smart Health Scheduling.
class HealthPlatformDiagnostics {
  const HealthPlatformDiagnostics({
    this.isAndroid = false,
    this.isIos = false,
    this.notificationsEnabled = false,
    this.canScheduleExactAlarms = false,
    this.isDeviceAdminActive = false,
    this.isBatteryOptimizationIgnored = false,
    this.sdkInt = 0,
    this.manufacturer = '',
    this.timezone = 'UTC',
  });

  final bool isAndroid;
  final bool isIos;
  final bool notificationsEnabled;
  final bool canScheduleExactAlarms;
  final bool isDeviceAdminActive;
  final bool isBatteryOptimizationIgnored;
  final int sdkInt;
  final String manufacturer;
  final String timezone;

  bool get supportsScreenLock => isAndroid;
}

/// Abstract bridge for native Android/iOS scheduling, timezone, exact alarms, and DevicePolicyManager.
abstract class HealthScheduleNativeBridge {
  Future<String> getDeviceTimezone();
  Future<HealthPlatformDiagnostics> getDiagnostics();
  Future<bool> openExactAlarmSettings();
  Future<bool> openAppNotificationSettings();
  Future<bool> openBatteryOptimizationSettings();
  Future<bool> requestDeviceAdminActivation();
  Future<bool> disableDeviceAdmin();
  Future<bool> syncNativeActionAlarms({
    required String scopeKey,
    required List<HealthSchedule> schedules,
  });
  Future<void> cancelAllNativeAlarms();
}

/// MethodChannel implementation communicating with `MainActivity` (`neo.ai/health_schedule`).
class MethodChannelHealthScheduleNativeBridge
    implements HealthScheduleNativeBridge {
  static const MethodChannel _channel = MethodChannel('neo.ai/health_schedule');

  bool get _isAndroid => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  bool get _isIos => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  @override
  Future<String> getDeviceTimezone() async {
    if (!_isAndroid) {
      return 'UTC';
    }
    try {
      final String? tz = await _channel.invokeMethod<String>('getDeviceTimezone');
      return (tz != null && tz.trim().isNotEmpty) ? tz.trim() : 'UTC';
    } catch (_) {
      return 'UTC';
    }
  }

  @override
  Future<HealthPlatformDiagnostics> getDiagnostics() async {
    if (!_isAndroid) {
      return HealthPlatformDiagnostics(
        isAndroid: false,
        isIos: _isIos,
        notificationsEnabled: false,
        canScheduleExactAlarms: _isIos,
        isDeviceAdminActive: false,
        timezone: await getDeviceTimezone(),
      );
    }
    try {
      final dynamic raw = await _channel.invokeMethod<dynamic>('getDiagnostics');
      if (raw is Map) {
        return HealthPlatformDiagnostics(
          isAndroid: true,
          isIos: false,
          notificationsEnabled: raw['notificationsEnabled'] == true,
          canScheduleExactAlarms: raw['canScheduleExactAlarms'] == true,
          isDeviceAdminActive: raw['isDeviceAdminActive'] == true,
          isBatteryOptimizationIgnored:
              raw['isBatteryOptimizationIgnored'] == true,
          sdkInt: raw['sdkInt'] is num ? (raw['sdkInt'] as num).toInt() : 0,
          manufacturer: (raw['manufacturer'] ?? '').toString(),
          timezone: (raw['timezone'] ?? 'UTC').toString(),
        );
      }
    } catch (_) {
      // Fallback safely on unsupported environments.
    }
    return const HealthPlatformDiagnostics(isAndroid: true);
  }

  @override
  Future<bool> openExactAlarmSettings() async {
    if (!_isAndroid) {
      return false;
    }
    try {
      return (await _channel.invokeMethod<bool>('openExactAlarmSettings')) ==
          true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> openAppNotificationSettings() async {
    if (!_isAndroid) {
      return false;
    }
    try {
      return (await _channel.invokeMethod<bool>(
            'openAppNotificationSettings',
          )) ==
          true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> openBatteryOptimizationSettings() async {
    if (!_isAndroid) {
      return false;
    }
    try {
      return (await _channel.invokeMethod<bool>(
            'openBatteryOptimizationSettings',
          )) ==
          true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> requestDeviceAdminActivation() async {
    if (!_isAndroid) {
      return false;
    }
    try {
      return (await _channel.invokeMethod<bool>(
            'requestDeviceAdminActivation',
          )) ==
          true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> disableDeviceAdmin() async {
    if (!_isAndroid) {
      return false;
    }
    try {
      return (await _channel.invokeMethod<bool>('disableDeviceAdmin')) == true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> syncNativeActionAlarms({
    required String scopeKey,
    required List<HealthSchedule> schedules,
  }) async {
    if (!_isAndroid) {
      return false;
    }
    try {
      final String encoded = jsonEncode(
        schedules.map((HealthSchedule e) => e.toJson()).toList(),
      );
      final bool? ok = await _channel.invokeMethod<bool>(
        'syncNativeActionAlarms',
        <String, dynamic>{
          'scopeKey': scopeKey,
          'schedulesJson': encoded,
        },
      );
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> cancelAllNativeAlarms() async {
    if (!_isAndroid) {
      return;
    }
    try {
      await _channel.invokeMethod<void>('cancelAllNativeAlarms');
    } catch (_) {
      // Ignore native channel failures safely.
    }
  }
}

final healthScheduleNativeBridgeProvider = Provider<HealthScheduleNativeBridge>(
  (Ref ref) => MethodChannelHealthScheduleNativeBridge(),
);
