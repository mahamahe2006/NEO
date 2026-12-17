import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_config.dart';
import '../api/dio_client.dart';
import 'secure_storage_service.dart';

/// Authenticated user identity returned by the PHP backend.
class AuthUser {
  const AuthUser({
    required this.id,
    required this.fullName,
    required this.email,
  });

  final int id;
  final String fullName;
  final String email;

  String get firstName {
    final String trimmed = fullName.trim();
    if (trimmed.isEmpty) {
      return email.split('@').first;
    }
    return trimmed.split(RegExp(r'\s+')).first;
  }

  factory AuthUser.fromJson(
    Map<String, dynamic> json, {
    String fallbackEmail = '',
    String fallbackName = '',
  }) {
    final dynamic rawId = json['id'];
    final int id = rawId is int
        ? rawId
        : (rawId is String ? int.tryParse(rawId) ?? 0 : 0);
    return AuthUser(
      id: id,
      fullName: (json['fullName'] as String?) ??
          (json['name'] as String?) ??
          fallbackName,
      email: (json['email'] as String?) ?? fallbackEmail,
    );
  }
}

/// Result returned by PHP authentication endpoints.
class AuthApiResult {
  const AuthApiResult({
    required this.success,
    required this.message,
    this.token,
    this.user,
  });

  final bool success;
  final String message;
  final String? token;
  final AuthUser? user;
}

/// Result status when validating a persisted token with the PHP backend.
enum SessionValidationStatus {
  unauthenticated,
  authenticated,
  expired,
  networkUnavailable,
}

/// Outcome of validating a stored session token against `/api/auth/me`.
class AuthSessionValidationResult {
  const AuthSessionValidationResult({
    required this.status,
    this.user,
    this.token,
    this.message,
  });

  final SessionValidationStatus status;
  final AuthUser? user;
  final String? token;
  final String? message;
}

/// Active client-side authentication state synced with SecureStorageService.
class AuthSession {
  const AuthSession({
    this.user,
    this.token,
    this.isRestoring = false,
  });

  final AuthUser? user;
  final String? token;
  final bool isRestoring;

  bool get isAuthenticated =>
      token != null && token!.isNotEmpty && user != null;
}

/// Handles Sign In, Sign Up, session verification, and password reset calls to
/// the PHP backend. Never fabricates authentication when the backend fails.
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
        final dynamic rawUser = data['user'];
        final AuthUser user = rawUser is Map<String, dynamic>
            ? AuthUser.fromJson(rawUser, fallbackEmail: email)
            : AuthUser(id: 0, fullName: '', email: email);

        await storage.saveSession(
          token: token,
          email: user.email,
          fullName: user.fullName,
        );
        dioClient.setAuthToken(token);
        return AuthApiResult(
          success: true,
          message: (data['message'] as String?) ?? 'Signed in successfully.',
          token: token,
          user: user,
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
        final dynamic rawUser = data['user'];
        final AuthUser user = rawUser is Map<String, dynamic>
            ? AuthUser.fromJson(
                rawUser,
                fallbackEmail: email,
                fallbackName: fullName,
              )
            : AuthUser(id: 0, fullName: fullName, email: email);

        if (token != null && token.isNotEmpty) {
          await storage.saveSession(
            token: token,
            email: user.email,
            fullName: user.fullName,
          );
          dioClient.setAuthToken(token);
        }
        return AuthApiResult(
          success: true,
          message: (data['message'] as String?) ?? 'Account created.',
          token: token,
          user: user,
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

  Future<AuthUser?> fetchCurrentUser() async {
    try {
      final Response<dynamic> response =
          await dioClient.client.get<dynamic>(ApiConfig.mePath);
      final dynamic data = response.data;
      if (response.statusCode == 200 &&
          data is Map<String, dynamic> &&
          data['user'] is Map<String, dynamic>) {
        return AuthUser.fromJson(data['user'] as Map<String, dynamic>);
      }
      return null;
    } on DioException catch (error) {
      if (error.response?.statusCode == 401) {
        await storage.clearSession();
        dioClient.setAuthToken(null);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Validates any locally stored token against the PHP backend (`/api/auth/me`).
  /// Never trusts local storage alone as proof of active authentication.
  Future<AuthSessionValidationResult> validateSavedSession() async {
    final ({String token, String email, String fullName})? saved =
        await storage.readSession();
    if (saved == null || saved.token.isEmpty) {
      dioClient.setAuthToken(null);
      return const AuthSessionValidationResult(
        status: SessionValidationStatus.unauthenticated,
      );
    }

    dioClient.setAuthToken(saved.token);
    try {
      final Response<dynamic> response =
          await dioClient.client.get<dynamic>(ApiConfig.mePath);
      final dynamic data = response.data;
      if (response.statusCode == 200 &&
          data is Map<String, dynamic> &&
          data['user'] is Map<String, dynamic>) {
        final AuthUser remoteUser = AuthUser.fromJson(
          data['user'] as Map<String, dynamic>,
          fallbackEmail: saved.email,
          fallbackName: saved.fullName,
        );
        await storage.saveSession(
          token: saved.token,
          email: remoteUser.email,
          fullName: remoteUser.fullName,
        );
        return AuthSessionValidationResult(
          status: SessionValidationStatus.authenticated,
          user: remoteUser,
          token: saved.token,
        );
      }
      await storage.clearSession();
      dioClient.setAuthToken(null);
      return const AuthSessionValidationResult(
        status: SessionValidationStatus.expired,
        message: 'Session invalid. Please sign in again.',
      );
    } on DioException catch (error) {
      if (error.response?.statusCode == 401) {
        await storage.clearSession();
        dioClient.setAuthToken(null);
        return const AuthSessionValidationResult(
          status: SessionValidationStatus.expired,
          message: 'Your session expired. Please sign in again.',
        );
      }
      // Backend unavailable or timed out: do NOT treat local token as authenticated.
      dioClient.setAuthToken(null);
      return AuthSessionValidationResult(
        status: SessionValidationStatus.networkUnavailable,
        message: _extractDioError(
          error,
          'Authentication verification unavailable',
        ),
      );
    } catch (_) {
      dioClient.setAuthToken(null);
      return const AuthSessionValidationResult(
        status: SessionValidationStatus.networkUnavailable,
        message: 'Unable to verify your session right now. Please sign in.',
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

/// Reactive authentication session state persisted across app restarts.
class AuthSessionNotifier extends Notifier<AuthSession> {
  Future<AuthSessionValidationResult>? _inFlightValidation;

  @override
  AuthSession build() {
    Future<void>.microtask(restoreSession);
    return const AuthSession(isRestoring: true);
  }

  Future<void> restoreSession() async {
    await restoreAndValidateSession();
  }

  Future<AuthSessionValidationResult> restoreAndValidateSession() async {
    if (state.isAuthenticated && !state.isRestoring) {
      return AuthSessionValidationResult(
        status: SessionValidationStatus.authenticated,
        user: state.user,
        token: state.token,
      );
    }
    _inFlightValidation ??= _performValidation();
    try {
      return await _inFlightValidation!;
    } finally {
      _inFlightValidation = null;
    }
  }

  Future<AuthSessionValidationResult> _performValidation() async {
    if (state.isAuthenticated && !state.isRestoring) {
      return AuthSessionValidationResult(
        status: SessionValidationStatus.authenticated,
        user: state.user,
        token: state.token,
      );
    }

    final AuthSessionValidationResult result =
        await ref.read(authServiceProvider).validateSavedSession();

    if (result.status == SessionValidationStatus.authenticated &&
        result.user != null &&
        result.token != null) {
      state = AuthSession(
        token: result.token,
        user: result.user,
        isRestoring: false,
      );
      return result;
    }

    // Never trust a local token if remote backend verification did not succeed.
    state = const AuthSession(isRestoring: false);
    return result;
  }

  void setSession({required AuthUser user, required String token}) {
    ref.read(dioClientProvider).setAuthToken(token);
    state = AuthSession(user: user, token: token, isRestoring: false);
  }

  Future<void> updateUserFullName(String fullName) async {
    final AuthUser? current = state.user;
    final String? token = state.token;
    final String clean = fullName.trim();
    if (current == null || token == null || clean.isEmpty) {
      return;
    }
    final AuthUser updated = AuthUser(
      id: current.id,
      fullName: clean,
      email: current.email,
    );
    state = AuthSession(user: updated, token: token);
    await ref.read(secureStorageProvider).saveSession(
          token: token,
          email: updated.email,
          fullName: updated.fullName,
        );
  }

  Future<void> signOut() async {
    ref.read(dioClientProvider).setAuthToken(null);
    state = const AuthSession(isRestoring: false);
    await ref.read(secureStorageProvider).clearSession();
  }
}

final authSessionProvider =
    NotifierProvider<AuthSessionNotifier, AuthSession>(
  AuthSessionNotifier.new,
);
