import 'package:flutter/material.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:permission_handler/permission_handler.dart';

import 'package:neo_ai/app.dart';
import 'package:neo_ai/features/authentication/presentation/login_screen.dart';
import 'package:neo_ai/features/chat/presentation/chat_screen.dart';
import 'package:neo_ai/features/chat/widgets/chat_sidebar.dart';
import 'package:neo_ai/features/splash/presentation/launch_reveal_screen.dart';
import 'package:neo_ai/features/splash/presentation/splash_amber_screen.dart';
import 'package:neo_ai/features/splash/presentation/welcome_dark_screen.dart';
import 'package:neo_ai/features/splash/widgets/liquid_orb_cta.dart';
import 'package:neo_ai/features/voice_assistant/presentation/voice_orb_screen.dart';
import 'package:neo_ai/services/api/chat_api_service.dart';
import 'package:neo_ai/services/api/dio_client.dart';
import 'package:neo_ai/services/authentication/auth_service.dart';
import 'package:neo_ai/services/authentication/secure_storage_service.dart';
import 'package:neo_ai/services/automation/automation_service.dart';
import 'package:neo_ai/services/automation/phone_automation_service.dart';
import 'package:neo_ai/services/neo_action_handler.dart';
import 'package:neo_ai/services/neo_permission_manager.dart';
import 'package:neo_ai/services/startup/startup_state_service.dart';
import 'package:neo_ai/services/voice/voice_service.dart';

class _TestSecureStorageService extends SecureStorageService {
  String? _token;
  String? _email;
  String? _name;

  @override
  Future<void> saveSession({
    required String token,
    required String email,
    String fullName = '',
  }) async {
    _token = token;
    _email = email;
    _name = fullName;
  }

  @override
  Future<String?> readToken() async => _token;

  @override
  Future<({String email, String fullName, String token})?> readSession() async {
    if (_token == null || _token!.isEmpty) {
      return null;
    }
    return (
      token: _token!,
      email: _email ?? '',
      fullName: _name ?? '',
    );
  }

  @override
  Future<void> clearSession() async {
    _token = null;
    _email = null;
    _name = null;
  }
}

class _TestAuthService extends AuthService {
  _TestAuthService({
    required this.testStorage,
    this.simulatedValidationStatus,
    this.simulatedValidationMessage,
  }) : super(dioClient: DioClient(), storage: testStorage);

  final _TestSecureStorageService testStorage;
  SessionValidationStatus? simulatedValidationStatus;
  String? simulatedValidationMessage;

  final Map<String, ({String name, String password})> accounts =
      <String, ({String name, String password})>{};

  @override
  Future<AuthApiResult> signup({
    required String fullName,
    required String email,
    required String password,
  }) async {
    final String key = email.toLowerCase();
    accounts[key] = (name: fullName, password: password);
    final String token = 'valid-token-$key';
    await testStorage.saveSession(
      token: token,
      email: key,
      fullName: fullName,
    );
    return AuthApiResult(
      success: true,
      message: 'Account created.',
      token: token,
      user: AuthUser(id: 1, fullName: fullName, email: key),
    );
  }

  @override
  Future<AuthApiResult> login({
    required String email,
    required String password,
  }) async {
    final String key = email.toLowerCase();
    final ({String name, String password})? account = accounts[key];
    if (account == null || account.password != password) {
      return const AuthApiResult(
        success: false,
        message: 'Invalid email or password.',
      );
    }
    final String token = 'valid-token-$key';
    await testStorage.saveSession(
      token: token,
      email: key,
      fullName: account.name,
    );
    return AuthApiResult(
      success: true,
      message: 'Signed in.',
      token: token,
      user: AuthUser(id: 1, fullName: account.name, email: key),
    );
  }

  @override
  Future<AuthSessionValidationResult> validateSavedSession() async {
    final ({String email, String fullName, String token})? saved =
        await testStorage.readSession();
    if (saved == null) {
      return const AuthSessionValidationResult(
        status: SessionValidationStatus.unauthenticated,
      );
    }

    final SessionValidationStatus override =
        simulatedValidationStatus ?? SessionValidationStatus.authenticated;

    switch (override) {
      case SessionValidationStatus.authenticated:
        return AuthSessionValidationResult(
          status: SessionValidationStatus.authenticated,
          token: saved.token,
          user: AuthUser(
            id: 1,
            fullName: saved.fullName,
            email: saved.email,
          ),
        );
      case SessionValidationStatus.expired:
        await testStorage.clearSession();
        return AuthSessionValidationResult(
          status: SessionValidationStatus.expired,
          message:
              simulatedValidationMessage ??
              'Your session expired. Please sign in again.',
        );
      case SessionValidationStatus.networkUnavailable:
        return AuthSessionValidationResult(
          status: SessionValidationStatus.networkUnavailable,
          message:
              simulatedValidationMessage ??
              'Cannot connect to PHP backend. Please sign in.',
        );
      case SessionValidationStatus.unauthenticated:
        return const AuthSessionValidationResult(
          status: SessionValidationStatus.unauthenticated,
        );
    }
  }
}

class _GuestTestChatApiService extends ChatApiService {
  _GuestTestChatApiService() : super(DioClient());

  bool returnCallAction = false;
  int agentCalls = 0;

  @override
  Future<ChatApiResponse> sendAgentTurn(
    String prompt, {
    List<Map<String, String>> history = const <Map<String, String>>[],
    String language = 'en-IN',
    String source = 'voice',
    String? model,
  }) async {
    agentCalls++;
    if (returnCallAction) {
      return ChatApiResponse(
        success: true,
        message: 'Calling Maha now.',
        action: AgentActionModel(
          name: 'call',
          title: 'Call Maha',
          subtitle: 'Phone call',
          requiresApproval: false,
          approvalStatus: 'approved',
          executionStatus: 'queued',
          payload: <String, dynamic>{'contact': 'Maha'},
        ),
      );
    }
    return const ChatApiResponse(
      success: true,
      message: 'Photosynthesis converts sunlight into energy.',
    );
  }
}

class _QuietVoiceService extends VoiceService {
  _QuietVoiceService() : super(PhoneAutomationService());

  final List<String> spoken = <String>[];

  @override
  Future<void> playReplyAudio(
    String text, {
    String? audioBase64,
    String languageCode = 'en-IN',
    VoidCallback? onCompleted,
  }) async {
    spoken.add(text);
    onCompleted?.call();
  }

  @override
  Future<void> stopListening() async {}

  @override
  Future<void> stopSpeaking() async {}
}

class _ContactTracker {
  bool queried = false;
}

class _NoOpActionHandler extends NeoActionHandler {
  factory _NoOpActionHandler() {
    final _ContactTracker tracker = _ContactTracker();
    return _NoOpActionHandler._(tracker);
  }

  _NoOpActionHandler._(this._tracker)
      : super(
          NeoPermissionManager(
            requestBatch: (List<Permission> perms) async =>
                <Permission, PermissionStatus>{},
          ),
          overrideAndroidPlatform: true,
          contactsLoader: () async {
            _tracker.queried = true;
            return const <Contact>[];
          },
        );

  final _ContactTracker _tracker;
  bool get contactsQueried => _tracker.queried;
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  Widget buildApp({
    required InMemoryStartupPreferencesStore prefsStore,
    required _TestSecureStorageService storage,
    required _TestAuthService authService,
    ChatApiService? chatApiService,
    NeoActionHandler? actionHandler,
    VoiceService? voiceService,
  }) {
    return ProviderScope(
      key: UniqueKey(),
      overrides: [
        startupPreferencesStoreProvider.overrideWithValue(prefsStore),
        secureStorageProvider.overrideWithValue(storage),
        authServiceProvider.overrideWithValue(authService),
        if (chatApiService != null)
          chatApiServiceProvider.overrideWithValue(chatApiService),
        if (actionHandler != null)
          neoActionHandlerProvider.overrideWithValue(actionHandler),
        if (voiceService != null)
          voiceServiceProvider.overrideWithValue(voiceService),
      ],
      child: const NeoAiApp(),
    );
  }

  testWidgets(
    'First install runs 2s Splash -> automatically opens Welcome without Morph or tap; Guest relaunch preserves Splash -> Welcome',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(420, 884);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final InMemoryStartupPreferencesStore prefs =
          InMemoryStartupPreferencesStore();
      final _TestSecureStorageService storage = _TestSecureStorageService();
      final _TestAuthService auth = _TestAuthService(testStorage: storage);

      Future<void> passBootToDestination() async {
        expect(find.byType(LaunchRevealScreen), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 2050));
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.byType(SplashAmberScreen), findsOneWidget);
        expect(find.byType(LiquidOrbCta), findsOneWidget);
        await tester.tap(find.byType(LiquidOrbCta));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 860));
        await tester.pump(const Duration(milliseconds: 960));
        await tester.pump(const Duration(milliseconds: 350));
      }

      // First install launch -> 2s LaunchRevealScreen -> old SplashAmberScreen -> tap orb -> WelcomeDarkScreen
      await tester.pumpWidget(
        buildApp(prefsStore: prefs, storage: storage, authService: auth),
      );
      expect(find.byType(LaunchRevealScreen), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1100));
      expect(find.byType(LaunchRevealScreen), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 950));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(SplashAmberScreen), findsOneWidget);
      await tester.tap(find.byType(LiquidOrbCta));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 860));
      await tester.pump(const Duration(milliseconds: 960));
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.byType(WelcomeDarkScreen), findsOneWidget);
      expect(find.byTooltip('Back'), findsNothing);
      expect(find.text('Try Voice Demo'), findsOneWidget);
      expect(find.byIcon(Icons.mic_rounded), findsOneWidget);
      expect(find.text('Replay'), findsNothing);

      // Tap Try Voice Demo -> marks onboarding done + sets guest mode -> VoiceOrbScreen
      await tester.tap(find.text('Try Voice Demo'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(VoiceOrbScreen), findsOneWidget);
      expect(find.text('Guest'), findsOneWidget);
      expect(await prefs.read(StartupStateNotifier.onboardingCompletedKey), 'true');
      expect(await prefs.read(StartupStateNotifier.guestModeKey), 'true');

      // Keyboard button on VoiceOrbScreen opens ChatScreen normally as before
      await tester.tap(find.byTooltip('Switch to keyboard chat'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(ChatScreen), findsOneWidget);

      // Reopen app in Guest Mode -> 2s LaunchReveal -> SplashAmberScreen -> tap orb -> WelcomeDarkScreen
      await tester.pumpWidget(
        buildApp(prefsStore: prefs, storage: storage, authService: auth),
      );
      await passBootToDestination();
      expect(find.byType(WelcomeDarkScreen), findsOneWidget);
      expect(find.byTooltip('Back'), findsNothing);
    },
  );

  testWidgets(
    'Authenticated session always opens Splash -> orb tap -> ChatScreen on relaunch; Logout -> LoginScreen; next launch -> Splash -> Welcome',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(420, 884);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final InMemoryStartupPreferencesStore prefs =
          InMemoryStartupPreferencesStore();
      await prefs.write(StartupStateNotifier.onboardingCompletedKey, 'true');
      await prefs.write(StartupStateNotifier.guestModeKey, 'false');

      final _TestSecureStorageService storage = _TestSecureStorageService();
      final _TestAuthService auth = _TestAuthService(testStorage: storage);
      await auth.signup(
        fullName: 'Maya Patel',
        email: 'maya@studio.ai',
        password: 'NeoStrong1!',
      );

      Future<void> passBootToDestination() async {
        expect(find.byType(LaunchRevealScreen), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 2050));
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.byType(SplashAmberScreen), findsOneWidget);
        await tester.tap(find.byType(LiquidOrbCta));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 860));
        await tester.pump(const Duration(milliseconds: 960));
        await tester.pump(const Duration(milliseconds: 350));
      }

      // Launch 1 with valid session -> 2s LaunchReveal -> SplashAmberScreen -> tap orb -> ChatScreen
      await tester.pumpWidget(
        buildApp(prefsStore: prefs, storage: storage, authService: auth),
      );
      await passBootToDestination();
      expect(find.byType(ChatScreen), findsOneWidget);
      expect(find.byType(WelcomeDarkScreen), findsNothing);

      // Reopen a 2nd time while still logged in -> 2s LaunchReveal -> SplashAmberScreen -> tap orb -> ChatScreen
      await tester.pumpWidget(
        buildApp(prefsStore: prefs, storage: storage, authService: auth),
      );
      await passBootToDestination();
      expect(find.byType(ChatScreen), findsOneWidget);
      expect(find.byType(WelcomeDarkScreen), findsNothing);

      // Sign out from ChatSidebar -> clears auth & guest state -> LoginScreen
      await tester.tap(find.byTooltip('Open sidebar'));
      await tester.pumpAndSettle();
      expect(find.byType(ChatSidebar), findsOneWidget);
      await tester.tap(find.byTooltip('Sign Out'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(await storage.readToken(), isNull);
      expect(await prefs.read(StartupStateNotifier.guestModeKey), 'false');

      // Relaunch after logout -> 2s LaunchReveal -> SplashAmberScreen -> tap orb -> WelcomeDarkScreen
      await tester.pumpWidget(
        buildApp(prefsStore: prefs, storage: storage, authService: auth),
      );
      expect(find.byType(LaunchRevealScreen), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 2050));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(SplashAmberScreen), findsOneWidget);
      await tester.tap(find.byType(LiquidOrbCta));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 860));
      await tester.pump(const Duration(milliseconds: 960));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(WelcomeDarkScreen), findsOneWidget);
      expect(find.byTooltip('Back'), findsNothing);
    },
  );

  testWidgets(
    'Expired token (401) and backend unavailability never trust local token and route Splash -> Welcome (3), surfacing notice on Sign In',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(420, 884);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final InMemoryStartupPreferencesStore prefs =
          InMemoryStartupPreferencesStore();
      await prefs.write(StartupStateNotifier.onboardingCompletedKey, 'true');

      // Case 1: Expired token (401)
      final _TestSecureStorageService expiredStorage =
          _TestSecureStorageService();
      await expiredStorage.saveSession(
        token: 'expired-jwt',
        email: 'maya@studio.ai',
        fullName: 'Maya',
      );
      final _TestAuthService expiredAuth = _TestAuthService(
        testStorage: expiredStorage,
        simulatedValidationStatus: SessionValidationStatus.expired,
      );

      await tester.pumpWidget(
        buildApp(
          prefsStore: prefs,
          storage: expiredStorage,
          authService: expiredAuth,
        ),
      );
      await tester.pump(const Duration(milliseconds: 2050));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(SplashAmberScreen), findsOneWidget);
      await tester.tap(find.byType(LiquidOrbCta));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 860));
      await tester.pump(const Duration(milliseconds: 960));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(WelcomeDarkScreen), findsOneWidget);
      expect(await expiredStorage.readToken(), isNull);
      await tester.tap(find.text('Sign In'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(
        find.text('Your session expired. Please sign in again.'),
        findsOneWidget,
      );

      // Case 2: Backend unavailable during startup verification
      final _TestSecureStorageService offlineStorage =
          _TestSecureStorageService();
      await offlineStorage.saveSession(
        token: 'unverified-jwt',
        email: 'maya@studio.ai',
        fullName: 'Maya',
      );
      final _TestAuthService offlineAuth = _TestAuthService(
        testStorage: offlineStorage,
        simulatedValidationStatus: SessionValidationStatus.networkUnavailable,
        simulatedValidationMessage:
            'Cannot connect to PHP backend. Please sign in.',
      );

      await tester.pumpWidget(
        buildApp(
          prefsStore: prefs,
          storage: offlineStorage,
          authService: offlineAuth,
        ),
      );
      await tester.pump(const Duration(milliseconds: 2050));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(SplashAmberScreen), findsOneWidget);
      await tester.tap(find.byType(LiquidOrbCta));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 860));
      await tester.pump(const Duration(milliseconds: 960));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(WelcomeDarkScreen), findsOneWidget);
      await tester.tap(find.text('Sign In'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(
        find.text('Cannot connect to PHP backend. Please sign in.'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Guest Mode allows safe Q&A while restricting personal calls, contacts, meetings, reminders, and saved history with Sign In prompt',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(420, 884);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final InMemoryStartupPreferencesStore prefs =
          InMemoryStartupPreferencesStore();
      await prefs.write(StartupStateNotifier.onboardingCompletedKey, 'true');
      await prefs.write(StartupStateNotifier.guestModeKey, 'true');

      final _TestSecureStorageService storage = _TestSecureStorageService();
      final _TestAuthService auth = _TestAuthService(testStorage: storage);
      final _GuestTestChatApiService fakeApi = _GuestTestChatApiService();
      final _QuietVoiceService fakeVoice = _QuietVoiceService();
      final _NoOpActionHandler fakeActionHandler = _NoOpActionHandler();

      await tester.pumpWidget(
        buildApp(
          prefsStore: prefs,
          storage: storage,
          authService: auth,
          chatApiService: fakeApi,
          actionHandler: fakeActionHandler,
          voiceService: fakeVoice,
        ),
      );
      await tester.pump(const Duration(milliseconds: 2050));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(SplashAmberScreen), findsOneWidget);
      await tester.tap(find.byType(LiquidOrbCta));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 860));
      await tester.pump(const Duration(milliseconds: 960));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(WelcomeDarkScreen), findsOneWidget);
      await tester.tap(find.text('Try Voice Demo'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(VoiceOrbScreen), findsOneWidget);

      // 1. Safe general AI question works normally in Guest Mode
      await tester.enterText(
        find.byType(TextField),
        'Explain photosynthesis simply',
      );
      await tester.pump();
      await tester.tap(find.byTooltip('Run voice command'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        find.text('Photosynthesis converts sunlight into energy.'),
        findsOneWidget,
      );
      expect(fakeApi.agentCalls, 1);

      // 2. Private personal call request in Guest Mode -> blocked without touching contacts
      fakeApi.returnCallAction = true;
      await tester.enterText(find.byType(TextField), 'Call Maha');
      await tester.pump();
      await tester.tap(find.byTooltip('Run voice command'));
      await tester.pump(const Duration(milliseconds: 300));

      expect(fakeActionHandler.contactsQueried, isFalse);
      expect(find.textContaining('Sign in required'), findsOneWidget);
      expect(find.text('Sign In'), findsOneWidget);
      expect(find.text('Sign Up'), findsOneWidget);

      // 3. Saved reminders history in Guest Mode -> Sign In required modal
      await tester.ensureVisible(
        find.byTooltip('Saved reminders & automations'),
      );
      await tester.tap(find.byTooltip('Saved reminders & automations'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Sign in required'), findsOneWidget);
    },
  );

  test('AutomationService.executeAction refuses restricted actions when unauthenticated',
      () async {
    final AutomationService service = AutomationService(
      _GuestTestChatApiService(),
      _NoOpActionHandler(),
      PhoneAutomationService(),
    );

    for (final String restrictedName in const <String>[
      'call',
      'meeting',
      'create_reminder',
      'gmeet',
      'send_sms',
      'list_reminders',
    ]) {
      final AutomationExecutionResult res = await service.executeAction(
        AgentActionModel(
          name: restrictedName,
          title: 'Private',
          subtitle: 'Sub',
          requiresApproval: false,
          approvalStatus: 'approved',
          executionStatus: 'queued',
          payload: const <String, dynamic>{'contact': 'Maha'},
        ),
        userApproved: true,
        isAuthenticated: false,
      );
      expect(res.executed, isFalse);
      expect(res.requiresAuthentication, isTrue);
    }
  });
}
