import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:neo_ai/app.dart';
import 'package:neo_ai/features/authentication/presentation/login_screen.dart';
import 'package:neo_ai/features/authentication/presentation/signup_screen.dart';
import 'package:neo_ai/features/chat/presentation/chat_screen.dart';
import 'package:neo_ai/features/chat/widgets/chat_sidebar.dart';
import 'package:neo_ai/features/splash/presentation/morph_dark_screen.dart';
import 'package:neo_ai/features/splash/presentation/splash_amber_screen.dart';
import 'package:neo_ai/features/splash/presentation/welcome_dark_screen.dart';
import 'package:neo_ai/features/splash/widgets/liquid_orb_cta.dart';
import 'package:neo_ai/features/voice_assistant/presentation/voice_orb_screen.dart';
import 'package:neo_ai/features/voice_assistant/widgets/voice_orb_stage.dart';
import 'package:neo_ai/services/api/dio_client.dart';
import 'package:neo_ai/services/authentication/auth_service.dart';
import 'package:neo_ai/services/authentication/secure_storage_service.dart';
import 'package:neo_ai/services/startup/startup_state_service.dart';
import 'package:neo_ai/shared/widgets/neo_emblem_view.dart';

class _InMemoryAuthService extends AuthService {
  _InMemoryAuthService()
    : super(dioClient: DioClient(), storage: SecureStorageService());

  final Map<String, ({String name, String password})> _accounts =
      <String, ({String name, String password})>{};

  @override
  Future<AuthApiResult> signup({
    required String fullName,
    required String email,
    required String password,
  }) async {
    final String key = email.toLowerCase();
    if (_accounts.containsKey(key)) {
      return const AuthApiResult(
        success: false,
        message: 'An account with this email already exists.',
      );
    }
    _accounts[key] = (name: fullName, password: password);
    return AuthApiResult(
      success: true,
      message: 'Account created successfully.',
      token: 'test-token-$key',
      user: AuthUser(id: 1, fullName: fullName, email: key),
    );
  }

  @override
  Future<AuthApiResult> login({
    required String email,
    required String password,
  }) async {
    final String key = email.toLowerCase();
    final ({String name, String password})? account = _accounts[key];
    if (account == null || account.password != password) {
      return const AuthApiResult(
        success: false,
        message: 'Invalid email or password.',
      );
    }
    return AuthApiResult(
      success: true,
      message: 'Signed in successfully.',
      token: 'test-token-$key',
      user: AuthUser(id: 1, fullName: account.name, email: key),
    );
  }
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets(
    'Full Figma NEO AI prototype flow (Dark + Wabi Light): Splash -> Morph -> Welcome -> Voice Orb (5 states) -> Sign Up -> Login -> Chat',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(420, 884);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final _InMemoryAuthService fakeAuth = _InMemoryAuthService();
      await fakeAuth.signup(
        fullName: 'Alex Mercer',
        email: 'alex@studio.ai',
        password: 'NeoStrong1!',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authServiceProvider.overrideWithValue(fakeAuth),
            startupPreferencesStoreProvider.overrideWithValue(
              InMemoryStartupPreferencesStore(),
            ),
          ],
          child: const NeoAiApp(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 950));

      Future<void> tapAndWait(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
      }

      // 1. Splash Screen – defaults to Light (white) theme & toggles to Dark
      expect(find.byType(SplashAmberScreen), findsOneWidget);
      expect(find.text('NEO AI'), findsOneWidget);
      expect(find.text('Tap orb to morph'), findsOneWidget);
      expect(find.byTooltip('Switch to Dark Theme'), findsOneWidget);

      await tapAndWait(find.byTooltip('Switch to Dark Theme'));
      expect(find.byTooltip('Switch to Light Theme'), findsOneWidget);
      await tapAndWait(find.byTooltip('Switch to Light Theme'));
      expect(find.byTooltip('Switch to Dark Theme'), findsOneWidget);

      await tester.ensureVisible(find.byType(LiquidOrbCta));
      await tester.tap(find.byType(LiquidOrbCta));
      await tester.pump();
      expect(find.text('Entering workspace...'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 860));
      await tester.pump(const Duration(milliseconds: 960));
      await tester.pump(const Duration(milliseconds: 560));

      // 2. Morph Dark
      expect(find.byType(MorphDarkScreen), findsOneWidget);
      expect(find.text('Ready to think and create with you'), findsOneWidget);
      await tester.tap(find.text('Voice'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        find.text('Hands-free natural voice conversations'),
        findsOneWidget,
      );

      await tapAndWait(find.text('Next'));

      // 3. Welcome Dark -> verify enlarged emblem + Sign In / Sign Up + Try Voice Demo
      expect(find.byType(WelcomeDarkScreen), findsOneWidget);
      final NeoEmblemView welcomeEmblem = tester.widget<NeoEmblemView>(
        find.byType(NeoEmblemView),
      );
      expect(welcomeEmblem.size, greaterThanOrEqualTo(132));
      expect(find.text('Private & encrypted workspace'), findsOneWidget);
      expect(find.text('Continue with Google'), findsNothing);
      expect(find.text('Continue with Apple'), findsNothing);
      expect(find.text('Sign In'), findsOneWidget);
      expect(find.text('Sign Up'), findsOneWidget);
      expect(find.text('Try Voice Demo'), findsOneWidget);

      // 4. Welcome -> Sign Up Screen + Password Strength + Checklist
      await tapAndWait(find.text('Sign Up'));
      expect(find.byType(SignUpScreen), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, 'At least 8 characters'),
        'abc',
      );
      await tester.pump();
      expect(find.text('Weak'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, 'At least 8 characters'),
        'NeoStrong1!',
      );
      await tester.pump();
      expect(find.text('Strong'), findsOneWidget);

      // Switch to Login Screen (pushReplacement preserves Welcome underneath)
      await tapAndWait(find.text('Sign In'));

      // 5. Login Screen + Form Validation + Forgot Password + Back -> Welcome
      expect(find.byType(LoginScreen), findsOneWidget);
      await tester.tap(find.text('Sign In'));
      await tester.pump();
      expect(find.text('Email address is required.'), findsOneWidget);
      expect(find.text('Password is required.'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, 'you@example.com'),
        'invalid-email',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Enter your password'),
        '123',
      );
      await tester.pump();
      expect(
        find.text('Enter a valid email address (e.g. name@domain.com).'),
        findsOneWidget,
      );
      expect(
        find.text('Password must be at least 6 characters.'),
        findsOneWidget,
      );

      await tester.tap(find.text('Forgot password?'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Reset Password'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      // Back from Login -> Welcome -> Sign In -> Back -> Welcome -> Try Voice Demo
      await tapAndWait(find.byTooltip('Go back'));
      expect(find.byType(WelcomeDarkScreen), findsOneWidget);

      await tapAndWait(find.text('Sign In'));
      expect(find.byType(LoginScreen), findsOneWidget);
      await tapAndWait(find.byTooltip('Go back'));
      expect(find.byType(WelcomeDarkScreen), findsOneWidget);

      await tapAndWait(find.text('Try Voice Demo'));

      // 6. Voice Orb in Guest Mode -> blocks keyboard Chat via Sign In prompt -> Authenticate -> Chat
      expect(find.byType(VoiceOrbScreen), findsOneWidget);
      expect(find.byTooltip('Go back'), findsOneWidget);
      expect(find.text('Guest'), findsOneWidget);
      expect(find.text('Tap to talk'), findsOneWidget);
      final VoiceOrbStage orbStage = tester.widget<VoiceOrbStage>(
        find.byType(VoiceOrbStage),
      );
      expect(orbStage.size, greaterThanOrEqualTo(290));

      await tapAndWait(find.byTooltip('Switch to keyboard chat'));
      expect(find.text('Sign in required'), findsOneWidget);
      await tapAndWait(find.text('Sign In'));
      expect(find.byType(LoginScreen), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, 'you@example.com'),
        'alex@studio.ai',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Enter your password'),
        'NeoStrong1!',
      );
      await tapAndWait(find.text('Sign In'));

      expect(find.byType(ChatScreen), findsOneWidget);
      expect(
        find.text('Start a new conversation by typing or tapping the mic.'),
        findsOneWidget,
      );

      await tester.enterText(
        find.widgetWithText(TextField, 'Ask NEO AI anything...'),
        'Hello NEO',
      );
      await tester.pump(const Duration(milliseconds: 240));
      await tester.tap(find.byTooltip('Send message'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Hello NEO'), findsWidgets);

      // Open ChatSidebar and confirm New Chat + History + Lightbulb theme toggle
      await tapAndWait(find.byTooltip('Open sidebar'));
      expect(find.byType(ChatSidebar), findsOneWidget);
      expect(find.text('New Chat'), findsOneWidget);
      expect(find.text('History'), findsOneWidget);
      await tapAndWait(find.byTooltip('Close sidebar'));

      // Chat Voice Orb button -> Voice Orb -> Back button returns to ChatScreen
      await tapAndWait(find.byTooltip('Open ChatGPT Voice Orb mode'));
      expect(find.byType(VoiceOrbScreen), findsOneWidget);
      await tapAndWait(find.byTooltip('Go back'));
      expect(find.byType(ChatScreen), findsOneWidget);

      // Tapping logo / NEO AI in ChatSidebar navigates to front page (SplashAmberScreen)
      await tapAndWait(find.byTooltip('Open sidebar'));
      await tapAndWait(
        find.descendant(
          of: find.byType(ChatSidebar),
          matching: find.text('NEO AI'),
        ),
      );
      expect(find.byType(SplashAmberScreen), findsOneWidget);
    },
  );

  testWidgets(
    'Real Sign Up validation, Sign In authentication, personalized Chat greeting, and Sign Out flow',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(420, 884);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final _InMemoryAuthService fakeAuth = _InMemoryAuthService();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authServiceProvider.overrideWithValue(fakeAuth),
            startupPreferencesStoreProvider.overrideWithValue(
              InMemoryStartupPreferencesStore(),
            ),
          ],
          child: const NeoAiApp(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 950));

      Future<void> tapAndWait(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
      }

      // Navigate Splash -> Morph -> Welcome -> Sign Up
      await tapAndWait(find.byType(LiquidOrbCta));
      await tester.pump(const Duration(milliseconds: 520));
      await tester.pump(const Duration(milliseconds: 960));
      await tester.pump(const Duration(milliseconds: 560));
      await tapAndWait(find.text('Next'));
      await tapAndWait(find.text('Sign Up'));
      expect(find.byType(SignUpScreen), findsOneWidget);

      // Empty submit validation across all 3 Sign Up fields
      await tapAndWait(find.text('Create Account'));
      expect(find.text('Full name is required.'), findsOneWidget);
      expect(find.text('Email address is required.'), findsOneWidget);
      expect(find.text('Password is required.'), findsOneWidget);

      // Valid Sign Up -> auto-navigates to personalized Chat
      await tester.enterText(
        find.widgetWithText(TextField, 'Your full name'),
        'Maya Patel',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'you@example.com'),
        'maya@studio.ai',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'At least 8 characters'),
        'NeoPass123',
      );
      await tester.pump();
      await tapAndWait(find.text('Create Account'));

      expect(find.byType(ChatScreen), findsOneWidget);
      expect(find.textContaining('Hi Maya,'), findsOneWidget);

      // Sign out via Sidebar footer -> returns to LoginScreen
      await tapAndWait(find.byTooltip('Open sidebar'));
      expect(find.text('Maya Patel'), findsOneWidget);
      expect(find.text('maya@studio.ai'), findsOneWidget);
      await tapAndWait(find.byTooltip('Sign Out'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(LoginScreen), findsOneWidget);

      // Wrong password rejected; right password signs in cleanly
      await tester.enterText(
        find.widgetWithText(TextField, 'you@example.com'),
        'maya@studio.ai',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Enter your password'),
        'WrongPass9',
      );
      await tester.pump();
      await tapAndWait(find.text('Sign In'));
      expect(find.text('Invalid email or password.'), findsOneWidget);
      expect(find.byType(LoginScreen), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, 'Enter your password'),
        'NeoPass123',
      );
      await tester.pump();
      await tapAndWait(find.text('Sign In'));
      expect(find.byType(ChatScreen), findsOneWidget);
      expect(find.textContaining('Hi Maya,'), findsOneWidget);
    },
  );
}
