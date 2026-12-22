import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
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
      fullName:
          (json['fullName'] as String?) ??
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
    this.refreshToken,
    this.expiresInSeconds,
    this.sessionId,
    this.user,
  });

  final bool success;
  final String message;
  final String? token;
  final String? refreshToken;
  final int? expiresInSeconds;
  final String? sessionId;
  final AuthUser? user;
}

/// Result status when validating a persisted session with the PHP backend.
enum SessionValidationStatus {
  unauthenticated,
  authenticated,
  expired,
  networkUnavailable,
}

/// Outcome of restoring/validating a persisted session against the PHP backend.
class AuthSessionValidationResult {
  const AuthSessionValidationResult({
    required this.status,
    this.user,
    this.token,
    this.message,
    this.hasSavedSession = false,
  });

  final SessionValidationStatus status;
  final AuthUser? user;
  final String? token;
  final String? message;
  final bool hasSavedSession;
}

/// Active client-side authentication state synced with SecureStorageService.
class AuthSession {
  const AuthSession({this.user, this.token, this.isRestoring = false});

  final AuthUser? user;
  final String? token;
  final bool isRestoring;

  bool get isAuthenticated =>
      token != null && token!.isNotEmpty && user != null;
}

/// Handles Sign In, Sign Up, device-scoped refresh token rotation, session
/// verification, backend logout revocation, and password reset calls.
/// Never fabricates authentication when the backend rejects or is unreachable.
class AuthService {
  AuthService({required this.dioClient, required this.storage});

  final DioClient dioClient;
  final SecureStorageService storage;
  Future<AuthSessionValidationResult>? _inFlightRefresh;

  String get _platformTag => kIsWeb ? 'web' : defaultTargetPlatform.name;

  DateTime? _computeExpiry(dynamic rawExpiresIn) {
    final int? seconds = rawExpiresIn is int
        ? rawExpiresIn
        : (rawExpiresIn is String ? int.tryParse(rawExpiresIn) : null);
    if (seconds == null || seconds <= 0) {
      return null;
    }
    return DateTime.now().toUtc().add(Duration(seconds: seconds));
  }

  Future<AuthApiResult> login({
    required String email,
    required String password,
  }) async {
    try {
      final String deviceId = await storage.getOrCreateDeviceId();
      final Response<dynamic> response = await dioClient.client.post<dynamic>(
        ApiConfig.loginPath,
        data: <String, dynamic>{
          'email': email,
          'password': password,
          'deviceId': deviceId,
          'platform': _platformTag,
        },
      );

      final dynamic data = response.data;
      if (response.statusCode == 200 && data is Map<String, dynamic>) {
        final String? token =
            (data['accessToken'] as String?) ?? (data['token'] as String?);
        if (token != null && token.isNotEmpty) {
          final String refreshToken = (data['refreshToken'] as String?) ?? '';
          final String? sessionId = data['sessionId'] as String?;
          final DateTime? expiresAt = _computeExpiry(data['expiresIn']);
          final dynamic rawUser = data['user'];
          final AuthUser user = rawUser is Map<String, dynamic>
              ? AuthUser.fromJson(rawUser, fallbackEmail: email)
              : AuthUser(id: 0, fullName: '', email: email);

          await storage.saveFullSession(
            PersistedAuthSession(
              token: token,
              refreshToken: refreshToken,
              accessTokenExpiresAt: expiresAt,
              userId: user.id,
              email: user.email,
              fullName: user.fullName,
              sessionId: sessionId,
            ),
          );
          dioClient.setAuthToken(token);
          return AuthApiResult(
            success: true,
            message: (data['message'] as String?) ?? 'Signed in successfully.',
            token: token,
            refreshToken: refreshToken,
            sessionId: sessionId,
            user: user,
          );
        }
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
      final String deviceId = await storage.getOrCreateDeviceId();
      final Response<dynamic> response = await dioClient.client.post<dynamic>(
        ApiConfig.signupPath,
        data: <String, dynamic>{
          'fullName': fullName,
          'email': email,
          'password': password,
          'deviceId': deviceId,
          'platform': _platformTag,
        },
      );

      final dynamic data = response.data;
      if ((response.statusCode == 200 || response.statusCode == 201) &&
          data is Map<String, dynamic>) {
        final String? token =
            (data['accessToken'] as String?) ?? (data['token'] as String?);
        final String refreshToken = (data['refreshToken'] as String?) ?? '';
        final String? sessionId = data['sessionId'] as String?;
        final DateTime? expiresAt = _computeExpiry(data['expiresIn']);
        final dynamic rawUser = data['user'];
        final AuthUser user = rawUser is Map<String, dynamic>
            ? AuthUser.fromJson(
                rawUser,
                fallbackEmail: email,
                fallbackName: fullName,
              )
            : AuthUser(id: 0, fullName: fullName, email: email);

        if (token != null && token.isNotEmpty) {
          await storage.saveFullSession(
            PersistedAuthSession(
              token: token,
              refreshToken: refreshToken,
              accessTokenExpiresAt: expiresAt,
              userId: user.id,
              email: user.email,
              fullName: user.fullName,
              sessionId: sessionId,
            ),
          );
          dioClient.setAuthToken(token);
        }
        return AuthApiResult(
          success: true,
          message: (data['message'] as String?) ?? 'Account created.',
          token: token,
          refreshToken: refreshToken,
          sessionId: sessionId,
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
      final Response<dynamic> response = await dioClient.client.get<dynamic>(
        ApiConfig.mePath,
      );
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

  /// Refreshes the active access token using the persisted per-device refresh
  /// token with a single-flight lock so concurrent 401 responses share one refresh.
  Future<AuthSessionValidationResult> refreshSession() {
    return _inFlightRefresh ??= _performRefresh().whenComplete(() {
      _inFlightRefresh = null;
    });
  }

  Future<AuthSessionValidationResult> _performRefresh() async {
    final PersistedAuthSession? saved = await storage.readFullSession();
    if (saved == null || saved.refreshToken.isEmpty) {
      await storage.clearSession();
      dioClient.setAuthToken(null);
      return const AuthSessionValidationResult(
        status: SessionValidationStatus.expired,
        message: 'Your session expired. Please sign in again.',
      );
    }

    try {
      final String deviceId = await storage.getOrCreateDeviceId();
      final Response<dynamic> response = await dioClient.client.post<dynamic>(
        ApiConfig.refreshPath,
        data: <String, dynamic>{
          'refreshToken': saved.refreshToken,
          'deviceId': deviceId,
        },
      );
      final dynamic data = response.data;
      if (response.statusCode == 200 && data is Map<String, dynamic>) {
        final String? newToken =
            (data['accessToken'] as String?) ?? (data['token'] as String?);
        if (newToken != null && newToken.isNotEmpty) {
          final String newRefresh =
              (data['refreshToken'] as String?) ?? saved.refreshToken;
          final String? sessionId =
              (data['sessionId'] as String?) ?? saved.sessionId;
          final DateTime? expiresAt = _computeExpiry(data['expiresIn']);
          final dynamic rawUser = data['user'];
          final AuthUser remoteUser = rawUser is Map<String, dynamic>
              ? AuthUser.fromJson(
                  rawUser,
                  fallbackEmail: saved.email,
                  fallbackName: saved.fullName,
                )
              : AuthUser(
                  id: saved.userId,
                  fullName: saved.fullName,
                  email: saved.email,
                );

          await storage.saveFullSession(
            PersistedAuthSession(
              token: newToken,
              refreshToken: newRefresh,
              accessTokenExpiresAt: expiresAt,
              userId: remoteUser.id,
              email: remoteUser.email,
              fullName: remoteUser.fullName,
              sessionId: sessionId,
            ),
          );
          dioClient.setAuthToken(newToken);
          return AuthSessionValidationResult(
            status: SessionValidationStatus.authenticated,
            user: remoteUser,
            token: newToken,
            hasSavedSession: true,
          );
        }
      }

      await storage.clearSession();
      dioClient.setAuthToken(null);
      return const AuthSessionValidationResult(
        status: SessionValidationStatus.expired,
        message: 'Session invalid. Please sign in again.',
      );
    } on DioException catch (error) {
      final int? status = error.response?.statusCode;
      if (status == 401 || status == 403) {
        await storage.clearSession();
        dioClient.setAuthToken(null);
        return AuthSessionValidationResult(
          status: SessionValidationStatus.expired,
          message: _extractDioError(
            error,
            'Your session expired. Please sign in again.',
          ),
        );
      }
      // Preserve saved refresh token on temporary network outages so returning online restores automatically.
      dioClient.setAuthToken(null);
      return AuthSessionValidationResult(
        status: SessionValidationStatus.networkUnavailable,
        message: _extractDioError(
          error,
          'Authentication verification unavailable',
        ),
        hasSavedSession: true,
      );
    } catch (_) {
      dioClient.setAuthToken(null);
      return const AuthSessionValidationResult(
        status: SessionValidationStatus.networkUnavailable,
        message: 'Unable to verify your session right now. Please retry.',
        hasSavedSession: true,
      );
    }
  }

  /// Validates any locally stored session against `/api/auth/me`, automatically
  /// refreshing via `/api/auth/refresh` if the access token is expired or rejected.
  /// Never deletes refresh credentials on transient network outages.
  Future<AuthSessionValidationResult> validateSavedSession() async {
    final PersistedAuthSession? saved = await storage.readFullSession();
    if (saved == null || (saved.token.isEmpty && saved.refreshToken.isEmpty)) {
      dioClient.setAuthToken(null);
      return const AuthSessionValidationResult(
        status: SessionValidationStatus.unauthenticated,
      );
    }

    final bool locallyExpiredOrMissing =
        saved.token.isEmpty ||
        (saved.accessTokenExpiresAt != null &&
            saved.accessTokenExpiresAt!.isBefore(
              DateTime.now().toUtc().add(const Duration(seconds: 30)),
            ));

    if (locallyExpiredOrMissing && saved.refreshToken.isNotEmpty) {
      return refreshSession();
    }

    dioClient.setAuthToken(saved.token);
    try {
      final Response<dynamic> response = await dioClient.client.get<dynamic>(
        ApiConfig.mePath,
      );
      final dynamic data = response.data;
      if (response.statusCode == 200 &&
          data is Map<String, dynamic> &&
          data['user'] is Map<String, dynamic>) {
        final Map<String, dynamic> userMap =
            data['user'] as Map<String, dynamic>;
        final AuthUser remoteUser = AuthUser.fromJson(
          userMap,
          fallbackEmail: saved.email,
          fallbackName: saved.fullName,
        );
        final String? sessionId =
            (userMap['sessionId'] as String?) ?? saved.sessionId;
        await storage.saveFullSession(
          PersistedAuthSession(
            token: saved.token,
            refreshToken: saved.refreshToken,
            accessTokenExpiresAt: saved.accessTokenExpiresAt,
            userId: remoteUser.id,
            email: remoteUser.email,
            fullName: remoteUser.fullName,
            sessionId: sessionId,
          ),
        );
        return AuthSessionValidationResult(
          status: SessionValidationStatus.authenticated,
          user: remoteUser,
          token: saved.token,
          hasSavedSession: true,
        );
      }

      if (saved.refreshToken.isNotEmpty) {
        return await refreshSession();
      }
      await storage.clearSession();
      dioClient.setAuthToken(null);
      return const AuthSessionValidationResult(
        status: SessionValidationStatus.expired,
        message: 'Session invalid. Please sign in again.',
      );
    } on DioException catch (error) {
      if (error.response?.statusCode == 401) {
        if (saved.refreshToken.isNotEmpty) {
          return refreshSession();
        }
        await storage.clearSession();
        dioClient.setAuthToken(null);
        return const AuthSessionValidationResult(
          status: SessionValidationStatus.expired,
          message: 'Your session expired. Please sign in again.',
        );
      }
      // Backend unavailable or timed out: preserve saved tokens for retry, do NOT treat as authed.
      dioClient.setAuthToken(null);
      return AuthSessionValidationResult(
        status: SessionValidationStatus.networkUnavailable,
        message: _extractDioError(
          error,
          'Authentication verification unavailable',
        ),
        hasSavedSession: true,
      );
    } catch (_) {
      dioClient.setAuthToken(null);
      return const AuthSessionValidationResult(
        status: SessionValidationStatus.networkUnavailable,
        message: 'Unable to verify your session right now. Please sign in.',
        hasSavedSession: true,
      );
    }
  }

  /// Revokes ONLY the current device session on the backend (best effort) and
  /// securely wipes stored authentication credentials locally.
  Future<void> logout() async {
    final PersistedAuthSession? saved = await storage.readFullSession();
    try {
      if (saved != null &&
          (saved.token.isNotEmpty || saved.refreshToken.isNotEmpty)) {
        if (saved.token.isNotEmpty) {
          dioClient.setAuthToken(saved.token);
        }
        await dioClient.client.post<dynamic>(
          ApiConfig.logoutPath,
          data: <String, dynamic>{
            if (saved.refreshToken.isNotEmpty)
              'refreshToken': saved.refreshToken,
          },
          options: Options(
            sendTimeout: const Duration(seconds: 3),
            receiveTimeout: const Duration(seconds: 3),
          ),
        );
      }
    } catch (_) {
      // Proceed with local session wipe even if offline during logout.
    } finally {
      dioClient.setAuthToken(null);
      await storage.clearSession();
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
          message:
              (data['message'] as String?) ??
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
  AuthSessionValidationResult? _lastValidationResult;
  int _sessionEpoch = 0;

  AuthSessionValidationResult? get lastValidationResult =>
      _lastValidationResult;
  bool get hasValidationInFlightOrDone =>
      _inFlightValidation != null || _lastValidationResult != null;

  @override
  AuthSession build() {
    ref.read(dioClientProvider).setTokenRefreshHandler(_handleDio401Refresh);
    Future<void>.microtask(restoreSession);
    return const AuthSession(isRestoring: true);
  }

  Future<String?> _handleDio401Refresh() async {
    final int epochAtStart = _sessionEpoch;
    final AuthSessionValidationResult result = await ref
        .read(authServiceProvider)
        .refreshSession();
    if (epochAtStart != _sessionEpoch) {
      return state.isAuthenticated ? state.token : null;
    }
    if (result.status == SessionValidationStatus.authenticated &&
        result.token != null &&
        result.token!.isNotEmpty) {
      final AuthUser? nextUser = result.user ?? state.user;
      if (nextUser != null) {
        state = AuthSession(
          user: nextUser,
          token: result.token,
          isRestoring: false,
        );
      }
      return result.token;
    }
    if (result.status == SessionValidationStatus.expired) {
      _sessionEpoch++;
      state = const AuthSession(isRestoring: false);
    }
    return null;
  }

  Future<void> restoreSession() async {
    await restoreAndValidateSession();
  }

  Future<AuthSessionValidationResult> restoreAndValidateSession({
    bool force = false,
  }) async {
    if (state.isAuthenticated && !state.isRestoring) {
      return AuthSessionValidationResult(
        status: SessionValidationStatus.authenticated,
        user: state.user,
        token: state.token,
        hasSavedSession: true,
      );
    }
    if (!force && _lastValidationResult != null) {
      return _lastValidationResult!;
    }
    if (force) {
      _lastValidationResult = null;
    }
    _inFlightValidation ??= _performValidation();
    try {
      return await _inFlightValidation!;
    } finally {
      _inFlightValidation = null;
    }
  }

  Future<AuthSessionValidationResult> _performValidation() async {
    final int epochAtStart = _sessionEpoch;
    if (state.isAuthenticated && !state.isRestoring) {
      return AuthSessionValidationResult(
        status: SessionValidationStatus.authenticated,
        user: state.user,
        token: state.token,
        hasSavedSession: true,
      );
    }

    final AuthSessionValidationResult result = await ref
        .read(authServiceProvider)
        .validateSavedSession();

    // If user signed in or signed out while background validation was in flight,
    // never overwrite the newer session state.
    if (epochAtStart != _sessionEpoch) {
      if (state.isAuthenticated) {
        return AuthSessionValidationResult(
          status: SessionValidationStatus.authenticated,
          user: state.user,
          token: state.token,
          hasSavedSession: true,
        );
      }
      return const AuthSessionValidationResult(
        status: SessionValidationStatus.unauthenticated,
      );
    }

    if (result.status == SessionValidationStatus.authenticated &&
        result.user != null &&
        result.token != null) {
      _lastValidationResult = result;
      state = AuthSession(
        token: result.token,
        user: result.user,
        isRestoring: false,
      );
      return result;
    }

    // Never trust a local token if remote backend verification did not succeed.
    _lastValidationResult = result;
    state = const AuthSession(isRestoring: false);
    return result;
  }

  void setSession({required AuthUser user, required String token}) {
    _sessionEpoch++;
    _lastValidationResult = AuthSessionValidationResult(
      status: SessionValidationStatus.authenticated,
      user: user,
      token: token,
      hasSavedSession: true,
    );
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
    final SecureStorageService storage = ref.read(secureStorageProvider);
    final PersistedAuthSession? saved = await storage.readFullSession();
    await storage.saveFullSession(
      PersistedAuthSession(
        token: token,
        refreshToken: saved?.refreshToken ?? '',
        accessTokenExpiresAt: saved?.accessTokenExpiresAt,
        userId: updated.id,
        email: updated.email,
        fullName: updated.fullName,
        sessionId: saved?.sessionId,
      ),
    );
  }

  Future<void> signOut() async {
    _sessionEpoch++;
    _lastValidationResult = const AuthSessionValidationResult(
      status: SessionValidationStatus.unauthenticated,
    );
    state = const AuthSession(isRestoring: false);
    await ref.read(authServiceProvider).logout();
  }
}

final authSessionProvider = NotifierProvider<AuthSessionNotifier, AuthSession>(
  AuthSessionNotifier.new,
);
