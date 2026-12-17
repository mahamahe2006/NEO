import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:neo_ai/core/theme/neo_theme.dart';
import 'package:neo_ai/features/chat/presentation/chat_screen.dart';
import 'package:neo_ai/features/voice_assistant/presentation/voice_orb_screen.dart';
import 'package:neo_ai/features/voice_assistant/widgets/voice_transcript_review_card.dart';
import 'package:neo_ai/services/api/chat_api_service.dart';
import 'package:neo_ai/services/api/dio_client.dart';
import 'package:neo_ai/services/api/permission_service.dart';
import 'package:neo_ai/services/automation/phone_automation_service.dart';
import 'package:neo_ai/services/voice/voice_service.dart';

class _TestVoiceService extends VoiceService {
  _TestVoiceService() : super(PhoneAutomationService());

  int startListeningCalls = 0;
  int stopListeningCalls = 0;
  int cancelListeningCalls = 0;
  int stopSpeakingCalls = 0;
  bool blockStartListening = false;

  void Function(String text, bool isFinal)? _onTranscript;
  void Function(String status)? _onStatus;
  void Function(String error)? _onError;
  Completer<void>? speakCompleter;

  @override
  Future<bool> startListening({
    required NeoVoiceLocale locale,
    required void Function(String text, bool isFinal) onTranscript,
    void Function(String status)? onStatus,
    void Function(String error)? onError,
  }) async {
    startListeningCalls++;
    _onTranscript = onTranscript;
    _onStatus = onStatus;
    _onError = onError;
    if (blockStartListening) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    return true;
  }

  @override
  Future<void> stopListening() async {
    stopListeningCalls++;
  }

  @override
  Future<void> cancelListening() async {
    cancelListeningCalls++;
  }

  @override
  Future<void> playReplyAudio(
    String text, {
    String? audioBase64,
    String languageCode = 'en-IN',
  }) async {
    if (speakCompleter != null && !speakCompleter!.isCompleted) {
      await speakCompleter!.future;
    }
  }

  @override
  Future<void> stopSpeaking() async {
    stopSpeakingCalls++;
    if (speakCompleter != null && !speakCompleter!.isCompleted) {
      speakCompleter!.complete();
    }
  }

  void emitTranscript(String words, {bool isFinal = false}) {
    _onTranscript?.call(words, isFinal);
  }

  void emitStatus(String status) {
    _onStatus?.call(status);
  }

  void emitError(String error) {
    _onError?.call(error);
  }
}

class _TestChatApiService extends ChatApiService {
  _TestChatApiService() : super(DioClient());

  final List<String> sentPrompts = <String>[];

  @override
  Future<ChatApiResponse> sendAgentTurn(
    String text, {
    List<Map<String, String>> history = const <Map<String, String>>[],
    String language = 'auto',
    String source = 'voice',
  }) async {
    sentPrompts.add(text);
    return ChatApiResponse(
      success: true,
      message: 'Executed: $text',
      spokenReply: 'Executed $text',
    );
  }

  @override
  Future<ChatApiResponse> sendMessage(
    String text, {
    int? conversationId,
    List<Map<String, String>> history = const <Map<String, String>>[],
  }) async {
    sentPrompts.add(text);
    return ChatApiResponse(
      success: true,
      message: 'Chat reply: $text',
      spokenReply: 'Chat reply $text',
    );
  }
}

class _TestPermissionService extends PermissionService {
  _TestPermissionService({required this.result});

  MicPermissionResult result;
  int openSettingsCalls = 0;

  @override
  Future<MicPermissionResult> requestMicrophone() async => result;

  @override
  Future<bool> openSettings() async {
    openSettingsCalls++;
    return true;
  }
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  Widget wrapScreen({
    required _TestVoiceService voiceService,
    required _TestChatApiService chatApi,
    required _TestPermissionService permissionService,
  }) {
    return ProviderScope(
      overrides: [
        voiceServiceProvider.overrideWithValue(voiceService),
        chatApiServiceProvider.overrideWithValue(chatApi),
        permissionServiceProvider.overrideWithValue(permissionService),
      ],
      child: MaterialApp(
        theme: NeoTheme.lightTheme,
        darkTheme: NeoTheme.darkTheme,
        themeMode: ThemeMode.dark,
        home: const VoiceOrbScreen(),
      ),
    );
  }

  testWidgets(
      'Review & edit misheard transcript before sending; Auto 2.5s cancels on edit',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 884);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final _TestVoiceService voice = _TestVoiceService();
    final _TestChatApiService chat = _TestChatApiService();
    final _TestPermissionService perm =
        _TestPermissionService(result: MicPermissionResult.granted);

    await tester.pumpWidget(
      wrapScreen(voiceService: voice, chatApi: chat, permissionService: perm),
    );
    await tester.pump(const Duration(milliseconds: 200));

    // Tap start listening
    await tester.tap(find.byTooltip('Start voice assistant'));
    await tester.pump();
    expect(voice.startListeningCalls, 1);

    // Emit partial + final misheard words -> MUST NOT auto-execute backend!
    voice.emitTranscript('Call');
    await tester.pump();
    expect(find.byType(VoiceTranscriptReviewCard), findsOneWidget);
    voice.emitTranscript('Call Rama', isFinal: true);
    await tester.pump();

    // Auto 3s is active by default -> progress bar starts immediately,
    // without calling backend at 0s
    expect(chat.sentPrompts, isEmpty);
    expect(find.text('Auto 3s'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('voice_transcript_editor')),
      findsOneWidget,
    );

    // Fix misheard "Call Rama" -> "Call Ram" (automatically cancels 3s countdown)
    await tester.enterText(
      find.byKey(const ValueKey<String>('voice_transcript_editor')),
      'Call Ram',
    );
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsNothing);

    // Waiting > 3s after editing MUST NOT auto-send until user taps Send
    await tester.pump(const Duration(seconds: 3));
    expect(chat.sentPrompts, isEmpty);

    await tester.ensureVisible(find.text('Send'));
    await tester.tap(find.text('Send'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(chat.sentPrompts, <String>['Call Ram']);

    // Next turn: Auto 3s is still active; tapping Edit cancels countdown cleanly
    await tester.tap(find.byTooltip('Start voice assistant'));
    await tester.pump();
    voice.emitTranscript('Call Maha', isFinal: true);
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);

    await tester.ensureVisible(find.text('Edit'));
    await tester.tap(find.text('Edit'));
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await tester.pump(const Duration(seconds: 3));
    expect(chat.sentPrompts, <String>['Call Ram']);

    // Re-record restarts listening cleanly
    await tester.ensureVisible(find.text('Re-record'));
    await tester.tap(find.text('Re-record'));
    await tester.pump();
    expect(voice.startListeningCalls, 3);

    // Untouched for 3s -> automatically sends without manual Send!
    voice.emitTranscript('Set alarm 7 AM', isFinal: true);
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 3100));
    await tester.pump(const Duration(milliseconds: 150));
    expect(chat.sentPrompts.last, 'Set alarm 7 AM');
  });

  testWidgets(
      'Pause preserves partial words and Resume appends new words cleanly',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 884);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final _TestVoiceService voice = _TestVoiceService();
    final _TestChatApiService chat = _TestChatApiService();
    final _TestPermissionService perm =
        _TestPermissionService(result: MicPermissionResult.granted);

    await tester.pumpWidget(
      wrapScreen(voiceService: voice, chatApi: chat, permissionService: perm),
    );
    await tester.pump(const Duration(milliseconds: 200));

    await tester.tap(find.byTooltip('Start voice assistant'));
    await tester.pump();
    voice.emitTranscript('Open Google Meet');
    await tester.pump();

    // Tap Pause button while speaking
    await tester.ensureVisible(
      find.byKey(const ValueKey<String>('voice_pause_button')),
    );
    await tester.tap(find.byKey(const ValueKey<String>('voice_pause_button')));
    await tester.pump();

    expect(voice.stopListeningCalls, greaterThanOrEqualTo(1));
    expect(chat.sentPrompts, isEmpty);
    expect(find.text('Resume'), findsOneWidget);

    // Tap Resume -> appends new speech onto preserved prefix
    await tester.ensureVisible(find.text('Resume'));
    await tester.tap(find.text('Resume'));
    await tester.pump();
    voice.emitTranscript('with Priya', isFinal: true);
    await tester.pump();

    final TextFormField editor = tester.widget<TextFormField>(
      find.byKey(const ValueKey<String>('voice_transcript_editor')),
    );
    expect(editor.controller?.text, 'Open Google Meet with Priya');
  });

  testWidgets(
      'Speaking state supports Stop and Speak Now barge-in interruption',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 884);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final _TestVoiceService voice = _TestVoiceService();
    final _TestChatApiService chat = _TestChatApiService();
    final _TestPermissionService perm =
        _TestPermissionService(result: MicPermissionResult.granted);

    await tester.pumpWidget(
      wrapScreen(voiceService: voice, chatApi: chat, permissionService: perm),
    );
    await tester.pump(const Duration(milliseconds: 200));

    // Hold speaking open with a completer
    voice.speakCompleter = Completer<void>();
    await tester.enterText(find.byType(TextField).first, 'Explain quantum physics');
    await tester.pump();
    await tester.tap(find.byTooltip('Run voice command'));
    await tester.pump();

    expect(
      find.byKey(const ValueKey<String>('voice_stop_tts_button')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('voice_interrupt_tts_button')),
      findsOneWidget,
    );

    // Tap Stop -> halts TTS & returns to Idle
    await tester.tap(find.byKey(const ValueKey<String>('voice_stop_tts_button')));
    await tester.pump();
    expect(voice.stopSpeakingCalls, 1);
    expect(find.text('Stopped. Tap mic to talk'), findsOneWidget);

    // Speak again -> tap Speak Now barge-in -> stops TTS & starts mic immediately
    voice.speakCompleter = Completer<void>();
    await tester.enterText(find.byType(TextField).first, 'Tell me a story');
    await tester.pump();
    await tester.tap(find.byTooltip('Run voice command'));
    await tester.pump();

    await tester.tap(
      find.byKey(const ValueKey<String>('voice_interrupt_tts_button')),
    );
    await tester.pump();
    expect(voice.stopSpeakingCalls, greaterThanOrEqualTo(2));
    expect(voice.startListeningCalls, 1);
  });

  testWidgets(
      'Handles denied mic permission (Open Settings), silence/no_match, and app backgrounding',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 884);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final _TestVoiceService voice = _TestVoiceService();
    final _TestChatApiService chat = _TestChatApiService();
    final _TestPermissionService perm =
        _TestPermissionService(result: MicPermissionResult.permanentlyDenied);

    await tester.pumpWidget(
      wrapScreen(voiceService: voice, chatApi: chat, permissionService: perm),
    );
    await tester.pump(const Duration(milliseconds: 200));

    // Permission denied -> shows Open Settings CTA
    await tester.tap(find.byTooltip('Start voice assistant'));
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('voice_open_settings_btn')),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('voice_open_settings_btn')),
    );
    await tester.pump();
    expect(perm.openSettingsCalls, 1);

    // Grant mic -> test error_no_match recovery
    perm.result = MicPermissionResult.granted;
    await tester.tap(find.byTooltip('Start voice assistant'));
    await tester.pump();
    voice.emitError('error_no_match');
    await tester.pump();
    expect(
      find.text("Didn't catch that — tap mic to try again"),
      findsOneWidget,
    );

    // App backgrounded / incoming call during active listening stops speech cleanly
    await tester.tap(find.byTooltip('Start voice assistant'));
    await tester.pump();
    voice.emitTranscript('Call Amma');
    await tester.pump();

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(voice.stopListeningCalls, greaterThanOrEqualTo(1));
    expect(voice.stopSpeakingCalls, greaterThanOrEqualTo(1));
  });

  testWidgets(
      'ChatScreen mic waits 3s and auto-sends cleanly unless user taps Edit or edits text',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 884);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final _TestVoiceService voice = _TestVoiceService();
    final _TestChatApiService chat = _TestChatApiService();
    final _TestPermissionService perm =
        _TestPermissionService(result: MicPermissionResult.granted);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          voiceServiceProvider.overrideWithValue(voice),
          chatApiServiceProvider.overrideWithValue(chat),
          permissionServiceProvider.overrideWithValue(perm),
        ],
        child: MaterialApp(
          theme: NeoTheme.lightTheme,
          darkTheme: NeoTheme.darkTheme,
          themeMode: ThemeMode.light,
          home: const ChatScreen(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));

    // Tap Mic button -> emit final misheard transcript -> shows 3s banner
    await tester.tap(find.byTooltip('Voice input'));
    await tester.pump();
    voice.emitTranscript('Call Rama', isFinal: true);
    await tester.pump();

    expect(
      find.byKey(const ValueKey<String>('chat_voice_autosend_banner')),
      findsOneWidget,
    );
    expect(chat.sentPrompts, isEmpty);

    // Tap Edit -> cancels 3s auto-send so user can fix text before sending
    await tester.tap(find.text('Edit'));
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('chat_voice_autosend_banner')),
      findsNothing,
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Ask NEO AI anything...'),
      'Call Ram',
    );
    await tester.pump(const Duration(seconds: 3));
    expect(chat.sentPrompts, isEmpty);

    await tester.tap(find.byTooltip('Send message'));
    await tester.pumpAndSettle();
    expect(chat.sentPrompts, <String>['Call Ram']);

    // Clear focus, record again, leave untouched for 3s -> auto-sends!
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    await tester.tap(find.byTooltip('Voice input'));
    await tester.pump();
    voice.emitTranscript('Check weather today', isFinal: true);
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('chat_voice_autosend_banner')),
      findsOneWidget,
    );

    await tester.pump(const Duration(milliseconds: 3100));
    await tester.pumpAndSettle();
    expect(chat.sentPrompts, <String>['Call Ram', 'Check weather today']);
  });
}
