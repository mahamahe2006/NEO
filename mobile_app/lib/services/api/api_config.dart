import 'package:flutter/foundation.dart';

/// Backend API configuration for NEO AI (PHP + Qwen3/LoRA architecture).
class ApiConfig {
  ApiConfig._();

  static const String _envOverride = String.fromEnvironment('NEO_API_BASE_URL');
  static String? _runtimeBaseUrl;

  /// Development Android candidates tried automatically when no compile-time
  /// `NEO_API_BASE_URL` override is provided:
  /// - `127.0.0.1:5000` (physical phone via `adb reverse tcp:5000 tcp:5000`)
  /// - `10.143.160.219:5000` (physical phone on current laptop Wi-Fi/hotspot)
  /// - `10.16.238.219:5000` (physical phone on alternate laptop Wi-Fi LAN)
  /// - `10.0.2.2:5000` (Android Emulator host alias)
  static const List<String> androidCandidates = <String>[
    'http://127.0.0.1:5000',
    'http://10.16.238.113:5000',
    'http://10.143.160.113:5000',
    'http://10.143.160.219:5000',
    'http://10.16.238.219:5000',
    'http://10.0.2.2:5000',
  ];

  static bool get hasEnvOverride => _envOverride.isNotEmpty;

  static void setRuntimeBaseUrl(String? url) {
    final String clean = (url ?? '').trim();
    _runtimeBaseUrl = clean.isEmpty ? null : clean.replaceAll(RegExp(r'/+$'), '');
  }

  static String get baseUrl {
    if (_envOverride.isNotEmpty) {
      return _envOverride;
    }
    if (_runtimeBaseUrl != null && _runtimeBaseUrl!.isNotEmpty) {
      return _runtimeBaseUrl!;
    }
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:5000';
    }
    return 'http://localhost:5000';
  }

  static const String healthPath = '/api/health';
  static const String chatPath = '/api/chat';
  static const String chatStreamPath = '/api/chat/stream';
  static const String chatFilePath = '/api/chat/file';
  static const String chatHistoryPath = '/api/chat/history';
  static const String conversationsPath = '/api/conversations';
  static const String agentTurnPath = '/api/agent/turn';
  static const String actionsPath = '/api/actions';
  static const String actionStatusPath = '/api/actions/status';
  static const String aiTunnelPath = '/api/ai/tunnel';
  static const String loginPath = '/api/auth/login';
  static const String signupPath = '/api/auth/signup';
  static const String refreshPath = '/api/auth/refresh';
  static const String logoutPath = '/api/auth/logout';
  static const String mePath = '/api/auth/me';
  static const String forgotPasswordPath = '/api/auth/forgot-password';
  static const String profilePath = '/api/profile';
  static const String profileMemoriesPath = '/api/profile/memories';
  static const String healthSchedulesPath = '/api/health-schedules';

  static const Duration connectTimeout = Duration(seconds: 8);
  static const Duration requestTimeout = Duration(seconds: 20);
  static const Duration chatTimeout = Duration(seconds: 95);
  static const Duration streamTimeout = Duration(seconds: 150);
}
