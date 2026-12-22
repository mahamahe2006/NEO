import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:neo_ai/app.dart';
import 'package:neo_ai/core/theme/neo_colors.dart';
import 'package:neo_ai/core/theme/neo_theme.dart';
import 'package:neo_ai/features/splash/presentation/launch_reveal_screen.dart';
import 'package:neo_ai/features/splash/presentation/splash_amber_screen.dart';
import 'package:neo_ai/features/splash/presentation/welcome_dark_screen.dart';
import 'package:neo_ai/features/splash/widgets/liquid_orb_cta.dart';
import 'package:neo_ai/services/api/dio_client.dart';
import 'package:neo_ai/services/authentication/auth_service.dart';
import 'package:neo_ai/services/authentication/secure_storage_service.dart';
import 'package:neo_ai/services/startup/startup_state_service.dart';
import 'package:neo_ai/shared/widgets/neo_motion.dart';

class _MemSecureStorage extends SecureStorageService {
  @override
  Future<PersistedAuthSession?> readFullSession() async => null;

  @override
  Future<({String email, String fullName, String token})?> readSession() async =>
      null;

  @override
  Future<String?> readToken() async => null;

  @override
  Future<void> clearSession() async {}
}

class _FastMockAuthService extends AuthService {
  _FastMockAuthService()
      : super(dioClient: DioClient(), storage: _MemSecureStorage());

  @override
  Future<AuthSessionValidationResult> validateSavedSession() async {
    return const AuthSessionValidationResult(
      status: SessionValidationStatus.unauthenticated,
    );
  }
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets('NeoTheme configures unified page transitions and bottom sheet radius',
      (WidgetTester tester) async {
    for (final ThemeData theme in <ThemeData>[
      NeoTheme.lightTheme,
      NeoTheme.darkTheme,
    ]) {
      final Map<TargetPlatform, PageTransitionsBuilder> builders =
          theme.pageTransitionsTheme.builders;
      expect(
        builders[TargetPlatform.android],
        isA<CupertinoPageTransitionsBuilder>(),
      );
      expect(
        builders[TargetPlatform.iOS],
        isA<CupertinoPageTransitionsBuilder>(),
      );
      expect(
        builders[TargetPlatform.macOS],
        isA<CupertinoPageTransitionsBuilder>(),
      );
      expect(theme.bottomSheetTheme.elevation, 0);
      expect(theme.bottomSheetTheme.shape, isA<RoundedRectangleBorder>());
    }
    await tester.pump();
  });

  testWidgets(
    'NeoTactileScale and NeoEntranceFadeSlide respect reduced-motion Accessibility',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Scaffold(
              body: Column(
                children: const <Widget>[
                  NeoTactileScale(
                    child: SizedBox(width: 80, height: 48, child: Text('Tap')),
                  ),
                  NeoEntranceFadeSlide(
                    delay: Duration(milliseconds: 500),
                    child: Text('InstantVisible'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      final AnimatedScale scaleWidget =
          tester.widget<AnimatedScale>(find.byType(AnimatedScale));
      expect(scaleWidget.duration, Duration.zero);
      expect(scaleWidget.scale, 1.0);

      // Even with a 500ms entrance delay, reduced motion renders immediately at opacity 1.0.
      final Opacity opacityWidget = tester.widget<Opacity>(
        find.descendant(
          of: find.byType(NeoEntranceFadeSlide),
          matching: find.byType(Opacity),
        ),
      );
      expect(opacityWidget.opacity, 1.0);
    },
  );

  testWidgets(
    'LaunchRevealScreen renders golden logo on #FAF4EC and hands off after 900ms reduced-motion into SplashAmberScreen',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(420, 884);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final InMemoryStartupPreferencesStore prefs =
          InMemoryStartupPreferencesStore();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            startupPreferencesStoreProvider.overrideWithValue(prefs),
            secureStorageProvider.overrideWithValue(_MemSecureStorage()),
            authServiceProvider.overrideWithValue(_FastMockAuthService()),
          ],
          child: MediaQuery(
            data: const MediaQueryData(
              size: Size(420, 884),
              disableAnimations: true,
            ),
            child: const NeoAiApp(),
          ),
        ),
      );

      expect(find.byType(LaunchRevealScreen), findsOneWidget);
      final Scaffold splashScaffold =
          tester.widget<Scaffold>(find.byType(Scaffold).first);
      expect(splashScaffold.backgroundColor, NeoColors.lightBackground);

      await tester.pump(const Duration(milliseconds: 950));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(SplashAmberScreen), findsOneWidget);
      expect(find.byType(LiquidOrbCta), findsOneWidget);

      await tester.tap(find.byType(LiquidOrbCta));
      await tester.pump(const Duration(milliseconds: 1000));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(WelcomeDarkScreen), findsOneWidget);
    },
  );
}
