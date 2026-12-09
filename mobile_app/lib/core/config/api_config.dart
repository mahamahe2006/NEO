import 'package:flutter/foundation.dart';

/// Backend API configuration for NEO AI.
///
/// Defaults to `http://localhost:5000` on Flutter Web and `http://10.0.2.2:5000`
/// on Android Emulator. Override at build/run time using:
/// `flutter run --dart-define=NEO_API_BASE_URL=http://<YOUR_LAN_IP>:5000`
class ApiConfig {
  ApiConfig._();

  static const String _envOverride = String.fromEnvironment('NEO_API_BASE_URL');

  static String get baseUrl {
    if (_envOverride.isNotEmpty) {
      return _envOverride;
    }
    return kIsWeb ? 'http://localhost:5000' : 'http://10.0.2.2:5000';
  }

  static const String healthPath = '/api/health';
  static const String chatPath = '/api/chat';
  static const String topicsPath = '/api/topics';

  static const Duration requestTimeout = Duration(seconds: 6);

  static Uri get healthUri => Uri.parse('$baseUrl$healthPath');
  static Uri get chatUri => Uri.parse('$baseUrl$chatPath');
  static Uri get topicsUri => Uri.parse('$baseUrl$topicsPath');
}
