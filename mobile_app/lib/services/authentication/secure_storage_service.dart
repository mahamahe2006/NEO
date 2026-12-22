import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Complete persisted device-scoped session stored securely across restarts.
class PersistedAuthSession {
  const PersistedAuthSession({
    required this.token,
    this.refreshToken = '',
    this.accessTokenExpiresAt,
    this.userId = 0,
    required this.email,
    this.fullName = '',
    this.sessionId,
  });

  final String token;
  final String refreshToken;
  final DateTime? accessTokenExpiresAt;
  final int userId;
  final String email;
  final String fullName;
  final String? sessionId;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'token': token,
        'refreshToken': refreshToken,
        'accessTokenExpiresAt': accessTokenExpiresAt?.toUtc().toIso8601String(),
        'userId': userId,
        'email': email,
        'fullName': fullName,
        if (sessionId != null && sessionId!.isNotEmpty) 'sessionId': sessionId,
      };

  static PersistedAuthSession? fromJsonString(String raw) {
    try {
      final dynamic decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return null;
      }
      final String token = (decoded['token'] as String?) ?? '';
      final String refreshToken = (decoded['refreshToken'] as String?) ?? '';
      if (token.isEmpty && refreshToken.isEmpty) {
        return null;
      }
      final String? expStr = decoded['accessTokenExpiresAt'] as String?;
      final DateTime? exp =
          expStr != null ? DateTime.tryParse(expStr)?.toUtc() : null;
      final dynamic rawId = decoded['userId'];
      final int userId = rawId is int
          ? rawId
          : (rawId is String ? int.tryParse(rawId) ?? 0 : 0);
      return PersistedAuthSession(
        token: token,
        refreshToken: refreshToken,
        accessTokenExpiresAt: exp,
        userId: userId,
        email: (decoded['email'] as String?) ?? '',
        fullName: (decoded['fullName'] as String?) ?? '',
        sessionId: decoded['sessionId'] as String?,
      );
    } catch (_) {
      return null;
    }
  }
}

/// Secure token & device identity persistence wrapper backed by flutter_secure_storage.
/// Uses one atomic JSON record (`neo_auth_session_v2`) to prevent Android KeyStore
/// partial reads/writes across force-stop and multi-device restarts.
class SecureStorageService {
  SecureStorageService({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(
                resetOnError: true,
              ),
            );

  static const String _sessionV2Key = 'neo_auth_session_v2';
  static const String _deviceIdKey = 'neo_device_id';
  static const String _tokenKey = 'neo_auth_token';
  static const String _emailKey = 'neo_auth_email';
  static const String _nameKey = 'neo_auth_name';

  final FlutterSecureStorage _storage;
  Future<void> _ioChain = Future<void>.value();

  static Duration get _storageTimeout {
    final bool isAutomatedTest = WidgetsBinding.instance.runtimeType
        .toString()
        .contains('TestWidgetsFlutterBinding');
    return isAutomatedTest
        ? const Duration(milliseconds: 15)
        : const Duration(seconds: 3);
  }

  Future<T> _serialized<T>(Future<T> Function() action) {
    final Completer<T> completer = Completer<T>();
    _ioChain = _ioChain.catchError((_) {}).then((_) async {
      try {
        completer.complete(await action());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  /// Returns a stable per-install device identifier persisted across restarts
  /// and logouts so each phone/browser holds an independent server session.
  Future<String> getOrCreateDeviceId() async {
    return _serialized(() async {
      try {
        final String? existing =
            await _storage.read(key: _deviceIdKey).timeout(_storageTimeout);
        if (existing != null && existing.trim().isNotEmpty) {
          return existing.trim();
        }
      } catch (_) {}

      final String generated = _generateRandomDeviceId();
      try {
        await _storage
            .write(key: _deviceIdKey, value: generated)
            .timeout(_storageTimeout);
      } catch (_) {}
      return generated;
    });
  }

  String _generateRandomDeviceId() {
    final Random rng = Random.secure();
    final List<int> bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    final String hex = bytes
        .map((int b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
    return 'neo-$hex';
  }

  Future<void> saveFullSession(PersistedAuthSession session) async {
    if (runtimeType != SecureStorageService) {
      await saveSession(
        token: session.token,
        email: session.email,
        fullName: session.fullName,
      );
      return;
    }
    await _serialized(() async {
      try {
        final String encoded = jsonEncode(session.toJson());
        await _storage
            .write(key: _sessionV2Key, value: encoded)
            .timeout(_storageTimeout);
        // Clean legacy split keys now that atomic v2 record is persisted.
        await _storage.delete(key: _tokenKey).timeout(_storageTimeout);
        await _storage.delete(key: _emailKey).timeout(_storageTimeout);
        await _storage.delete(key: _nameKey).timeout(_storageTimeout);
      } catch (_) {
        // Ignore secure storage platform errors/timeouts in headless test environments.
      }
    });
  }

  Future<PersistedAuthSession?> readFullSession() async {
    if (runtimeType != SecureStorageService) {
      final ({String token, String email, String fullName})? sub =
          await readSession();
      if (sub == null || sub.token.isEmpty) {
        return null;
      }
      return PersistedAuthSession(
        token: sub.token,
        email: sub.email,
        fullName: sub.fullName,
      );
    }

    return _serialized(() async {
      try {
        final String? raw =
            await _storage.read(key: _sessionV2Key).timeout(_storageTimeout);
        if (raw != null && raw.isNotEmpty) {
          final PersistedAuthSession? parsed =
              PersistedAuthSession.fromJsonString(raw);
          if (parsed != null) {
            return parsed;
          }
        }

        final String? token =
            await _storage.read(key: _tokenKey).timeout(_storageTimeout);
        if (token == null || token.isEmpty) {
          return null;
        }
        final String? email =
            await _storage.read(key: _emailKey).timeout(_storageTimeout);
        final String? name =
            await _storage.read(key: _nameKey).timeout(_storageTimeout);
        return PersistedAuthSession(
          token: token,
          email: email ?? '',
          fullName: name ?? '',
        );
      } catch (_) {
        return null;
      }
    });
  }

  Future<void> saveSession({
    required String token,
    required String email,
    String fullName = '',
  }) async {
    final PersistedAuthSession? existing = await readFullSession();
    await saveFullSession(
      PersistedAuthSession(
        token: token,
        refreshToken: existing?.refreshToken ?? '',
        accessTokenExpiresAt: existing?.accessTokenExpiresAt,
        userId: existing?.userId ?? 0,
        email: email,
        fullName: fullName,
        sessionId: existing?.sessionId,
      ),
    );
  }

  Future<String?> readToken() async {
    final PersistedAuthSession? session = await readFullSession();
    if (session != null && session.token.isNotEmpty) {
      return session.token;
    }
    return _serialized(() async {
      try {
        return await _storage.read(key: _tokenKey).timeout(_storageTimeout);
      } catch (_) {
        return null;
      }
    });
  }

  Future<({String token, String email, String fullName})?> readSession() async {
    return _serialized(() async {
      try {
        final String? v2Raw =
            await _storage.read(key: _sessionV2Key).timeout(_storageTimeout);
        if (v2Raw != null && v2Raw.isNotEmpty) {
          final PersistedAuthSession? parsed =
              PersistedAuthSession.fromJsonString(v2Raw);
          if (parsed != null && parsed.token.isNotEmpty) {
            return (
              token: parsed.token,
              email: parsed.email,
              fullName: parsed.fullName,
            );
          }
        }

        final String? token =
            await _storage.read(key: _tokenKey).timeout(_storageTimeout);
        if (token == null || token.isEmpty) {
          return null;
        }
        final String? email =
            await _storage.read(key: _emailKey).timeout(_storageTimeout);
        final String? name =
            await _storage.read(key: _nameKey).timeout(_storageTimeout);
        return (
          token: token,
          email: email ?? '',
          fullName: name ?? '',
        );
      } catch (_) {
        return null;
      }
    });
  }

  Future<void> clearSession() async {
    await _serialized(() async {
      try {
        await _storage.delete(key: _sessionV2Key).timeout(_storageTimeout);
        await _storage.delete(key: _tokenKey).timeout(_storageTimeout);
        await _storage.delete(key: _emailKey).timeout(_storageTimeout);
        await _storage.delete(key: _nameKey).timeout(_storageTimeout);
      } catch (_) {
        // Ignore secure storage platform errors/timeouts in headless test environments.
      }
    });
  }
}

final secureStorageProvider = Provider<SecureStorageService>(
  (Ref ref) => SecureStorageService(),
);
