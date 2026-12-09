import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:neo_ai/core/constants/app_constants.dart';
import 'package:neo_ai/core/theme/app_theme.dart';
import 'package:neo_ai/providers/app_state_provider.dart';
import 'package:neo_ai/screens/home/home_screen.dart';

void main() {
  Future<void> pumpHomeAtSize(
    WidgetTester tester,
    Size size, {
    double textScale = 1.0,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final AppStateController controller = AppStateController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: MediaQuery(
          data: MediaQueryData(
            size: size,
            textScaler: TextScaler.linear(textScale),
          ),
          child: Scaffold(
            body: HomeScreen(controller: controller),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    for (final action in AppConstants.quickActions) {
      expect(find.text(action.title), findsOneWidget);
      expect(find.text(action.subtitle), findsOneWidget);
    }
  }

  testWidgets('HomeScreen quick actions do not overflow at mobile width (400x800)',
      (WidgetTester tester) async {
    await pumpHomeAtSize(tester, const Size(400, 800));
  });

  testWidgets('HomeScreen quick actions do not overflow at 4-column breakpoint (525x800)',
      (WidgetTester tester) async {
    await pumpHomeAtSize(tester, const Size(525, 800));
  });

  testWidgets('HomeScreen quick actions do not overflow at 360px with scaled text',
      (WidgetTester tester) async {
    await pumpHomeAtSize(tester, const Size(360, 640), textScale: 1.25);
  });
}
