import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_config.dart';
import '../api/dio_client.dart';
import 'secure_storage_service.dart';

/// Result returned by PHP authentication endpoints.
class AuthApiResult {
  const AuthApiResult({
    required this.success,
    required this.message,
    this.token,
  });

  final bool success;
  final String message;
  final String? token;
}

/// Handles Sign In, Sign Up, and password reset calls to the PHP backend.
/// Never fabricates successful authentication when the backend is unavailable.
class AuthService {
  AuthService({
    required this.dioClient,
    required this.storage,
  });

  final DioClient dioClient;
  final SecureStorageService storage;

  Future<AuthApiResult> login({
    required String email,
    required String password,
  }) async {
    try {
      final Response<dynamic> response = await dioClient.client.post<dynamic>(
        ApiConfig.loginPath,
        data: <String, dynamic>{'email': email, 'password': password},
      );

      final dynamic data = response.data;
      if (response.statusCode == 200 &&
          data is Map<String, dynamic> &&
          data['token'] is String) {
        final String token = data['token'] as String;
        await storage.saveSession(token: token, email: email);
        dioClient.setAuthToken(token);
        return AuthApiResult(
          success: true,
          message: (data['message'] as String?) ?? 'Signed in successfully.',
          token: token,
        );
      }

      return const AuthApiResult(
        success: false,
        message: 'Authentication failed: invalid server response.',
      );
    } on DioException catch (error) {
      return AuthApiResult(
        success: false,
        message: _extractDioError(error, 'Sign in endpoint unavailable'),
      );
    } catch (_) {
      return const AuthApiResult(
        success: false,
        message: 'Unexpected error while contacting authentication service.',
      );
    }
  }

  Future<AuthApiResult> signup({
    required String fullName,
    required String email,
    required String password,
  }) async {
    try {
      final Response<dynamic> response = await dioClient.client.post<dynamic>(
        ApiConfig.signupPath,
        data: <String, dynamic>{
          'fullName': fullName,
          'email': email,
          'password': password,
        },
      );

      final dynamic data = response.data;
      if ((response.statusCode == 200 || response.statusCode == 201) &&
          data is Map<String, dynamic>) {
        final String? token = data['token'] as String?;
        if (token != null && token.isNotEmpty) {
          await storage.saveSession(token: token, email: email);
          dioClient.setAuthToken(token);
        }
        return AuthApiResult(
          success: true,
          message: (data['message'] as String?) ?? 'Account created.',
          token: token,
        );
      }

      return const AuthApiResult(
        success: false,
        message: 'Unable to create account: unexpected server response.',
      );
    } on DioException catch (error) {
      return AuthApiResult(
        success: false,
        message: _extractDioError(error, 'Registration endpoint unavailable'),
      );
    } catch (_) {
      return const AuthApiResult(
        success: false,
        message: 'Unexpected error while creating account.',
      );
    }
  }

  Future<AuthApiResult> forgotPassword({required String email}) async {
    try {
      final Response<dynamic> response = await dioClient.client.post<dynamic>(
        ApiConfig.forgotPasswordPath,
        data: <String, dynamic>{'email': email},
      );
      final dynamic data = response.data;
      if (response.statusCode == 200 && data is Map<String, dynamic>) {
        return AuthApiResult(
          success: true,
          message: (data['message'] as String?) ??
              'Password reset instructions sent if the account exists.',
        );
      }
      return const AuthApiResult(
        success: false,
        message: 'Password reset endpoint returned an unexpected response.',
      );
    } on DioException catch (error) {
      return AuthApiResult(
        success: false,
        message: _extractDioError(error, 'Password reset endpoint unavailable'),
      );
    } catch (_) {
      return const AuthApiResult(
        success: false,
        message: 'Unable to contact password reset service.',
      );
    }
  }

  String _extractDioError(DioException error, String fallbackTitle) {
    final dynamic rawData = error.response?.data;
    Map<String, dynamic>? parsed;
    if (rawData is Map<String, dynamic>) {
      parsed = rawData;
    } else if (rawData is String && rawData.trim().isNotEmpty) {
      try {
        final dynamic decoded = jsonDecode(rawData);
        if (decoded is Map<String, dynamic>) {
          parsed = decoded;
        }
      } catch (_) {}
    }

    if (parsed != null && parsed['error'] is String) {
      return parsed['error'] as String;
    }
    if (error.response?.statusCode == 404) {
      return '$fallbackTitle on PHP backend (${ApiConfig.baseUrl}).';
    }
    if (error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.receiveTimeout ||
        error.type == DioExceptionType.sendTimeout) {
      return 'Request to PHP backend (${ApiConfig.baseUrl}) timed out. Please try again.';
    }
    return 'Cannot connect to PHP backend (${ApiConfig.baseUrl}). Please ensure the server is running.';
  }
}

final authServiceProvider = Provider<AuthService>((Ref ref) {
  return AuthService(
    dioClient: ref.watch(dioClientProvider),
    storage: ref.watch(secureStorageProvider),
  );
});
