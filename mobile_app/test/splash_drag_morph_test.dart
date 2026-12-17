import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:neo_ai/core/theme/neo_theme.dart';
import 'package:neo_ai/features/splash/presentation/morph_dark_screen.dart';
import 'package:neo_ai/features/splash/presentation/splash_amber_screen.dart';
import 'package:neo_ai/features/splash/widgets/liquid_orb_cta.dart';
import 'package:neo_ai/features/splash/widgets/splash_drag_effects.dart';
import 'package:neo_ai/shared/widgets/neo_emblem_view.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  Widget buildSplashApp({ThemeMode themeMode = ThemeMode.dark}) {
    return ProviderScope(
      key: ValueKey<ThemeMode>(themeMode),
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
      'Early upward drag below emblem returns via SpringSimulation without navigating',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 884);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(buildSplashApp(themeMode: ThemeMode.dark));
    await tester.pump(const Duration(milliseconds: 800));

    expect(find.byType(SplashAmberScreen), findsOneWidget);
    expect(find.textContaining('Built for Clarity'), findsOneWidget);

    final Finder orbFinder = find.byType(LiquidOrbCta);
    final Offset startCenter = tester.getCenter(orbFinder);

    // Drag upward only 60px (well short of the "N" emblem bottom edge)
    final TestGesture gesture = await tester.startGesture(startCenter);
    await gesture.moveBy(const Offset(0, -30));
    await tester.pump();
    await gesture.moveBy(const Offset(0, -30));
    await tester.pump();

    // Tether & ripple CustomPaint is active while dragging
    expect(
      find.byWidgetPredicate(
        (Widget w) =>
            w is CustomPaint && w.painter is SplashTetherAndRipplePainter,
      ),
      findsOneWidget,
    );

    // Release early -> spring settles back down, does NOT navigate
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(SplashAmberScreen), findsOneWidget);
    expect(find.byType(MorphDarkScreen), findsNothing);
    expect(find.text('Tap orb to morph'), findsOneWidget);
  });

  testWidgets(
      'Full upward drag until edge contact triggers once and transitions cleanly in Light & Dark themes',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 884);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    for (final ThemeMode mode in <ThemeMode>[
      ThemeMode.light,
      ThemeMode.dark,
    ]) {
      await tester.pumpWidget(buildSplashApp(themeMode: mode));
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

      // Slow absorption + radial blast ripple (950ms) + reveal (550ms) -> MorphDarkScreen
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.byType(SplashAmberScreen), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 510));
      await tester.pump(const Duration(milliseconds: 560));

      expect(find.byType(MorphDarkScreen), findsOneWidget);
    }
  });

  testWidgets(
      'Quick tap fallback launches morph ball upward over 850ms and runs slow blast before transitioning',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 884);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(buildSplashApp(themeMode: ThemeMode.light));
    await tester.pump(const Duration(milliseconds: 800));

    await tester.tap(find.byType(LiquidOrbCta));
    await tester.pump();
    expect(find.text('Entering workspace...'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 860));
    // Verify slow blast wave holds on Splash before 950ms route hand-off
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.byType(SplashAmberScreen), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 510));
    await tester.pump(const Duration(milliseconds: 560));

    expect(find.byType(MorphDarkScreen), findsOneWidget);
  });
}
