import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:neo_ai/app.dart';
import 'package:neo_ai/features/voice/voice_screen.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets(
    'NEO full UI flow: Splash -> Onboarding -> Login -> 5 tabs -> Chat -> Voice',
    (WidgetTester tester) async {
      await tester.pumpWidget(const ProviderScope(child: NeoAiApp()));

      // Splash screen shows NEO branding
      expect(find.text('NEO'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1300));
      await tester.pumpAndSettle();

      // Onboarding screen
      expect(find.text('Think, search, and act with NEO'), findsOneWidget);
      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();

      // Login screen -> Continue in Local UI Preview
      expect(find.text('Welcome to NEO'), findsOneWidget);
      await tester.ensureVisible(find.text('Continue in Local UI Preview'));
      await tester.tap(find.text('Continue in Local UI Preview'));
      await tester.pumpAndSettle();

      // Home tab
      expect(find.text('Ask NEO anything'), findsOneWidget);

      // Search tab
      await tester.tap(find.text('Search'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Smart Search'), findsOneWidget);

      // Automations tab (all 10 categories)
      await tester.tap(find.text('Automations'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Automation Center'), findsOneWidget);
      expect(find.text('Google Meet'), findsOneWidget);

      // History tab
      await tester.tap(find.text('History'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('No conversation history yet'), findsOneWidget);

      // Profile tab
      await tester.tap(find.text('Profile'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Profile & Settings'), findsOneWidget);

      // Back to Home -> launch Voice screen -> test 6 voice state previews
      await tester.tap(find.text('Home'));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.byTooltip('Voice Assistant'));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(VoiceScreen), findsOneWidget);
      expect(find.text('Idle — Ready'), findsOneWidget);

      await tester.ensureVisible(find.text('Processing'));
      await tester.tap(find.text('Processing'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Processing speech...'), findsOneWidget);

      await tester.ensureVisible(find.text('Speaking'));
      await tester.tap(find.text('Speaking'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Speaking response...'), findsOneWidget);

      await tester.ensureVisible(find.text('Stop'));
      await tester.tap(find.text('Stop'));
      await tester.pumpAndSettle();
      expect(find.text('Idle — Ready'), findsOneWidget);

      // Navigate back to Home -> open Conversation -> send Weather prompt to verify SmartWidget
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Open Conversation'));
      await tester.tap(find.text('Open Conversation'));
      await tester.pumpAndSettle();
      expect(find.text('Start a conversation with NEO'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, 'Message NEO...'),
        'Check weather today',
      );
      await tester.pump();
      await tester.tap(find.byTooltip('Send message'));
      await tester.pumpAndSettle();
      expect(find.text('Weather'), findsOneWidget);
      expect(find.text('Not Connected'), findsOneWidget);
    },
  );
}
