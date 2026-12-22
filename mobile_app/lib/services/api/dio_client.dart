import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'api_config.dart';
import 'lan_discovery_stub.dart'
    if (dart.library.io) 'lan_discovery_io.dart';

/// Configured Dio HTTP client for communicating with the PHP backend.
/// On Android (without an explicit `NEO_API_BASE_URL`), automatically discovers
/// the fastest reachable endpoint: cached server URL, `127.0.0.1` (ADB reverse),
/// known laptop LAN IPs, `10.0.2.2` (Emulator), or dynamic `/24` Wi-Fi subnet
/// scan on port 5000 so physical phones work without hardcoded IPs.
class DioClient {
  DioClient({Dio? dio, FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage(),
        _dio = dio ??
            Dio(
              BaseOptions(
                baseUrl: ApiConfig.baseUrl,
                connectTimeout: ApiConfig.connectTimeout,
                receiveTimeout: ApiConfig.requestTimeout,
                headers: const <String, String>{
                  'Content-Type': 'application/json',
                  'Accept': 'application/json',
                },
              ),
            ) {
    final bool isAutomatedTest = WidgetsBinding.instance.runtimeType
        .toString()
        .contains('TestWidgetsFlutterBinding');
    if (dio == null &&
        !isAutomatedTest &&
        !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.android &&
        !ApiConfig.hasEnvOverride) {
      _attachAndroidAutoDiscovery();
    }
    _attachTokenRefreshInterceptor();
  }

  static const String _savedBackendUrlKey = 'neo_backend_base_url';

  final Dio _dio;
  final FlutterSecureStorage _storage;
  String? _resolvedAndroidUrl;
  Future<String?>? _resolvingFuture;
  Future<String?> Function()? _tokenRefreshHandler;

  Dio get client => _dio;

  /// Registers a single-flight access-token refresh callback invoked automatically
  /// when any authenticated endpoint rejects an expired token with HTTP 401.
  void setTokenRefreshHandler(Future<String?> Function()? handler) {
    _tokenRefreshHandler = handler;
  }

  void setAuthToken(String? token) {
    if (token == null || token.isEmpty) {
      _dio.options.headers.remove('Authorization');
    } else {
      _dio.options.headers['Authorization'] = 'Bearer $token';
    }
  }

  bool _isAuthBypassPath(String path) {
    return path == ApiConfig.loginPath ||
        path == ApiConfig.signupPath ||
        path == ApiConfig.refreshPath ||
        path == ApiConfig.logoutPath ||
        path == ApiConfig.forgotPasswordPath;
  }

  void _attachTokenRefreshInterceptor() {
    _dio.interceptors.add(
      InterceptorsWrapper(
        onError: (
          DioException err,
          ErrorInterceptorHandler handler,
        ) async {
          final int? statusCode = err.response?.statusCode;
          final RequestOptions req = err.requestOptions;
          final bool alreadyRetried = req.extra['_neoRetriedAuth'] == true;
          final String authHeader =
              (req.headers['Authorization'] ?? '').toString();

          if (statusCode == 401 &&
              !alreadyRetried &&
              authHeader.startsWith('Bearer ') &&
              !_isAuthBypassPath(req.path) &&
              _tokenRefreshHandler != null) {
            try {
              final String? refreshedToken = await _tokenRefreshHandler!.call();
              if (refreshedToken != null && refreshedToken.isNotEmpty) {
                req.extra['_neoRetriedAuth'] = true;
                req.headers['Authorization'] = 'Bearer $refreshedToken';
                final Response<dynamic> retryResponse =
                    await _dio.fetch<dynamic>(req);
                handler.resolve(retryResponse);
                return;
              }
            } catch (_) {
              // Fall through to normal error handling if refresh fails.
            }
          }
          handler.next(err);
        },
      ),
    );
  }

  /// Validates and persists a custom backend URL (e.g., `http://192.168.1.10:5000`)
  /// across Android restarts.
  Future<bool> setCustomBaseUrl(String rawUrl) async {
    final String clean = rawUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (clean.isEmpty ||
        (!clean.startsWith('http://') && !clean.startsWith('https://'))) {
      return false;
    }
    final bool ok = await _isCandidateHealthy(clean);
    if (!ok) {
      return false;
    }
    _resolvedAndroidUrl = clean;
    _dio.options.baseUrl = clean;
    ApiConfig.setRuntimeBaseUrl(clean);
    await _savePersistedBaseUrl(clean);
    return true;
  }

  Future<String?> _readPersistedBaseUrl() async {
    try {
      final String? val = await _storage
          .read(key: _savedBackendUrlKey)
          .timeout(const Duration(seconds: 2));
      return (val != null && val.trim().isNotEmpty) ? val.trim() : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _savePersistedBaseUrl(String url) async {
    try {
      await _storage
          .write(key: _savedBackendUrlKey, value: url)
          .timeout(const Duration(seconds: 2));
    } catch (_) {}
  }

  void _attachAndroidAutoDiscovery() {
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (
          RequestOptions options,
          RequestInterceptorHandler handler,
        ) async {
          final String? resolved = await _ensureAndroidBaseUrl();
          if (resolved != null) {
            options.baseUrl = resolved;
          }
          handler.next(options);
        },
        onError: (
          DioException err,
          ErrorInterceptorHandler handler,
        ) async {
          final bool isNetworkFailure =
              err.type == DioExceptionType.connectionTimeout ||
                  err.type == DioExceptionType.connectionError;
          final bool alreadyRetried =
              err.requestOptions.extra['_neoRetriedDiscovery'] == true;

          if (isNetworkFailure && !alreadyRetried) {
            _resolvedAndroidUrl = null;
            final String? redetected = await _ensureAndroidBaseUrl();
            if (redetected != null) {
              try {
                final RequestOptions req = err.requestOptions;
                req.baseUrl = redetected;
                req.extra['_neoRetriedDiscovery'] = true;
                final Response<dynamic> retryResponse =
                    await _dio.fetch<dynamic>(req);
                handler.resolve(retryResponse);
                return;
              } catch (_) {
                // Fall through to original error if retry also fails.
              }
            }
          }
          handler.next(err);
        },
      ),
    );
  }

  Future<String?> _ensureAndroidBaseUrl() {
    if (_resolvedAndroidUrl != null) {
      return Future<String?>.value(_resolvedAndroidUrl);
    }
    return _resolvingFuture ??= _probeAndroidCandidates().whenComplete(() {
      _resolvingFuture = null;
    });
  }

  Future<String?> _probeFirstHealthy(List<String> candidates) async {
    if (candidates.isEmpty) {
      return null;
    }
    final Completer<String?> winner = Completer<String?>();
    int remaining = candidates.length;

    for (final String candidate in candidates) {
      unawaited(
        _isCandidateHealthy(candidate).then((bool ok) {
          if (ok && !winner.isCompleted) {
            winner.complete(candidate);
            return;
          }
          remaining--;
          if (remaining <= 0 && !winner.isCompleted) {
            winner.complete(null);
          }
        }),
      );
    }

    return winner.future;
  }

  Future<String?> _probeAndroidCandidates() async {
    final String? savedUrl = await _readPersistedBaseUrl();
    final List<String> fastCandidates = <String>{
      ?savedUrl,
      ...ApiConfig.androidCandidates,
    }.toList();

    // Race savedUrl + fast local/LAN candidates concurrently so a stale IP never
    // stalls startup before 127.0.0.1 (adb reverse) or the active LAN IP wins.
    String? matched = await _probeFirstHealthy(fastCandidates);

    // If hardcoded candidates missed (e.g. laptop DHCP IP changed on hotspot/Wi-Fi),
    // dynamically scan the active local /24 subnet on port 5000.
    if (matched == null) {
      final List<String> lanHosts = await discoverLocalLanPortCandidates(
        port: 5000,
      );
      final List<String> newCandidates = lanHosts
          .where((String url) => url != savedUrl && !fastCandidates.contains(url))
          .toList();
      matched = await _probeFirstHealthy(newCandidates);
    }

    if (matched != null) {
      _resolvedAndroidUrl = matched;
      _dio.options.baseUrl = matched;
      ApiConfig.setRuntimeBaseUrl(matched);
      if (matched != savedUrl) {
        unawaited(_savePersistedBaseUrl(matched));
      }
    }
    return matched;
  }

  Future<bool> _isCandidateHealthy(
    String baseUrl, {
    Duration timeout = const Duration(milliseconds: 900),
  }) async {
    final Dio probe = Dio(
      BaseOptions(
        baseUrl: baseUrl,
        connectTimeout: timeout,
        receiveTimeout: timeout,
      ),
    );
    try {
      // Probe root `/` first so remote MySQL latency never rejects a reachable PHP server.
      final Response<dynamic> res = await probe.get<dynamic>('/');
      return res.statusCode == 200;
    } catch (_) {
      return false;
    } finally {
      probe.close(force: true);
    }
  }
}

final dioClientProvider = Provider<DioClient>((Ref ref) => DioClient());
