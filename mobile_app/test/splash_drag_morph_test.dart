import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:neo_ai/core/constants/neo_constants.dart';
import 'package:neo_ai/core/theme/neo_colors.dart';
import 'package:neo_ai/core/theme/neo_theme.dart';
import 'package:neo_ai/features/splash/presentation/launch_reveal_screen.dart';
import 'package:neo_ai/features/splash/presentation/splash_amber_screen.dart';
import 'package:neo_ai/features/splash/presentation/welcome_dark_screen.dart';
import 'package:neo_ai/features/splash/widgets/liquid_orb_cta.dart';
import 'package:neo_ai/features/splash/widgets/splash_drag_effects.dart';
import 'package:neo_ai/services/startup/startup_state_service.dart';
import 'package:neo_ai/shared/widgets/neo_emblem_view.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  Widget buildLaunchApp({
    ThemeMode themeMode = ThemeMode.light,
    bool disableAnimations = false,
  }) {
    return ProviderScope(
      key: ValueKey<String>('launch_${themeMode.name}_$disableAnimations'),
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
          child: const LaunchRevealScreen(),
        ),
      ),
    );
  }

  Widget buildOldSplashApp({ThemeMode themeMode = ThemeMode.dark}) {
    return ProviderScope(
      key: ValueKey<String>('old_splash_${themeMode.name}'),
      overrides: [
        startupPreferencesStoreProvider.overrideWithValue(
          InMemoryStartupPreferencesStore(),
        ),
      ],
      child: MaterialApp(
        key: ValueKey<ThemeMode>(themeMode),
        theme: NeoTheme.lightTheme,
        darkTheme: NeoTheme.darkTheme,
        themeMode: themeMode,
        home: const SplashAmberScreen(),
      ),
    );
  }

  testWidgets(
      'LaunchRevealScreen shows #FAF4EC + 3D golden N draw-on + NEOERA wordmark for 2s then opens old SplashAmberScreen',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 884);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(buildLaunchApp(themeMode: ThemeMode.dark));
    await tester.pump();

    expect(find.byType(LaunchRevealScreen), findsOneWidget);
    final Scaffold scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(scaffold.backgroundColor, NeoColors.lightBackground);
    final Image logoImage = tester.widget<Image>(find.byType(Image).first);
    expect(
      (logoImage.image as AssetImage).assetName,
      NeoConstants.emblemLightAssetPath,
    );

    await tester.pump(const Duration(milliseconds: 1750));
    expect(find.bySemanticsLabel('NEOERA logo'), findsOneWidget);
    expect(find.text('NEOERA'), findsOneWidget);
    expect(find.byType(LaunchRevealScreen), findsOneWidget);
    expect(find.byType(SplashAmberScreen), findsNothing);

    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 320));
    expect(find.byType(SplashAmberScreen), findsOneWidget);
    expect(find.byType(LiquidOrbCta), findsOneWidget);
    expect(find.text('Tap orb to morph'), findsOneWidget);
  });

  testWidgets(
      'LaunchRevealScreen honors reduced-motion (900ms) before opening old SplashAmberScreen',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 884);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(buildLaunchApp(disableAnimations: true));
    await tester.pump();

    expect(find.byType(LaunchRevealScreen), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 950));
    await tester.pump(const Duration(milliseconds: 320));
    expect(find.byType(SplashAmberScreen), findsOneWidget);
  });

  testWidgets(
      'Old SplashAmberScreen: early upward drag returns via SpringSimulation without navigating',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 884);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(buildOldSplashApp(themeMode: ThemeMode.dark));
    await tester.pump(const Duration(milliseconds: 800));

    expect(find.byType(SplashAmberScreen), findsOneWidget);
    expect(find.textContaining('Built for Clarity'), findsOneWidget);

    final Finder orbFinder = find.byType(LiquidOrbCta);
    final Offset startCenter = tester.getCenter(orbFinder);

    final TestGesture gesture = await tester.startGesture(startCenter);
    await gesture.moveBy(const Offset(0, -30));
    await tester.pump();
    await gesture.moveBy(const Offset(0, -30));
    await tester.pump();

    expect(
      find.byWidgetPredicate(
        (Widget w) =>
            w is CustomPaint && w.painter is SplashTetherAndRipplePainter,
      ),
      findsOneWidget,
    );

    await gesture.up();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(SplashAmberScreen), findsOneWidget);
    expect(find.byType(WelcomeDarkScreen), findsNothing);
    expect(find.text('Tap orb to morph'), findsOneWidget);
  });

  testWidgets(
      'Old SplashAmberScreen: full upward drag triggers edge-contact blast in Light & Dark themes',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 884);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    for (final ThemeMode mode in <ThemeMode>[
      ThemeMode.light,
      ThemeMode.dark,
    ]) {
      await tester.pumpWidget(buildOldSplashApp(themeMode: mode));
      await tester.pump(const Duration(milliseconds: 800));
      expect(find.byType(SplashAmberScreen), findsOneWidget);

      final Finder orbFinder = find.byType(LiquidOrbCta);
      final Finder emblemFinder = find.byType(NeoEmblemView);
      final Offset orbCenter = tester.getCenter(orbFinder);
      final double emblemBottomY = tester.getBottomLeft(emblemFinder).dy;
      final double totalTravel = (orbCenter.dy - emblemBottomY) + 90.0;

      final TestGesture gesture = await tester.startGesture(orbCenter);
      for (int i = 0; i < 4; i++) {
        await gesture.moveBy(Offset(0, -totalTravel / 4));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();

      await tester.pump(const Duration(milliseconds: 220));
      expect(find.byType(SplashAmberScreen), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 420));

      expect(find.byType(WelcomeDarkScreen), findsOneWidget);
    }
  });

  testWidgets(
      'Old SplashAmberScreen: quick tap launches silky 520ms curved glide + 460ms radial dissolve into destination',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 884);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(buildOldSplashApp(themeMode: ThemeMode.light));
    await tester.pump(const Duration(milliseconds: 600));

    await tester.tap(find.byType(LiquidOrbCta));
    await tester.pump();
    expect(find.text('Entering workspace...'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 530));
    await tester.pump(const Duration(milliseconds: 220));
    expect(find.byType(SplashAmberScreen), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 420));

    expect(find.byType(WelcomeDarkScreen), findsOneWidget);
  });
}
