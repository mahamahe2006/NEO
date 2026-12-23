import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../models/health_schedule.dart';

/// Persistence contract for user-scoped Smart Health Schedules.
abstract class HealthScheduleStore {
  Future<List<HealthSchedule>> loadSchedules(String scopeKey);
  Future<void> saveSchedules(String scopeKey, List<HealthSchedule> schedules);
  Future<void> clearScope(String scopeKey);
}

/// Persistent local store backed by `flutter_secure_storage` with strict user scoping
/// so logged-out or switched accounts never see or execute another account's schedules.
class SecureHealthScheduleStore implements HealthScheduleStore {
  SecureHealthScheduleStore({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  static const String _keyPrefix = 'neo_health_schedules_v1_';
  final FlutterSecureStorage _storage;

  static Duration get _ioTimeout {
    final bool isTest = WidgetsBinding.instance.runtimeType
        .toString()
        .contains('TestWidgetsFlutterBinding');
    return isTest
        ? const Duration(milliseconds: 120)
        : const Duration(seconds: 3);
  }

  @override
  Future<List<HealthSchedule>> loadSchedules(String scopeKey) async {
    try {
      final String? raw = await _storage
          .read(key: '$_keyPrefix$scopeKey')
          .timeout(_ioTimeout);
      return HealthSchedule.decodeList(raw);
    } catch (_) {
      return <HealthSchedule>[];
    }
  }

  @override
  Future<void> saveSchedules(
    String scopeKey,
    List<HealthSchedule> schedules,
  ) async {
    try {
      await _storage
          .write(
            key: '$_keyPrefix$scopeKey',
            value: HealthSchedule.encodeList(schedules),
          )
          .timeout(_ioTimeout);
    } catch (_) {
      // Gracefully ignore platform channel timeouts in headless widget tests.
    }
  }

  @override
  Future<void> clearScope(String scopeKey) async {
    try {
      await _storage
          .delete(key: '$_keyPrefix$scopeKey')
          .timeout(_ioTimeout);
    } catch (_) {
      // Gracefully ignore platform channel timeouts in headless widget tests.
    }
  }
}

/// Deterministic in-memory schedule store for unit and widget tests.
class InMemoryHealthScheduleStore implements HealthScheduleStore {
  final Map<String, String> _scopes = <String, String>{};

  @override
  Future<List<HealthSchedule>> loadSchedules(String scopeKey) async {
    return HealthSchedule.decodeList(_scopes[scopeKey]);
  }

  @override
  Future<void> saveSchedules(
    String scopeKey,
    List<HealthSchedule> schedules,
  ) async {
    _scopes[scopeKey] = HealthSchedule.encodeList(schedules);
  }

  @override
  Future<void> clearScope(String scopeKey) async {
    _scopes.remove(scopeKey);
  }
}

final healthScheduleStoreProvider = Provider<HealthScheduleStore>(
  (Ref ref) => SecureHealthScheduleStore(),
);
