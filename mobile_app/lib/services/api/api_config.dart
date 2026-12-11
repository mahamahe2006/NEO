import 'package:flutter/foundation.dart';

/// Backend API configuration for NEO AI (PHP + Python/Qwen2.5 architecture).
class ApiConfig {
  ApiConfig._();

  static const String _envOverride = String.fromEnvironment('NEO_API_BASE_URL');

  static String get baseUrl {
    if (_envOverride.isNotEmpty) {
      return _envOverride;
    }
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:5000';
    }
    return 'http://localhost:5000';
  }

  static const String healthPath = '/api/health';
  static const String chatPath = '/api/chat';
  static const String chatHistoryPath = '/api/chat/history';
  static const String agentTurnPath = '/api/agent/turn';
  static const String actionsPath = '/api/actions';
  static const String actionStatusPath = '/api/actions/status';
  static const String aiTunnelPath = '/api/ai/tunnel';
  static const String loginPath = '/api/auth/login';
  static const String signupPath = '/api/auth/signup';
  static const String forgotPasswordPath = '/api/auth/forgot-password';

  static const Duration requestTimeout = Duration(seconds: 20);
  static const Duration chatTimeout = Duration(seconds: 65);
}
