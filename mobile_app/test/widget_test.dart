import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:neo_ai/app.dart';
import 'package:neo_ai/models/health_status.dart';
import 'package:neo_ai/services/api_service.dart';

class _FakeApiService extends ApiService {
  const _FakeApiService(this.result);

  final HealthCheckResult result;

  @override
  Future<HealthCheckResult> checkHealth([String? baseUrl]) async {
    await Future<void>.delayed(const Duration(milliseconds: 50));
    return result;
  }

  @override
  Future<String> sendChatMessage({
    required String message,
    required List<Map<String, String>> history,
    String? baseUrl,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 60));
    return 'Vanakkam! Reply to: $message';
  }
}

void main() {
  testWidgets(
    'NEO AI splash transitions to Home, checks health, chats, and navigates all tabs',
    (WidgetTester tester) async {
      const HealthCheckResult healthy = HealthCheckResult(
        state: BackendHealthState.healthy,
        serverStatus: 'healthy',
        databaseStatus: 'connected',
        statusCode: 200,
        message: 'PHP backend and MySQL database are connected.',
      );

      await tester.pumpWidget(
        const NeoAiApp(apiService: _FakeApiService(healthy)),
      );

      expect(find.text('NEO AI'), findsOneWidget);
      expect(find.text('Your Personal AI Assistant'), findsOneWidget);

      await tester.pumpAndSettle(const Duration(seconds: 2));

      expect(find.text('Backend & Database Status'), findsOneWidget);
      expect(find.text('Server: healthy • DB: connected'), findsOneWidget);
      expect(find.text('How can I help you today?'), findsOneWidget);
      expect(find.text('No conversations yet'), findsOneWidget);

      await tester.tap(find.text('Chat'));
      await tester.pumpAndSettle();
      expect(find.text('Start a conversation'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'Hello NEO');
      await tester.pump();
      await tester.tap(find.byTooltip('Send message'));
      await tester.pump();
      expect(find.text('NEO AI is thinking...'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();
      expect(find.text('Hello NEO'), findsWidgets);
      expect(find.text('Vanakkam! Reply to: Hello NEO'), findsOneWidget);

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
      expect(find.text('Backend Server URL'), findsOneWidget);
    },
  );
}
