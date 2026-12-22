import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:neo_ai/app.dart';
import 'package:neo_ai/features/authentication/presentation/login_screen.dart';
import 'package:neo_ai/features/chat/presentation/chat_screen.dart';
import 'package:neo_ai/features/splash/presentation/launch_reveal_screen.dart';
import 'package:neo_ai/features/splash/presentation/splash_amber_screen.dart';
import 'package:neo_ai/features/splash/presentation/welcome_dark_screen.dart';
import 'package:neo_ai/features/splash/widgets/liquid_orb_cta.dart';
import 'package:neo_ai/services/api/api_config.dart';
import 'package:neo_ai/services/api/dio_client.dart';
import 'package:neo_ai/services/authentication/auth_service.dart';
import 'package:neo_ai/services/authentication/secure_storage_service.dart';
import 'package:neo_ai/services/startup/startup_state_service.dart';

class _InMemorySecureStorage extends SecureStorageService {
  PersistedAuthSession? _full;
  String _deviceId = 'test-device-1';
  bool simulatedCorruption = false;

  @override
  Future<String> getOrCreateDeviceId() async => _deviceId;

  void setDeviceId(String id) {
    _deviceId = id;
  }

  @override
  Future<void> saveFullSession(PersistedAuthSession session) async {
    _full = session;
  }

  @override
  Future<PersistedAuthSession?> readFullSession() async =>
      simulatedCorruption ? null : _full;

  @override
  Future<void> saveSession({
    required String token,
    required String email,
    String fullName = '',
  }) async {
    _full = PersistedAuthSession(
      token: token,
      refreshToken: _full?.refreshToken ?? '',
      accessTokenExpiresAt: _full?.accessTokenExpiresAt,
      userId: _full?.userId ?? 1,
      email: email,
      fullName: fullName,
      sessionId: _full?.sessionId,
    );
  }

  @override
  Future<({String email, String fullName, String token})?> readSession() async {
    if (simulatedCorruption || _full == null || _full!.token.isEmpty) {
      return null;
    }
    return (token: _full!.token, email: _full!.email, fullName: _full!.fullName);
  }

  @override
  Future<String?> readToken() async => simulatedCorruption ? null : _full?.token;

  @override
  Future<void> clearSession() async {
    _full = null;
  }
}

typedef _HttpHandler = Future<({int status, Map<String, dynamic> body})> Function(
  RequestOptions options,
);

class _FakeHttpAdapter implements HttpClientAdapter {
  _FakeHttpAdapter(this.handler);

  final _HttpHandler handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final ({int status, Map<String, dynamic> body}) res = await handler(options);
    return ResponseBody.fromString(
      jsonEncode(res.body),
      res.status,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('Persistent AuthService + DioClient 401 Refresh & Device Isolation', () {
    test('Expired local access token auto-refreshes via /api/auth/refresh and survives restart', () async {
      final _InMemorySecureStorage storage = _InMemorySecureStorage();
      await storage.saveFullSession(
        PersistedAuthSession(
          token: 'expired-access-jwt',
          refreshToken: 'valid-refresh-token-1',
          accessTokenExpiresAt: DateTime.now().toUtc().subtract(
                const Duration(minutes: 5),
              ),
          userId: 7,
          email: 'maya@neo.ai',
          fullName: 'Maya Patel',
          sessionId: 'sid-1',
        ),
      );

      int refreshCalls = 0;
      final Dio dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:5000'));
      dio.httpClientAdapter = _FakeHttpAdapter((RequestOptions req) async {
        if (req.path == ApiConfig.refreshPath) {
          refreshCalls++;
          final Map<String, dynamic> body =
              req.data is Map<String, dynamic> ? req.data as Map<String, dynamic> : <String, dynamic>{};
          expect(body['refreshToken'], 'valid-refresh-token-1');
          expect(body['deviceId'], 'test-device-1');
          return (
            status: 200,
            body: <String, dynamic>{
              'success': true,
              'token': 'fresh-access-jwt-2',
              'accessToken': 'fresh-access-jwt-2',
              'refreshToken': 'valid-refresh-token-2',
              'expiresIn': 900,
              'sessionId': 'sid-1',
              'user': <String, dynamic>{
                'id': 7,
                'fullName': 'Maya Patel',
                'email': 'maya@neo.ai',
              },
            },
          );
        }
        fail('Unexpected path ${req.path} when access token is already expired locally');
      });

      final DioClient client = DioClient(dio: dio, storage: null);
      final AuthService auth = AuthService(dioClient: client, storage: storage);

      final AuthSessionValidationResult result =
          await auth.validateSavedSession();

      expect(result.status, SessionValidationStatus.authenticated);
      expect(result.token, 'fresh-access-jwt-2');
      expect(result.user?.email, 'maya@neo.ai');
      expect(refreshCalls, 1);

      final PersistedAuthSession? savedAfter = await storage.readFullSession();
      expect(savedAfter?.token, 'fresh-access-jwt-2');
      expect(savedAfter?.refreshToken, 'valid-refresh-token-2');
    });

    test('Concurrent 401 API responses trigger only ONE single-flight refresh and retry transparently', () async {
      final _InMemorySecureStorage storage = _InMemorySecureStorage();
      await storage.saveFullSession(
        PersistedAuthSession(
          token: 'stale-access-jwt',
          refreshToken: 'refresh-tok-a',
          accessTokenExpiresAt: DateTime.now().toUtc().add(
                const Duration(minutes: 10),
              ),
          userId: 12,
          email: 'arjun@neo.ai',
          fullName: 'Arjun',
        ),
      );

      int refreshCalls = 0;
      final Dio dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:5000'));
      dio.httpClientAdapter = _FakeHttpAdapter((RequestOptions req) async {
        if (req.path == ApiConfig.refreshPath) {
          refreshCalls++;
          await Future<void>.delayed(const Duration(milliseconds: 25));
          return (
            status: 200,
            body: <String, dynamic>{
              'success': true,
              'token': 'rotated-access-jwt',
              'refreshToken': 'refresh-tok-b',
              'expiresIn': 900,
              'user': <String, dynamic>{
                'id': 12,
                'fullName': 'Arjun',
                'email': 'arjun@neo.ai',
              },
            },
          );
        }
        if (req.path == ApiConfig.conversationsPath) {
          final String authHeader =
              (req.headers['Authorization'] ?? '').toString();
          if (authHeader == 'Bearer stale-access-jwt') {
            return (
              status: 401,
              body: <String, dynamic>{'error': 'Token expired'},
            );
          }
          if (authHeader == 'Bearer rotated-access-jwt') {
            return (
              status: 200,
              body: <String, dynamic>{
                'success': true,
                'conversations': <dynamic>[],
              },
            );
          }
        }
        return (status: 404, body: <String, dynamic>{});
      });

      final DioClient client = DioClient(dio: dio, storage: null);
      final AuthService auth = AuthService(dioClient: client, storage: storage);
      client.setAuthToken('stale-access-jwt');
      client.setTokenRefreshHandler(() async {
        final AuthSessionValidationResult r = await auth.refreshSession();
        return r.status == SessionValidationStatus.authenticated
            ? r.token
            : null;
      });

      final List<Response<dynamic>> responses = await Future.wait(
        <Future<Response<dynamic>>>[
          client.client.get<dynamic>(ApiConfig.conversationsPath),
          client.client.get<dynamic>(ApiConfig.conversationsPath),
          client.client.get<dynamic>(ApiConfig.conversationsPath),
        ],
      );

      expect(refreshCalls, 1);
      for (final Response<dynamic> r in responses) {
        expect(r.statusCode, 200);
      }
    });

    test('Transient network error preserves saved refresh token so recovery succeeds once online', () async {
      final _InMemorySecureStorage storage = _InMemorySecureStorage();
      await storage.saveFullSession(
        PersistedAuthSession(
          token: 'cached-jwt',
          refreshToken: 'persistent-refresh',
          accessTokenExpiresAt: DateTime.now().toUtc().add(
                const Duration(minutes: 5),
              ),
          userId: 5,
          email: 'offline@neo.ai',
          fullName: 'Offline Test',
        ),
      );

      bool serverOnline = false;
      final Dio dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:5000'));
      dio.httpClientAdapter = _FakeHttpAdapter((RequestOptions req) async {
        if (!serverOnline) {
          throw DioException.connectionError(
            requestOptions: req,
            reason: 'No internet',
          );
        }
        return (
          status: 200,
          body: <String, dynamic>{
            'success': true,
            'user': <String, dynamic>{
              'id': 5,
              'fullName': 'Offline Test',
              'email': 'offline@neo.ai',
            },
          },
        );
      });

      final DioClient client = DioClient(dio: dio, storage: null);
      final AuthService auth = AuthService(dioClient: client, storage: storage);

      final AuthSessionValidationResult offlineResult =
          await auth.validateSavedSession();
      expect(offlineResult.status, SessionValidationStatus.networkUnavailable);
      expect(offlineResult.hasSavedSession, isTrue);
      // Credentials MUST still be preserved in secure storage!
      expect((await storage.readFullSession())?.refreshToken, 'persistent-refresh');

      // Connectivity restores -> retry validates without forcing re-login
      serverOnline = true;
      final AuthSessionValidationResult onlineResult =
          await auth.validateSavedSession();
      expect(onlineResult.status, SessionValidationStatus.authenticated);
      expect(onlineResult.user?.email, 'offline@neo.ai');
    });

    test('Revoked refresh token (401) wipes credentials securely and rejects authentication', () async {
      final _InMemorySecureStorage storage = _InMemorySecureStorage();
      await storage.saveFullSession(
        const PersistedAuthSession(
          token: '',
          refreshToken: 'revoked-refresh-token',
          userId: 5,
          email: 'revoked@neo.ai',
          fullName: 'Revoked User',
        ),
      );

      final Dio dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:5000'));
      dio.httpClientAdapter = _FakeHttpAdapter((RequestOptions req) async {
        return (
          status: 401,
          body: <String, dynamic>{'error': 'Session has been signed out.'},
        );
      });

      final DioClient client = DioClient(dio: dio, storage: null);
      final AuthService auth = AuthService(dioClient: client, storage: storage);

      final AuthSessionValidationResult result =
          await auth.validateSavedSession();
      expect(result.status, SessionValidationStatus.expired);
      expect(await storage.readFullSession(), isNull);
    });
  });

  group('Splash Slow Cold-Start Restoration, Offline Retry & Explicit Logout Flow', () {
    Widget buildApp({
      required StartupPreferencesStore prefs,
      required SecureStorageService storage,
      required AuthService authService,
    }) {
      return ProviderScope(
        overrides: [
          startupPreferencesStoreProvider.overrideWithValue(prefs),
          secureStorageProvider.overrideWithValue(storage),
          authServiceProvider.overrideWithValue(authService),
        ],
        child: const NeoAiApp(),
      );
    }

    testWidgets(
      'Slow backend (>2.2s cold DB connect) + multi-day expired JWT always show LaunchReveal -> SplashAmberScreen -> orb tap -> ChatScreen',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(420, 884);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final InMemoryStartupPreferencesStore prefs =
            InMemoryStartupPreferencesStore();
        await prefs.write(StartupStateNotifier.onboardingCompletedKey, 'true');

        final _InMemorySecureStorage storage = _InMemorySecureStorage();
        await storage.saveFullSession(
          PersistedAuthSession(
            token: 'expired-jwt-from-last-week',
            refreshToken: 'valid-30day-refresh-token',
            // Expired 7 days ago -> simulates reopening days later
            accessTokenExpiresAt: DateTime.now().toUtc().subtract(
                  const Duration(days: 7),
                ),
            userId: 9,
            email: 'slow@neo.ai',
            fullName: 'Slow Cold Start',
          ),
        );

        bool refreshCalled = false;
        final Dio dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:5000'));
        dio.httpClientAdapter = _FakeHttpAdapter((RequestOptions req) async {
          await Future<void>.delayed(const Duration(milliseconds: 2400));
          if (req.path == ApiConfig.refreshPath) {
            refreshCalled = true;
            return (
              status: 200,
              body: <String, dynamic>{
                'success': true,
                'accessToken': 'fresh-jwt-after-7-days',
                'refreshToken': 'rotated-30day-refresh-token',
                'expiresIn': 900,
                'user': <String, dynamic>{
                  'id': 9,
                  'fullName': 'Slow Cold Start',
                  'email': 'slow@neo.ai',
                },
              },
            );
          }
          return (
            status: 401,
            body: <String, dynamic>{'error': 'Access token expired'},
          );
        });
        final AuthService auth = AuthService(
          dioClient: DioClient(dio: dio, storage: null),
          storage: storage,
        );

        await tester.pumpWidget(
          buildApp(prefs: prefs, storage: storage, authService: auth),
        );
        expect(find.byType(LaunchRevealScreen), findsOneWidget);

        // At 2.05s + fade, LaunchReveal ALWAYS opens SplashAmberScreen (never blocks or skips Splash)
        await tester.pump(const Duration(milliseconds: 2050));
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.byType(SplashAmberScreen), findsOneWidget);
        expect(find.byType(WelcomeDarkScreen), findsNothing);

        // Tap orb -> Splash completes cold multi-day refresh (<10s) and opens ChatScreen
        await tester.tap(find.byType(LiquidOrbCta));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 860));
        await tester.pump(const Duration(milliseconds: 960));
        await tester.pump(const Duration(milliseconds: 350));

        expect(refreshCalled, isTrue);
        expect(
          (await storage.readFullSession())?.refreshToken,
          'rotated-30day-refresh-token',
        );
        expect(find.byType(ChatScreen), findsOneWidget);
        expect(find.byType(WelcomeDarkScreen), findsNothing);
        expect(find.byType(LoginScreen), findsNothing);
      },
    );

    testWidgets(
      'Offline Welcome banner offers Retry and enters ChatScreen when connectivity returns; explicit Logout revokes and clears',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(420, 884);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final InMemoryStartupPreferencesStore prefs =
            InMemoryStartupPreferencesStore();
        await prefs.write(StartupStateNotifier.onboardingCompletedKey, 'true');

        final _InMemorySecureStorage storage = _InMemorySecureStorage();
        await storage.saveFullSession(
          PersistedAuthSession(
            token: 'jwt-offline',
            refreshToken: 'refresh-offline',
            accessTokenExpiresAt: DateTime.now().toUtc().add(
                  const Duration(minutes: 10),
                ),
            userId: 3,
            email: 'retry@neo.ai',
            fullName: 'Retry User',
          ),
        );

        bool online = false;
        bool logoutEndpointCalled = false;
        final Dio dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:5000'));
        dio.httpClientAdapter = _FakeHttpAdapter((RequestOptions req) async {
          if (req.path == ApiConfig.logoutPath) {
            logoutEndpointCalled = true;
            return (status: 200, body: <String, dynamic>{'success': true});
          }
          if (!online) {
            throw DioException.connectionError(
              requestOptions: req,
              reason: 'Offline',
            );
          }
          return (
            status: 200,
            body: <String, dynamic>{
              'success': true,
              'user': <String, dynamic>{
                'id': 3,
                'fullName': 'Retry User',
                'email': 'retry@neo.ai',
              },
            },
          );
        });

        final AuthService auth = AuthService(
          dioClient: DioClient(dio: dio, storage: null),
          storage: storage,
        );

        await tester.pumpWidget(
          buildApp(prefs: prefs, storage: storage, authService: auth),
        );
        await tester.pump(const Duration(milliseconds: 2100));
        await tester.pump(const Duration(milliseconds: 450));
        expect(find.byType(SplashAmberScreen), findsOneWidget);
        await tester.tap(find.byType(LiquidOrbCta));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 860));
        await tester.pump(const Duration(milliseconds: 960));
        await tester.pump(const Duration(milliseconds: 350));

        expect(find.byType(WelcomeDarkScreen), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);

        // Connectivity comes back -> tap Retry -> enters ChatScreen directly
        online = true;
        await tester.ensureVisible(find.text('Retry'));
        await tester.tap(find.text('Retry'));
        for (int i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 150));
        }
        expect(find.byType(ChatScreen), findsOneWidget);

        // Explicit Sign Out -> calls backend /api/auth/logout, clears storage, navigates to Login
        await tester.tap(find.byTooltip('Open sidebar'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Sign Out'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));

        expect(logoutEndpointCalled, isTrue);
        expect(await storage.readFullSession(), isNull);
        expect(find.byType(LoginScreen), findsOneWidget);
      },
    );
  });
}
