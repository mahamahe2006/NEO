import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'api_config.dart';

/// Configured Dio HTTP client for communicating with the PHP backend.
/// On Android (without an explicit `NEO_API_BASE_URL`), automatically discovers
/// the fastest reachable local endpoint (`127.0.0.1` via ADB reverse, LAN IP,
/// or `10.0.2.2` Emulator alias) so physical phones do not time out.
class DioClient {
  DioClient({Dio? dio})
      : _dio = dio ??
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
    if (dio == null &&
        !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.android &&
        !ApiConfig.hasEnvOverride) {
      _attachAndroidAutoDiscovery();
    }
  }

  final Dio _dio;
  String? _resolvedAndroidUrl;
  Future<String?>? _resolvingFuture;

  Dio get client => _dio;

  void setAuthToken(String? token) {
    if (token == null || token.isEmpty) {
      _dio.options.headers.remove('Authorization');
    } else {
      _dio.options.headers['Authorization'] = 'Bearer $token';
    }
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
                final Response<dynamic> retryResponse = await _dio.fetch<dynamic>(req);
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

  Future<String?> _probeAndroidCandidates() async {
    final Completer<String?> winner = Completer<String?>();
    int remaining = ApiConfig.androidCandidates.length;

    for (final String candidate in ApiConfig.androidCandidates) {
      unawaited(
        _isCandidateHealthy(candidate).then((bool ok) {
          if (ok && !winner.isCompleted) {
            _resolvedAndroidUrl = candidate;
            _dio.options.baseUrl = candidate;
            ApiConfig.setRuntimeBaseUrl(candidate);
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

  Future<bool> _isCandidateHealthy(String baseUrl) async {
    final Dio probe = Dio(
      BaseOptions(
        baseUrl: baseUrl,
        connectTimeout: const Duration(milliseconds: 3000),
        receiveTimeout: const Duration(milliseconds: 3000),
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
