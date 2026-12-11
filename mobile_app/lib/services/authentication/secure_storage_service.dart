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
      ]);
    } catch (_) {
      // Ignore secure storage platform errors in headless test environments.
    }
  }

  Future<String?> readToken() async {
    try {
      return await _storage.read(key: _tokenKey);
    } catch (_) {
      return null;
    }
  }

  Future<({String token, String email, String fullName})?> readSession() async {
    try {
      final String? token = await _storage.read(key: _tokenKey);
      if (token == null || token.isEmpty) {
        return null;
      }
      final String email = (await _storage.read(key: _emailKey)) ?? '';
      final String fullName = (await _storage.read(key: _nameKey)) ?? '';
      return (token: token, email: email, fullName: fullName);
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
      ]);
    } catch (_) {
      // Ignore secure storage platform errors in headless test environments.
    }
  }
}

final secureStorageProvider = Provider<SecureStorageService>(
  (Ref ref) => SecureStorageService(),
);
