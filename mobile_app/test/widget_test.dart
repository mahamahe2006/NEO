import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:neo_ai/app.dart';

void main() {
  testWidgets(
    'NEO AI splash transitions to Home and navigates all five tabs',
    (WidgetTester tester) async {
      await tester.pumpWidget(const NeoAiApp());

      expect(find.text('NEO AI'), findsOneWidget);
      expect(find.text('Your Personal AI Assistant'), findsOneWidget);

      await tester.pumpAndSettle(const Duration(seconds: 2));

      expect(find.text('How can I help you today?'), findsOneWidget);
      expect(find.text('No conversations yet'), findsOneWidget);

      await tester.tap(find.text('Chat'));
      await tester.pumpAndSettle();
      expect(find.text('Start a conversation'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'Hello NEO');
      await tester.pump();
      await tester.tap(find.byTooltip('Send message'));
      await tester.pump();
      expect(find.text('Checking backend...'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.text('Hello NEO'), findsWidgets);
      expect(find.text('Connection Notice'), findsOneWidget);

      await tester.tap(find.text('Voice'));
      await tester.pumpAndSettle();
      expect(find.text('Voice Ready (Offline)'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.mic_rounded).last);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Listening...'), findsOneWidget);

      await tester.tap(find.text('Stop'));
      await tester.pump();
      expect(find.text('Voice Ready (Offline)'), findsOneWidget);

      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();
      expect(find.text('Hello NEO'), findsWidgets);

      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      expect(find.text('Theme Preference'), findsOneWidget);
      expect(find.text('Privacy & Memory'), findsOneWidget);
    },
  );
}
