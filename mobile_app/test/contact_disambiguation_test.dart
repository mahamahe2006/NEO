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

    test(
        'matches emoji contacts cleanly and strips emojis from TTS/display labels',
        () async {
      String? dialedData;
      final NeoActionHandler handler = NeoActionHandler(
        grantedPermissions(),
        overrideAndroidPlatform: true,
        contactsLoader: () async => <Contact>[
          Contact(
            id: 'e-1',
            displayName: 'Ram 💼',
            phones: <Phone>[Phone('+91 98888 77777')],
          ),
          Contact(
            id: 'e-2',
            displayName: '🌸',
            phones: <Phone>[Phone('+91 97777 66666')],
          ),
        ],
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

      final NeoActionResult ramCall = await handler.executeFromRaw(
        '{"action": "call", "target": "Ram"}',
      );
      expect(ramCall.executed, isTrue);
      expect(ramCall.needsDisambiguation, isFalse);
      expect(dialedData, 'tel:+919888877777');
      expect(ramCall.message, 'Calling Ram (+919888877777)...');

      expect(NeoActionHandler.cleanDisplayName('Maha 🌸'), 'Maha');
      expect(NeoActionHandler.cleanDisplayName('🌸'), '🌸');
    });

    test(
        'deduplicates identical normalized phone numbers across accounts and within one contact',
        () async {
      final List<String?> dialedNumbers = <String?>[];
      final NeoActionHandler sameNumberAcrossAccounts = NeoActionHandler(
        grantedPermissions(),
        overrideAndroidPlatform: true,
        contactsLoader: () async => <Contact>[
          Contact(
            id: 's-1',
            displayName: 'Maha 🌸',
            phones: <Phone>[Phone('09876543210')],
          ),
          Contact(
            id: 's-2',
            displayName: 'Maha',
            phones: <Phone>[Phone('+91 98765-43210')],
            emails: <Email>[Email('maha@example.com')],
          ),
        ],
        intentLauncher: ({
          required String action,
          String? data,
          String? type,
          Map<String, dynamic>? arguments,
        }) async {
          dialedNumbers.add(data);
          return true;
        },
      );

      final NeoContactLookupResult mergedLookup =
          await sameNumberAcrossAccounts.searchContacts(
        'Maha',
        requireEmailOrPhone: true,
      );
      expect(mergedLookup.matches.length, 1);
      expect(mergedLookup.matches.first.displayName, 'Maha');
      expect(mergedLookup.matches.first.email, 'maha@example.com');
      expect(mergedLookup.matches.first.phoneNumber, '+919876543210');

      final NeoActionResult singleCall = await sameNumberAcrossAccounts.executeFromRaw(
        '{"action": "call", "target": "Maha"}',
      );
      expect(singleCall.executed, isTrue);
      expect(singleCall.needsDisambiguation, isFalse);
      expect(dialedNumbers.last, 'tel:+919876543210');

      // Single contact storing identical phone numbers in multiple formats.
      final NeoActionHandler singleContactMultiFormat = NeoActionHandler(
        grantedPermissions(),
        overrideAndroidPlatform: true,
        contactsLoader: () async => <Contact>[
          Contact(
            id: 's-3',
            displayName: 'Amma ❤️',
            phones: <Phone>[
              Phone('9876543210'),
              Phone('09876543210'),
              Phone('+91 98765-43210'),
            ],
          ),
        ],
        intentLauncher: ({
          required String action,
          String? data,
          String? type,
          Map<String, dynamic>? arguments,
        }) async {
          dialedNumbers.add(data);
          return true;
        },
      );

      final NeoActionResult ammaCall =
          await singleContactMultiFormat.executeFromRaw(
        '{"action": "call", "target": "Amma"}',
      );
      expect(ammaCall.executed, isTrue);
      expect(ammaCall.needsDisambiguation, isFalse);
      expect(ammaCall.message, 'Calling Amma (+919876543210)...');
    });

    test(
        'only disambiguates when 2+ distinct phone numbers or Meet emails exist',
        () async {
      final NeoActionHandler handler = NeoActionHandler(
        grantedPermissions(),
        overrideAndroidPlatform: true,
        contactsLoader: () async => <Contact>[
          Contact(
            id: 'd-1',
            displayName: 'Maha 🌸',
            phones: <Phone>[Phone('09000011111')],
          ),
          Contact(
            id: 'd-2',
            displayName: 'Maha',
            phones: <Phone>[Phone('+91 90000-11111')],
          ),
          Contact(
            id: 'd-3',
            displayName: 'Maha (Clg) 🎓',
            phones: <Phone>[Phone('+91 90000-22222')],
          ),
          Contact(
            id: 'g-1',
            displayName: 'Priya',
            emails: <Email>[Email('priya@example.com')],
          ),
          Contact(
            id: 'g-2',
            displayName: 'Priya ✨',
            emails: <Email>[Email('PRIYA@EXAMPLE.COM')],
          ),
        ],
        uriLauncher: (_) async => true,
      );

      final NeoActionResult callPrompt = await handler.executeFromRaw(
        '{"action": "call", "target": "Maha"}',
      );
      expect(callPrompt.needsDisambiguation, isTrue);
      expect(callPrompt.contactMatches.length, 2);
      expect(
        callPrompt.contactMatches.map((NeoContactCandidate c) => c.displayName),
        <String>['Maha', 'Maha (Clg)'],
      );
      expect(
        callPrompt.message,
        "I found 2 contacts matching 'Maha': Maha, Maha (Clg). Which one would you like me to call?",
      );

      // Same email across synced Google contacts -> collapses to 1 Meet launch.
      final NeoActionResult meetSingle = await handler.executeFromRaw(
        '{"action": "gmeet", "recipient": "Priya"}',
      );
      expect(meetSingle.executed, isTrue);
      expect(meetSingle.needsDisambiguation, isFalse);
    });

    test(
        'handles Tamil names with emojis, malformed phones, single-contact multi-numbers, and partial/exact merge',
        () async {
      final List<String?> dialed = <String?>[];
      final NeoActionHandler handler = NeoActionHandler(
        grantedPermissions(),
        overrideAndroidPlatform: true,
        contactsLoader: () async => <Contact>[
          Contact(
            id: 't-1',
            displayName: 'அம்மா ❤️',
            phones: <Phone>[
              Phone('--'), // ignored invalid short entry
              Phone('+91 94444 12345'),
            ],
          ),
          Contact(
            id: 'm-1',
            displayName: 'My Friend Maha 🌸',
            phones: <Phone>[Phone('09000033333')],
          ),
          Contact(
            id: 'm-2',
            displayName: 'Maha',
            phones: <Phone>[Phone('+91 90000-33333')],
            emails: <Email>[Email('maha.clean@example.com')],
          ),
          Contact(
            id: 'k-1',
            displayName: 'Karthik 💼',
            phones: <Phone>[
              Phone('+91 91111 00001'),
              Phone('+91 91111 00002'),
            ],
          ),
        ],
        intentLauncher: ({
          required String action,
          String? data,
          String? type,
          Map<String, dynamic>? arguments,
        }) async {
          dialed.add(data);
          return true;
        },
      );

      // Tamil combining marks (\p{M}) match cleanly and strip emojis for TTS.
      final NeoActionResult tamilCall = await handler.executeFromRaw(
        '{"action": "call", "target": "அம்மா"}',
      );
      expect(tamilCall.executed, isTrue);
      expect(tamilCall.needsDisambiguation, isFalse);
      expect(dialed.last, 'tel:+919444412345');
      expect(tamilCall.message, 'Calling அம்மா (+919444412345)...');

      // Partial ("My Friend Maha 🌸") + exact ("Maha") sharing 9000033333 collapse to 1.
      final NeoActionResult mergedCall = await handler.executeFromRaw(
        '{"action": "call", "target": "Maha"}',
      );
      expect(mergedCall.executed, isTrue);
      expect(mergedCall.needsDisambiguation, isFalse);
      expect(mergedCall.message, 'Calling Maha (+919000033333)...');

      // Single contact storing 2 distinct phone numbers prompts disambiguation cleanly.
      final NeoActionResult karthikPrompt = await handler.executeFromRaw(
        '{"action": "call", "target": "Karthik"}',
      );
      expect(karthikPrompt.needsDisambiguation, isTrue);
      expect(karthikPrompt.contactMatches.length, 2);
      expect(
        karthikPrompt.contactMatches
            .map((NeoContactCandidate c) => c.phoneNumber)
            .toList(),
        <String>['+919111100001', '+919111100002'],
      );
      expect(
        karthikPrompt.contactMatches.first.displayName,
        'Karthik',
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
