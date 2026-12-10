import 'package:flutter/foundation.dart';

/// Backend API configuration for NEO AI.
///
/// Defaults automatically by platform:
/// - Laptop / Web (Chrome, Windows, desktop): `http://localhost:5000`
/// - Android Emulator: `http://10.0.2.2:5000`
///
/// For a physical Android phone on the same Wi-Fi network, override at launch:
/// `flutter run --dart-define=NEO_API_BASE_URL=http://<YOUR_LAN_IP>:5000`
/// or update the URL in Profile -> PHP Backend Endpoint.
class ApiConfig {
  ApiConfig._();

  static const String localBaseUrl = 'http://localhost:5000';
  static const String emulatorBaseUrl = 'http://10.0.2.2:5000';

  static const String _envOverride = String.fromEnvironment(
    'NEO_API_BASE_URL',
    defaultValue: '',
  );

  static String get baseUrl {
    if (_envOverride.isNotEmpty) {
      return _envOverride;
    }
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return emulatorBaseUrl;
    }
    return localBaseUrl;
  }

  static const String healthPath = '/api/health';
  static const String chatPath = '/api/chat';
  static const String topicsPath = '/api/topics';

  static const Duration requestTimeout = Duration(seconds: 10);
  static const Duration chatTimeout = Duration(seconds: 65);

  /// Normalizes a user-entered or configured base URL by trimming trailing slashes.
  static String normalizeBaseUrl(String rawUrl) {
    final String trimmed = rawUrl.trim();
    return trimmed.replaceAll(RegExp(r'/+$'), '');
  }

  /// Validates that [rawUrl] is an HTTP/HTTPS URL with a non-empty host.
  static bool isValidBaseUrl(String rawUrl) {
    final Uri? uri = Uri.tryParse(normalizeBaseUrl(rawUrl));
    if (uri == null) {
      return false;
    }
    return (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
  }

  /// Builds the `/api/health` endpoint URI for the given [baseUrl].
  static Uri healthUriFor([String? customBaseUrl]) {
    final String effective = normalizeBaseUrl(customBaseUrl ?? baseUrl);
    return Uri.parse('$effective$healthPath');
  }

  /// Builds the `/api/chat` endpoint URI for the given [baseUrl].
  static Uri chatUriFor([String? customBaseUrl]) {
    final String effective = normalizeBaseUrl(customBaseUrl ?? baseUrl);
    return Uri.parse('$effective$chatPath');
  }

  static Uri get healthUri => healthUriFor();
  static Uri get chatUri => chatUriFor();
  static Uri get topicsUri => Uri.parse('${normalizeBaseUrl(baseUrl)}$topicsPath');
}
