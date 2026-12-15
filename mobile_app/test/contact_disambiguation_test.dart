import 'package:flutter/material.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:permission_handler/permission_handler.dart';

import 'package:neo_ai/core/theme/neo_theme.dart';
import 'package:neo_ai/features/chat/presentation/chat_screen.dart';
import 'package:neo_ai/features/chat/widgets/contact_disambiguation_card.dart';
import 'package:neo_ai/features/voice_assistant/presentation/voice_orb_screen.dart';
import 'package:neo_ai/services/api/chat_api_service.dart';
import 'package:neo_ai/services/api/dio_client.dart';
import 'package:neo_ai/services/automation/phone_automation_service.dart';
import 'package:neo_ai/services/neo_action_handler.dart';
import 'package:neo_ai/services/neo_permission_manager.dart';
import 'package:neo_ai/services/voice/voice_service.dart';

class _DisambiguationFakeChatApiService extends ChatApiService {
  _DisambiguationFakeChatApiService() : super(DioClient());

  int chatCalls = 0;
  int agentTurnCalls = 0;

  @override
  Future<ChatApiResponse> sendMessage(
    String text, {
    int? conversationId,
    List<Map<String, String>> history = const <Map<String, String>>[],
  }) async {
    chatCalls++;
    return const ChatApiResponse(
      success: true,
      message: 'Checking your contacts for Maha.',
      action: AgentActionModel(
        name: 'call_phone',
        title: 'Phone Call',
        subtitle: 'Dial Maha',
        payload: <String, dynamic>{'recipient': 'Maha', 'phone': ''},
        requiresApproval: false,
        approvalStatus: 'approved',
        executionStatus: 'queued',
      ),
    );
  }

  @override
  Future<ChatApiResponse> sendAgentTurn(
    String text, {
    List<Map<String, String>> history = const <Map<String, String>>[],
    String language = 'auto',
    String source = 'voice',
  }) async {
    agentTurnCalls++;
    return const ChatApiResponse(
      success: true,
      message: 'Checking your contacts for Maha.',
      spokenReply: 'Checking your contacts for Maha.',
      action: AgentActionModel(
        name: 'call_phone',
        title: 'Phone Call',
        subtitle: 'Dial Maha',
        payload: <String, dynamic>{'recipient': 'Maha', 'phone': ''},
        requiresApproval: false,
        approvalStatus: 'approved',
        executionStatus: 'queued',
      ),
    );
  }
}

class _FakeVoiceService extends VoiceService {
  _FakeVoiceService() : super(PhoneAutomationService());

  final List<String> spokenTexts = <String>[];

  @override
  Future<void> playReplyAudio(
    String text, {
    String? audioBase64,
    String languageCode = 'en-IN',
  }) async {
    spokenTexts.add(text);
  }

  @override
  Future<void> speak(String text, {String languageCode = 'en-IN'}) async {
    spokenTexts.add(text);
  }

  @override
  Future<void> stopListening() async {}
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  NeoPermissionManager grantedPermissions() {
    return NeoPermissionManager(
      overrideSupportedPlatform: true,
      readStatus: (_) async => PermissionStatus.granted,
      requestSingle: (_) async => PermissionStatus.granted,
      requestBatch: (List<Permission> perms) async => <Permission, PermissionStatus>{
        for (final Permission p in perms) p: PermissionStatus.granted,
      },
      openSettings: () async => true,
    );
  }

  List<Contact> sampleContacts() => <Contact>[
        Contact(
          id: 'c-1',
          displayName: 'Maha',
          phones: <Phone>[Phone('+91 90000 11111')],
          emails: <Email>[Email('maha.home@example.com')],
        ),
        Contact(
          id: 'c-2',
          displayName: 'Maha (Clg)',
          phones: <Phone>[Phone('+91 90000 22222')],
          emails: <Email>[Email('maha.clg@example.edu')],
        ),
        Contact(
          id: 'c-3',
          displayName: 'Amma',
          phones: <Phone>[Phone('+91 98765 43210')],
        ),
      ];

  group('NeoActionHandler multi-match contact disambiguation', () {
    test('0 matches returns clear not-found message; 1 match calls immediately',
        () async {
      String? dialedData;
      final NeoActionHandler handler = NeoActionHandler(
        grantedPermissions(),
        overrideAndroidPlatform: true,
        contactsLoader: () async => sampleContacts(),
        intentLauncher: ({
          required String action,
          String? data,
          String? type,
          Map<String, dynamic>? arguments,
        }) async {
          dialedData = data;
          return true;
        },
      );

      final NeoActionResult zero = await handler.executeFromRaw(
        '{"action": "call", "target": "Unknown Person"}',
      );
      expect(zero.executed, isFalse);
      expect(zero.needsDisambiguation, isFalse);
      expect(
        zero.message,
        'I searched your contacts, but could not find anyone named "Unknown Person".',
      );

      final NeoActionResult single = await handler.executeFromRaw(
        '{"action": "call", "target": "Amma"}',
      );
      expect(single.executed, isTrue);
      expect(single.needsDisambiguation, isFalse);
      expect(dialedData, 'tel:+919876543210');
    });

    test('2+ matches for Call, Meeting, and Google Meet prompt without auto-running',
        () async {
      String? launchedAction;
      String? launchedData;
      Map<String, dynamic>? launchedArgs;
      Uri? launchedUri;

      final NeoActionHandler handler = NeoActionHandler(
        grantedPermissions(),
        overrideAndroidPlatform: true,
        contactsLoader: () async => sampleContacts(),
        intentLauncher: ({
          required String action,
          String? data,
          String? type,
          Map<String, dynamic>? arguments,
        }) async {
          launchedAction = action;
          launchedData = data;
          launchedArgs = arguments;
          return true;
        },
        uriLauncher: (Uri uri) async {
          launchedUri = uri;
          return true;
        },
      );

      // Call Maha -> matches both "Maha" & "Maha (Clg)"
      final NeoActionResult callPrompt = await handler.executeFromRaw(
        '{"action": "call", "target": "Maha"}',
      );
      expect(callPrompt.executed, isFalse);
      expect(callPrompt.needsDisambiguation, isTrue);
      expect(callPrompt.contactMatches.length, 2);
      expect(
        callPrompt.message,
        "I found 2 contacts matching 'Maha': Maha, Maha (Clg). Which one would you like me to call?",
      );
      expect(launchedAction, isNull);

      // Resolve choosing "Maha (Clg)" -> fires ACTION_CALL
      final NeoActionResult callExec = await handler.executeWithSelectedContact(
        callPrompt.pendingSelection!,
        callPrompt.contactMatches[1],
      );
      expect(callExec.executed, isTrue);
      expect(launchedAction, 'android.intent.action.CALL');
      expect(launchedData, 'tel:+919000022222');

      // Meeting with Maha -> disambiguates, then inserts email + title
      final NeoActionResult meetingPrompt = await handler.executeFromRaw(
        '{"action": "meeting", "recipient": "Maha", "title": "Project Review"}',
      );
      expect(meetingPrompt.needsDisambiguation, isTrue);
      expect(meetingPrompt.contactMatches.length, 2);

      final NeoActionResult meetingExec =
          await handler.executeWithSelectedContact(
        meetingPrompt.pendingSelection!,
        meetingPrompt.contactMatches[1],
      );
      expect(meetingExec.executed, isTrue);
      expect(launchedAction, 'android.intent.action.INSERT');
      expect(
        launchedArgs?['android.intent.extra.EMAIL'],
        'maha.clg@example.edu',
      );

      // Google Meet with Maha -> disambiguates, then launches Meet
      final NeoActionResult meetPrompt = await handler.executeFromRaw(
        '{"action": "gmeet", "recipient": "Maha"}',
      );
      expect(meetPrompt.needsDisambiguation, isTrue);
      final NeoActionResult meetExec = await handler.executeWithSelectedContact(
        meetPrompt.pendingSelection!,
        meetPrompt.contactMatches[0],
      );
      expect(meetExec.executed, isTrue);
      expect(launchedUri.toString(), 'https://meet.google.com/new');
    });

    test('resolveContactSelectionInput parses names, ordinals, numbers, and Cancel',
        () {
      const List<NeoContactCandidate> candidates = <NeoContactCandidate>[
        NeoContactCandidate(
          id: 'c-1',
          displayName: 'Maha',
          phoneNumber: '+919000011111',
        ),
        NeoContactCandidate(
          id: 'c-2',
          displayName: 'Maha (Clg)',
          phoneNumber: '+919000022222',
        ),
      ];

      expect(
        NeoActionHandler.resolveContactSelectionInput('Maha clg', candidates)
            .selected
            ?.displayName,
        'Maha (Clg)',
      );
      expect(
        NeoActionHandler.resolveContactSelectionInput(
          'the second one',
          candidates,
        ).selected?.displayName,
        'Maha (Clg)',
      );
      expect(
        NeoActionHandler.resolveContactSelectionInput('2', candidates)
            .selected
            ?.displayName,
        'Maha (Clg)',
      );
      expect(
        NeoActionHandler.resolveContactSelectionInput('first', candidates)
            .selected
            ?.displayName,
        'Maha',
      );
      expect(
        NeoActionHandler.resolveContactSelectionInput('Cancel', candidates)
            .isCancel,
        isTrue,
      );
    });
  });

  testWidgets(
    'ChatScreen renders contact picker cards and intercepts both tap and follow-up text/cancel',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      String? dialedData;
      final _DisambiguationFakeChatApiService fakeApi =
          _DisambiguationFakeChatApiService();
      final NeoActionHandler fakeActionHandler = NeoActionHandler(
        grantedPermissions(),
        overrideAndroidPlatform: true,
        contactsLoader: () async => sampleContacts(),
        intentLauncher: ({
          required String action,
          String? data,
          String? type,
          Map<String, dynamic>? arguments,
        }) async {
          dialedData = data;
          return true;
        },
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            chatApiServiceProvider.overrideWithValue(fakeApi),
            neoActionHandlerProvider.overrideWithValue(fakeActionHandler),
          ],
          child: MaterialApp(
            theme: NeoTheme.lightTheme,
            darkTheme: NeoTheme.darkTheme,
            themeMode: ThemeMode.dark,
            home: const ChatScreen(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));

      // Ask to Call Maha -> triggers 2 cards ("Maha" and "Maha (Clg)")
      await tester.enterText(
        find.widgetWithText(TextField, 'Ask NEO AI anything...'),
        'Call Maha',
      );
      await tester.pump(const Duration(milliseconds: 240));
      await tester.tap(find.byTooltip('Send message'));
      await tester.pumpAndSettle();

      expect(find.byType(ContactDisambiguationCard), findsOneWidget);
      expect(find.text('1. Maha'), findsOneWidget);
      expect(find.text('2. Maha (Clg)'), findsOneWidget);
      expect(dialedData, isNull);

      // Tap card "2. Maha (Clg)" -> dials +919000022222 without extra API call
      await tester.tap(find.text('2. Maha (Clg)'));
      await tester.pumpAndSettle();
      expect(dialedData, 'tel:+919000022222');
      expect(find.text('Selected: Maha (Clg)'), findsOneWidget);
      expect(fakeApi.chatCalls, 1);

      // Trigger again -> test conversational follow-up interception ("the second one")
      dialedData = null;
      await tester.enterText(
        find.widgetWithText(TextField, 'Ask NEO AI anything...'),
        'Call Maha again',
      );
      await tester.pump(const Duration(milliseconds: 240));
      await tester.tap(find.byTooltip('Send message'));
      await tester.pumpAndSettle();
      expect(fakeApi.chatCalls, 2);

      await tester.enterText(
        find.widgetWithText(TextField, 'Ask NEO AI anything...'),
        'the second one',
      );
      await tester.pump(const Duration(milliseconds: 240));
      await tester.tap(find.byTooltip('Send message'));
      await tester.pumpAndSettle();

      expect(fakeApi.chatCalls, 2); // Intercepted cleanly, not sent to LLM!
      expect(dialedData, 'tel:+919000022222');
    },
  );

  testWidgets(
    'VoiceOrbScreen renders picker cards and resolves spoken follow-up reply with TTS',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(420, 884);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      String? dialedData;
      final _DisambiguationFakeChatApiService fakeApi =
          _DisambiguationFakeChatApiService();
      final _FakeVoiceService fakeVoice = _FakeVoiceService();
      final NeoActionHandler fakeActionHandler = NeoActionHandler(
        grantedPermissions(),
        overrideAndroidPlatform: true,
        contactsLoader: () async => sampleContacts(),
        intentLauncher: ({
          required String action,
          String? data,
          String? type,
          Map<String, dynamic>? arguments,
        }) async {
          dialedData = data;
          return true;
        },
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            chatApiServiceProvider.overrideWithValue(fakeApi),
            neoActionHandlerProvider.overrideWithValue(fakeActionHandler),
            voiceServiceProvider.overrideWithValue(fakeVoice),
          ],
          child: MaterialApp(
            theme: NeoTheme.lightTheme,
            darkTheme: NeoTheme.darkTheme,
            themeMode: ThemeMode.dark,
            home: const VoiceOrbScreen(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));

      await tester.enterText(
        find.byType(TextField),
        'Call Maha',
      );
      await tester.pump();
      await tester.tap(find.byTooltip('Run voice command'));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(ContactDisambiguationCard), findsOneWidget);
      expect(dialedData, isNull);
      expect(fakeApi.agentTurnCalls, 1);

      // Reply "Maha clg" -> intercepts before general AI turn, places call, speaks TTS
      await tester.ensureVisible(find.byType(TextField));
      await tester.enterText(
        find.byType(TextField),
        'Maha clg',
      );
      await tester.pump();
      await tester.ensureVisible(find.byTooltip('Run voice command'));
      await tester.tap(find.byTooltip('Run voice command'));
      await tester.pump(const Duration(milliseconds: 300));

      expect(fakeApi.agentTurnCalls, 1); // Intercepted before sendAgentTurn!
      expect(dialedData, 'tel:+919000022222');
      expect(fakeVoice.spokenTexts.last, contains('Maha (Clg)'));
    },
  );
}
