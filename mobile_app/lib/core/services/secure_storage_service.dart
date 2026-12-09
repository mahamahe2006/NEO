import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Secure token/session persistence wrapper using flutter_secure_storage.
class SecureStorageService {
  SecureStorageService({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  static const String _sessionTokenKey = 'neo_session_token';
  static const String _userEmailKey = 'neo_user_email';

  final FlutterSecureStorage _storage;

  Future<void> saveSession({
    required String token,
    required String email,
  }) async {
    try {
      await _storage.write(key: _sessionTokenKey, value: token);
      await _storage.write(key: _userEmailKey, value: email);
    } catch (_) {
      // Fallback silently in unsupported test/preview sandboxes.
    }
  }

  Future<String?> readToken() async {
    try {
      return await _storage.read(key: _sessionTokenKey);
    } catch (_) {
      return null;
    }
  }

  Future<void> clearSession() async {
    try {
      await _storage.delete(key: _sessionTokenKey);
      await _storage.delete(key: _userEmailKey);
    } catch (_) {
      // Ignore storage errors on unsupported platforms.
    }
  }
}
