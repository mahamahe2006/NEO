import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:neo_ai/core/theme/neo_theme.dart';
import 'package:neo_ai/features/chat/models/chat_models.dart';
import 'package:neo_ai/features/chat/presentation/chat_screen.dart';
import 'package:neo_ai/features/chat/widgets/chat_input_bar.dart';
import 'package:neo_ai/services/api/chat_api_service.dart';
import 'package:neo_ai/services/api/dio_client.dart';

class _DelayedChatApiService extends ChatApiService {
  _DelayedChatApiService() : super(DioClient());

  int sendCalls = 0;
  Completer<ChatApiResponse>? pendingCompleter;
  bool cancelled = false;

  @override
  void cancelActiveTurn() {
    cancelled = true;
    final Completer<ChatApiResponse>? c = pendingCompleter;
    if (c != null && !c.isCompleted) {
      c.complete(
        const ChatApiResponse(
          success: false,
          isCancelled: true,
          message: 'Generation stopped.',
        ),
      );
    }
  }

  @override
  Future<ChatApiResponse> sendMessage(
    String text, {
    int? conversationId,
    List<Map<String, String>> history = const <Map<String, String>>[],
  }) {
    sendCalls++;
    final Completer<ChatApiResponse> completer = Completer<ChatApiResponse>();
    pendingCompleter = completer;
    if (!delayResponses) {
      completer.complete(
        ChatApiResponse(
          success: true,
          message: 'Reply #$sendCalls for: $text',
        ),
      );
    }
    return completer.future;
  }

  bool delayResponses = false;
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets(
    'ChatInputBar AnimatedSwitcher switches Mic -> Send -> Stop and shows/removes attachment preview',
    (WidgetTester tester) async {
      final TextEditingController controller = TextEditingController();
      addTearDown(controller.dispose);

      List<ChatAttachment> attachments = <ChatAttachment>[];
      bool isSending = false;
      int stopCount = 0;

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (BuildContext context, StateSetter setState) {
            return MaterialApp(
              theme: NeoTheme.lightTheme,
              darkTheme: NeoTheme.darkTheme,
              themeMode: ThemeMode.dark,
              home: Scaffold(
                body: Align(
                  alignment: Alignment.bottomCenter,
                  child: ChatInputBar(
                    controller: controller,
                    isSending: isSending,
                    attachments: attachments,
                    onRemoveAttachment: (String id) {
                      setState(() {
                        attachments = attachments
                            .where((ChatAttachment a) => a.id != id)
                            .toList();
                      });
                    },
                    onAddPressed: () {
                      setState(() {
                        attachments = const <ChatAttachment>[
                          ChatAttachment(
                            id: 'doc-1',
                            name: 'quarterly_report.pdf',
                            kind: ChatAttachmentKind.document,
                            sizeBytes: 4096,
                          ),
                        ];
                      });
                    },
                    onSend: () => setState(() => isSending = true),
                    onVoicePressed: () {},
                    onStop: () {
                      stopCount++;
                      setState(() => isSending = false);
                    },
                  ),
                ),
              ),
            );
          },
        ),
      );

      // Empty text & no attachments -> shows Mic button
      expect(find.byIcon(Icons.mic_rounded), findsOneWidget);
      expect(find.byIcon(Icons.arrow_upward_rounded), findsNothing);

      // Attach file via '+' button -> preview chip appears & Send arrow appears beside constant Mic
      await tester.tap(find.byIcon(Icons.add_rounded));
      await tester.pumpAndSettle();
      expect(find.text('quarterly_report.pdf'), findsOneWidget);
      expect(find.byIcon(Icons.mic_rounded), findsOneWidget);
      expect(find.byIcon(Icons.arrow_upward_rounded), findsOneWidget);

      // Remove attachment via [x] -> Mic stays constant & Send disappears
      await tester.tap(find.byTooltip('Remove quarterly_report.pdf'));
      await tester.pumpAndSettle();
      expect(find.text('quarterly_report.pdf'), findsNothing);
      expect(find.byIcon(Icons.mic_rounded), findsOneWidget);
      expect(find.byIcon(Icons.arrow_upward_rounded), findsNothing);

      // Type text -> Mic stays constant AND Send arrow appears -> Press Enter -> auto-sends -> morphs to Stop
      await tester.enterText(
        find.widgetWithText(TextField, 'Ask NEO AI anything...'),
        'Summarize my schedule',
      );
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.mic_rounded), findsOneWidget);
      expect(find.byIcon(Icons.arrow_upward_rounded), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.stop_rounded), findsOneWidget);

      await tester.tap(find.byTooltip('Stop generating'));
      await tester.pumpAndSettle();
      expect(stopCount, 1);

      // Test soft keyboard Send action as well
      await tester.enterText(
        find.widgetWithText(TextField, 'Ask NEO AI anything...'),
        'Check mobile send action',
      );
      await tester.pumpAndSettle();
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.stop_rounded), findsOneWidget);
    },
  );

  testWidgets(
    'ChatScreen shows quick chips, + modal options, AI Model Settings switch/clear, Stop, Copy & Regenerate',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      String? copiedClipboardText;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform,
              (MethodCall methodCall) async {
        if (methodCall.method == 'Clipboard.setData') {
          copiedClipboardText =
              (methodCall.arguments as Map<dynamic, dynamic>)['text'] as String?;
        }
        return null;
      });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null),
      );

      final _DelayedChatApiService fakeApi = _DelayedChatApiService();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [chatApiServiceProvider.overrideWithValue(fakeApi)],
          child: MaterialApp(
            theme: NeoTheme.lightTheme,
            darkTheme: NeoTheme.darkTheme,
            themeMode: ThemeMode.dark,
            home: const ChatScreen(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));

      // Verify empty-state quick-action chips
      expect(find.text('📞 Call a contact'), findsOneWidget);
      expect(find.text('⏰ Set an alarm'), findsOneWidget);
      expect(find.text('📅 Schedule Meet'), findsOneWidget);
      expect(find.text('📄 Summarize a file'), findsOneWidget);

      // Tap Call chip -> prefills input
      await tester.tap(find.text('📞 Call a contact'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, 'Call '), findsOneWidget);
      await tester.enterText(
        find.byType(TextField),
        '',
      );
      await tester.pumpAndSettle();

      // Open '+' bottom sheet and verify all 3 options
      await tester.tap(find.byIcon(Icons.add_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Upload Document (PDF / TXT / DOC)'), findsOneWidget);
      expect(find.text('Upload Photo / Camera'), findsOneWidget);
      expect(find.text('AI Model Settings'), findsOneWidget);

      // Open AI Model Settings -> select model -> verify top badge -> clear/remove model
      await tester.tap(find.text('AI Model Settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Qwen 3 Reasoning'));
      await tester.pumpAndSettle();
      expect(find.text('Qwen 3 Reasoning'), findsOneWidget);

      await tester.tap(find.text('Qwen 3 Reasoning'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove Active Model (Use Server Default)'));
      await tester.pumpAndSettle();
      expect(find.text('Qwen 3 Reasoning'), findsNothing);

      // Send a message, test Copy & Regenerate bubble actions
      await tester.enterText(
        find.widgetWithText(TextField, 'Ask NEO AI anything...'),
        'Explain quantum computing',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Send message'));
      await tester.pumpAndSettle();
      expect(find.text('Reply #1 for: Explain quantum computing'), findsOneWidget);

      await tester.tap(find.byTooltip('Copy response'));
      await tester.pumpAndSettle();
      expect(copiedClipboardText, 'Reply #1 for: Explain quantum computing');
      expect(find.text('Copied to clipboard'), findsOneWidget);

      await tester.tap(find.byTooltip('Regenerate response'));
      await tester.pumpAndSettle();
      expect(find.text('Reply #2 for: Explain quantum computing'), findsOneWidget);

      // Test Stop generation while turn is in flight
      fakeApi.delayResponses = true;
      await tester.enterText(
        find.widgetWithText(TextField, 'Ask NEO AI anything...'),
        'Write a long essay',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Send message'));
      await tester.pump(const Duration(milliseconds: 240));
      expect(find.byTooltip('Stop generating'), findsOneWidget);

      await tester.tap(find.byTooltip('Stop generating'));
      await tester.pumpAndSettle();
      expect(fakeApi.cancelled, isTrue);
      expect(find.text('Generation stopped.'), findsOneWidget);
    },
  );
}
