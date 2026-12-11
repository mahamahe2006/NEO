import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:neo_ai/app.dart';
import 'package:neo_ai/features/authentication/presentation/login_screen.dart';
import 'package:neo_ai/features/authentication/presentation/signup_screen.dart';
import 'package:neo_ai/features/chat/presentation/chat_screen.dart';
import 'package:neo_ai/features/splash/presentation/morph_dark_screen.dart';
import 'package:neo_ai/features/splash/presentation/splash_amber_screen.dart';
import 'package:neo_ai/features/splash/presentation/welcome_dark_screen.dart';
import 'package:neo_ai/features/splash/widgets/liquid_orb_cta.dart';
import 'package:neo_ai/features/voice_assistant/presentation/voice_orb_screen.dart';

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

      await tester.pumpWidget(const ProviderScope(child: NeoAiApp()));
      await tester.pump(const Duration(milliseconds: 950));

      Future<void> tapAndWait(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
      }

      // 1. Splash Screen – NEO AI Amber & Wabi Light theme toggle
      expect(find.byType(SplashAmberScreen), findsOneWidget);
      expect(find.text('NEO AI'), findsOneWidget);
      expect(find.text('Tap orb to morph'), findsOneWidget);
      expect(find.byTooltip('Switch to Light Theme'), findsOneWidget);

      await tapAndWait(find.byTooltip('Switch to Light Theme'));
      expect(find.byTooltip('Switch to Dark Theme'), findsOneWidget);
      await tapAndWait(find.byTooltip('Switch to Dark Theme'));
      expect(find.byTooltip('Switch to Light Theme'), findsOneWidget);

      await tester.ensureVisible(find.byType(LiquidOrbCta));
      await tester.tap(find.byType(LiquidOrbCta));
      await tester.pump();
      expect(find.text('Entering workspace...'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump(const Duration(milliseconds: 300));

      // 2. Morph Dark
      expect(find.byType(MorphDarkScreen), findsOneWidget);
      expect(find.text('Ready to think and create with you'), findsOneWidget);
      await tester.tap(find.text('Voice'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        find.text('Hands-free natural voice conversations'),
        findsOneWidget,
      );

      await tapAndWait(find.text('Next →'));

      // 3. Welcome Dark -> Continue with Google -> ChatScreen (no demo CTA)
      expect(find.byType(WelcomeDarkScreen), findsOneWidget);
      expect(find.text('Private & encrypted workspace'), findsOneWidget);
      expect(find.text('Try voice demo →'), findsNothing);
      await tapAndWait(find.text('Continue with Google'));

      // 4. ChatScreen -> Open Voice Orb Mode -> Sign Up -> Login -> Chat
      expect(find.byType(ChatScreen), findsOneWidget);
      await tapAndWait(find.byTooltip('Open ChatGPT Voice Orb mode'));

      expect(find.byType(VoiceOrbScreen), findsOneWidget);
      expect(find.text('Tap to talk'), findsOneWidget);
      expect(find.text('Hands-Free: ON'), findsOneWidget);

      // 5. Sign Up Screen + Password Strength + Checklist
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

      // Switch to Login Screen
      await tapAndWait(find.text('Sign In'));

      // 6. Login Screen + Form Validation + Visibility Toggle + Forgot Password
      expect(find.byType(LoginScreen), findsOneWidget);
      await tester.tap(find.text('Sign In'));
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

      // Back to Voice Orb -> Keyboard -> AI Assistant Chat (real state, no mock coffee data)
      await tapAndWait(find.byTooltip('Go back'));
      await tapAndWait(find.byTooltip('Switch to keyboard chat'));

      expect(find.byType(ChatScreen), findsOneWidget);
      expect(find.text('Hi Alex! How may I help you today?'), findsNothing);
      expect(find.text('Brew & Co.'), findsNothing);
      expect(find.text('Green Leaf Café'), findsNothing);

      // Back to home from Chat header menu -> WelcomeDarkScreen
      await tapAndWait(find.byTooltip('Back to home'));
      expect(find.byType(WelcomeDarkScreen), findsOneWidget);
    },
  );
}
