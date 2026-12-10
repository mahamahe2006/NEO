import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:neo_ai/core/theme/neo_theme.dart';
import 'package:neo_ai/features/authentication/presentation/login_screen.dart';
import 'package:neo_ai/features/authentication/presentation/signup_screen.dart';
import 'package:neo_ai/features/splash/presentation/splash_amber_screen.dart';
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
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: NeoTheme.lightTheme,
          darkTheme: NeoTheme.darkTheme,
          themeMode: ThemeMode.dark,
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

  testWidgets('VoiceOrbScreen has no overflow at 360x640 with 1.2x text',
      (WidgetTester tester) async {
    await pumpScreen(
      tester,
      const VoiceOrbScreen(),
      size: const Size(360, 640),
      textScale: 1.2,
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
}
