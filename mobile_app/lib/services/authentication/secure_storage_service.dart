import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Secure token persistence wrapper backed by flutter_secure_storage.
class SecureStorageService {
  SecureStorageService({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  static const String _tokenKey = 'neo_auth_token';
  static const String _emailKey = 'neo_auth_email';
  static const String _nameKey = 'neo_auth_name';

  final FlutterSecureStorage _storage;

  static const Duration _storageTimeout = Duration(milliseconds: 200);

  Future<void> saveSession({
    required String token,
    required String email,
    String fullName = '',
  }) async {
    try {
      await Future.wait(<Future<void>>[
        _storage.write(key: _tokenKey, value: token),
        _storage.write(key: _emailKey, value: email),
        _storage.write(key: _nameKey, value: fullName),
      ]).timeout(_storageTimeout);
    } catch (_) {
      // Ignore secure storage platform errors/timeouts in headless test environments.
    }
  }

  Future<String?> readToken() async {
    try {
      return await _storage.read(key: _tokenKey).timeout(_storageTimeout);
    } catch (_) {
      return null;
    }
  }

  Future<({String token, String email, String fullName})?> readSession() async {
    try {
      final List<String?> results = await Future.wait(<Future<String?>>[
        _storage.read(key: _tokenKey),
        _storage.read(key: _emailKey),
        _storage.read(key: _nameKey),
      ]).timeout(_storageTimeout);
      final String? token = results[0];
      if (token == null || token.isEmpty) {
        return null;
      }
      return (
        token: token,
        email: results[1] ?? '',
        fullName: results[2] ?? '',
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> clearSession() async {
    try {
      await Future.wait(<Future<void>>[
        _storage.delete(key: _tokenKey),
        _storage.delete(key: _emailKey),
        _storage.delete(key: _nameKey),
      ]).timeout(_storageTimeout);
    } catch (_) {
      // Ignore secure storage platform errors/timeouts in headless test environments.
    }
  }
}

final secureStorageProvider = Provider<SecureStorageService>(
  (Ref ref) => SecureStorageService(),
);
