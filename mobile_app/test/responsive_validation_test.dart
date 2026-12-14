import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:neo_ai/core/theme/neo_theme.dart';
import 'package:neo_ai/features/authentication/presentation/login_screen.dart';
import 'package:neo_ai/features/authentication/presentation/signup_screen.dart';
import 'package:neo_ai/features/chat/presentation/chat_screen.dart';
import 'package:neo_ai/features/chat/widgets/chat_sidebar.dart';
import 'package:neo_ai/features/splash/presentation/morph_dark_screen.dart';
import 'package:neo_ai/features/splash/presentation/splash_amber_screen.dart';
import 'package:neo_ai/features/splash/presentation/welcome_dark_screen.dart';
import 'package:neo_ai/features/voice_assistant/presentation/voice_orb_screen.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  Future<void> pumpScreen(
    WidgetTester tester,
    Widget screen, {
    required Size size,
    double textScale = 1.0,
    EdgeInsets viewInsets = EdgeInsets.zero,
    ThemeMode themeMode = ThemeMode.dark,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: NeoTheme.lightTheme,
          darkTheme: NeoTheme.darkTheme,
          themeMode: themeMode,
          home: MediaQuery(
            data: MediaQueryData(
              size: size,
              textScaler: TextScaler.linear(textScale),
              viewInsets: viewInsets,
            ),
            child: screen,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));
    expect(tester.takeException(), isNull);
  }

  testWidgets('SplashAmberScreen has no overflow at 360x640 with 1.25x text',
      (WidgetTester tester) async {
    await pumpScreen(
      tester,
      const SplashAmberScreen(),
      size: const Size(360, 640),
      textScale: 1.25,
    );
  });

  testWidgets('MorphDarkScreen has no overflow at 360x640 or 284x640',
      (WidgetTester tester) async {
    await pumpScreen(
      tester,
      const MorphDarkScreen(),
      size: const Size(360, 640),
    );
    await pumpScreen(
      tester,
      const MorphDarkScreen(),
      size: const Size(284, 640),
    );
  });

  testWidgets('VoiceOrbScreen has no overflow at 360x640 with 1.2x text',
      (WidgetTester tester) async {
    await pumpScreen(
      tester,
      const VoiceOrbScreen(),
      size: const Size(360, 640),
      textScale: 1.2,
    );
  });

  testWidgets('VoiceOrbScreen has no overflow on narrow 284px web split pane',
      (WidgetTester tester) async {
    await pumpScreen(
      tester,
      const VoiceOrbScreen(),
      size: const Size(284, 640),
    );
  });

  testWidgets('LoginScreen handles small screen + open keyboard without overflow',
      (WidgetTester tester) async {
    await pumpScreen(
      tester,
      const LoginScreen(),
      size: const Size(360, 640),
      viewInsets: const EdgeInsets.only(bottom: 260),
    );
  });

  testWidgets('SignUpScreen handles small screen + open keyboard without overflow',
      (WidgetTester tester) async {
    await pumpScreen(
      tester,
      const SignUpScreen(),
      size: const Size(390, 844),
      textScale: 1.15,
      viewInsets: const EdgeInsets.only(bottom: 260),
    );
  });

  testWidgets('Wabi Light screens render cleanly at 360x640 without overflow',
      (WidgetTester tester) async {
    await pumpScreen(
      tester,
      const SplashAmberScreen(),
      size: const Size(360, 640),
      themeMode: ThemeMode.light,
    );
    await pumpScreen(
      tester,
      const WelcomeDarkScreen(),
      size: const Size(360, 640),
      themeMode: ThemeMode.light,
    );
    await pumpScreen(
      tester,
      const ChatScreen(),
      size: const Size(360, 640),
      themeMode: ThemeMode.light,
    );
  });

  testWidgets(
      'ChatScreen handles narrow 284x640 viewport and open keyboard in Dark & Light themes',
      (WidgetTester tester) async {
    await pumpScreen(
      tester,
      const ChatScreen(),
      size: const Size(284, 640),
      viewInsets: const EdgeInsets.only(bottom: 260),
      themeMode: ThemeMode.dark,
    );
    await pumpScreen(
      tester,
      const ChatScreen(),
      size: const Size(284, 640),
      viewInsets: const EdgeInsets.only(bottom: 260),
      themeMode: ThemeMode.light,
    );
    // Also verify ChatSidebar drawer opens cleanly at 360x640 without overflow.
    await pumpScreen(
      tester,
      const ChatScreen(),
      size: const Size(360, 640),
      themeMode: ThemeMode.dark,
    );
    await tester.tap(find.byTooltip('Open sidebar'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'All 7 screens adapt cleanly across Tablet (768x1024) and Laptop (1280x800, 1440x900) in Dark & Light themes',
      (WidgetTester tester) async {
    final List<Widget> screens = <Widget>[
      const SplashAmberScreen(),
      const MorphDarkScreen(),
      const WelcomeDarkScreen(),
      const VoiceOrbScreen(),
      const LoginScreen(),
      const SignUpScreen(),
      const ChatScreen(),
    ];

    for (final Size viewport in const <Size>[
      Size(768, 1024),
      Size(1280, 800),
      Size(1440, 900),
    ]) {
      for (final ThemeMode mode in const <ThemeMode>[
        ThemeMode.dark,
        ThemeMode.light,
      ]) {
        for (final Widget screen in screens) {
          await pumpScreen(
            tester,
            screen,
            size: viewport,
            themeMode: mode,
          );
        }
      }
    }

    // Confirm ChatScreen docks ChatSidebar on laptop >= 960px and toggles cleanly.
    await pumpScreen(
      tester,
      const ChatScreen(),
      size: const Size(1280, 800),
      themeMode: ThemeMode.dark,
    );
    expect(find.byType(ChatSidebar), findsOneWidget);
    expect(find.byTooltip('Toggle sidebar'), findsOneWidget);
    await tester.tap(find.byTooltip('Toggle sidebar'));
    await tester.pumpAndSettle();
    expect(find.byType(ChatSidebar), findsNothing);
  });
}
