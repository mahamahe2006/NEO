import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:neo_ai/core/constants/neo_constants.dart';
import 'package:neo_ai/core/theme/neo_colors.dart';
import 'package:neo_ai/core/theme/neo_theme.dart';
import 'package:neo_ai/features/splash/presentation/splash_amber_screen.dart';
import 'package:neo_ai/features/splash/presentation/welcome_dark_screen.dart';
import 'package:neo_ai/services/startup/startup_state_service.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  Widget buildSplashApp({
    ThemeMode themeMode = ThemeMode.light,
    bool disableAnimations = false,
  }) {
    return ProviderScope(
      key: ValueKey<String>('${themeMode.name}_$disableAnimations'),
      overrides: [
        startupPreferencesStoreProvider.overrideWithValue(
          InMemoryStartupPreferencesStore(),
        ),
      ],
      child: MaterialApp(
        theme: NeoTheme.lightTheme,
        darkTheme: NeoTheme.darkTheme,
        themeMode: themeMode,
        home: MediaQuery(
          data: MediaQueryData(
            size: const Size(420, 884),
            disableAnimations: disableAnimations,
          ),
          child: const SplashAmberScreen(),
        ),
      ),
    );
  }

  testWidgets(
      'Renders #FAF4EC cream canvas + single original circular logo and auto-navigates at 2s',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 884);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(buildSplashApp(themeMode: ThemeMode.dark));
    await tester.pump();

    // Immediate #FAF4EC cream canvas (no white flash or dark backdrop), single logo only, no buttons/spinners
    expect(find.byType(SplashAmberScreen), findsOneWidget);
    final Scaffold scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(scaffold.backgroundColor, NeoColors.lightBackground);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Tap orb to morph'), findsNothing);
    final Image logoImage = tester.widget<Image>(find.byType(Image));
    expect(
      (logoImage.image as AssetImage).assetName,
      NeoConstants.launchLogoAssetPath,
    );

    // During 0.3–1.7s reveal & sweep, semantics is visible and still on Splash
    await tester.pump(const Duration(milliseconds: 1100));
    expect(find.bySemanticsLabel('NEO AI logo'), findsOneWidget);
    expect(find.byType(SplashAmberScreen), findsOneWidget);
    expect(find.byType(WelcomeDarkScreen), findsNothing);

    // Completes at 2.0s and smoothly transitions directly to WelcomeDarkScreen once
    await tester.pump(const Duration(milliseconds: 950));
    await tester.pump(const Duration(milliseconds: 320));
    expect(find.byType(WelcomeDarkScreen), findsOneWidget);
  });

  testWidgets(
      'Respects reduced-motion settings cleanly and still navigates once automatically',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 884);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(buildSplashApp(disableAnimations: true));
    await tester.pump();

    expect(find.byType(SplashAmberScreen), findsOneWidget);
    expect(find.bySemanticsLabel('NEO AI logo'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 950));
    await tester.pump(const Duration(milliseconds: 320));
    expect(find.byType(WelcomeDarkScreen), findsOneWidget);
  });
}
