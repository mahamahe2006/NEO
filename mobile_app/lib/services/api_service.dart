import 'dart:async';
import 'dart:convert';

import '../core/config/api_config.dart';
import '../models/health_status.dart';
import 'http_transport_response.dart';
import 'http_transport_stub.dart'
    if (dart.library.io) 'http_transport_io.dart'
    if (dart.library.js_interop) 'http_transport_web.dart'
    if (dart.library.html) 'http_transport_web.dart';

/// User-facing exception thrown when a chat request to the backend fails.
class ApiException implements Exception {
  const ApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

/// Cross-platform HTTP client service communicating with the NEO AI PHP backend.
class ApiService {
  const ApiService();

  /// Queries `GET /api/health` on [baseUrl] and parses server + MySQL status.
  Future<HealthCheckResult> checkHealth([String? baseUrl]) async {
    final String normalizedBase = ApiConfig.normalizeBaseUrl(
      baseUrl ?? ApiConfig.baseUrl,
    );

    if (!ApiConfig.isValidBaseUrl(normalizedBase)) {
      return HealthCheckResult(
        state: BackendHealthState.error,
        serverStatus: 'invalid url',
        databaseStatus: 'unknown',
        message: 'Invalid backend URL. Use http://<host>:<port>.',
        checkedAt: DateTime.now(),
      );
    }

    final Uri uri = ApiConfig.healthUriFor(normalizedBase);

    try {
      final HttpTransportResponse response = await performHttpGet(
        uri,
        ApiConfig.requestTimeout,
      );
      return _parseHealthResponse(response.statusCode, response.body);
    } on TimeoutException {
      return HealthCheckResult(
        state: BackendHealthState.error,
        serverStatus: 'timeout',
        databaseStatus: 'unknown',
        message:
            'Request timed out after ${ApiConfig.requestTimeout.inSeconds}s reaching $uri.',
        checkedAt: DateTime.now(),
      );
    } on FormatException {
      return HealthCheckResult(
        state: BackendHealthState.error,
        serverStatus: 'invalid response',
        databaseStatus: 'unknown',
        message: 'Backend returned non-JSON response.',
        checkedAt: DateTime.now(),
      );
    } catch (error) {
      return HealthCheckResult(
        state: BackendHealthState.error,
        serverStatus: 'unreachable',
        databaseStatus: 'unknown',
        message: error.toString().replaceFirst('Exception: ', ''),
        checkedAt: DateTime.now(),
      );
    }
  }

  /// Sends a user message and prior turns to `POST /api/chat` and returns the AI reply.
  Future<String> sendChatMessage({
    required String message,
    required List<Map<String, String>> history,
    String? baseUrl,
  }) async {
    final String normalizedBase = ApiConfig.normalizeBaseUrl(
      baseUrl ?? ApiConfig.baseUrl,
    );

    if (!ApiConfig.isValidBaseUrl(normalizedBase)) {
      throw const ApiException('Invalid backend URL configured in Settings.');
    }

    final Uri uri = ApiConfig.chatUriFor(normalizedBase);
    final String payload = jsonEncode(<String, dynamic>{
      'message': message,
      'history': history,
    });

    final HttpTransportResponse response;
    try {
      response = await performHttpPost(
        uri,
        payload,
        ApiConfig.chatTimeout,
      );
    } on TimeoutException {
      throw ApiException(
        'Request timed out after ${ApiConfig.chatTimeout.inSeconds}s waiting for AI response.',
      );
    } catch (error) {
      throw ApiException(error.toString().replaceFirst('Exception: ', ''));
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      throw ApiException(
        'Backend returned an invalid response (HTTP ${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }

    if (decoded is! Map<String, dynamic>) {
      throw ApiException(
        'Unexpected JSON response from backend (HTTP ${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }

    final bool success = decoded['success'] == true;
    final String? reply = decoded['reply']?.toString();
    final String? errorMessage = decoded['error']?.toString();

    if (response.statusCode >= 200 &&
        response.statusCode < 300 &&
        success &&
        reply != null &&
        reply.trim().isNotEmpty) {
      return reply.trim();
    }

    throw ApiException(
      (errorMessage != null && errorMessage.trim().isNotEmpty)
          ? errorMessage.trim()
          : 'Chat request failed (HTTP ${response.statusCode}).',
      statusCode: response.statusCode,
    );
  }

  HealthCheckResult _parseHealthResponse(int statusCode, String body) {
    final Object? decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Expected JSON object');
    }

    final String server = (decoded['server'] ?? 'unknown').toString();
    final String database = (decoded['database'] ?? 'unknown').toString();
    final String? errorDetail = decoded['error']?.toString();

    if (statusCode == 200 &&
        server == 'healthy' &&
        database == 'connected') {
      return HealthCheckResult(
        state: BackendHealthState.healthy,
        serverStatus: server,
        databaseStatus: database,
        statusCode: statusCode,
        message: 'PHP backend and MySQL database are connected.',
        checkedAt: DateTime.now(),
      );
    }

    if (statusCode == 503 || database == 'disconnected') {
      return HealthCheckResult(
        state: BackendHealthState.degraded,
        serverStatus: server,
        databaseStatus: database,
        statusCode: statusCode,
        message: errorDetail ??
            'PHP server is reachable, but MySQL database is disconnected.',
        checkedAt: DateTime.now(),
      );
    }

    return HealthCheckResult(
      state: BackendHealthState.error,
      serverStatus: server,
      databaseStatus: database,
      statusCode: statusCode,
      message: errorDetail ?? 'Unexpected health status (HTTP $statusCode).',
      checkedAt: DateTime.now(),
    );
  }
}
