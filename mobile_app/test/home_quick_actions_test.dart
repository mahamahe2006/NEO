import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:neo_ai/core/theme/neo_theme.dart';
import 'package:neo_ai/features/home/home_screen.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  Future<void> pumpHomeAtSize(
    WidgetTester tester,
    Size size, {
    double textScale = 1.0,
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
            ),
            child: const Scaffold(body: HomeScreen()),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(tester.takeException(), isNull);
    expect(find.text('Ask NEO anything'), findsOneWidget);
    expect(find.text('Suggested Prompts'), findsOneWidget);
  }

  testWidgets('NEO HomeScreen renders cleanly at mobile width (400x800)',
      (WidgetTester tester) async {
    await pumpHomeAtSize(tester, const Size(400, 800));
  });

  testWidgets('NEO HomeScreen renders cleanly at tablet width (525x800) light theme',
      (WidgetTester tester) async {
    await pumpHomeAtSize(
      tester,
      const Size(525, 800),
      themeMode: ThemeMode.light,
    );
  });

  testWidgets('NEO HomeScreen renders cleanly at 360px with 1.25x scaled text',
      (WidgetTester tester) async {
    await pumpHomeAtSize(tester, const Size(360, 640), textScale: 1.25);
  });
}
