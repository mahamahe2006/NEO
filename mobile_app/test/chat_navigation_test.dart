import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:neo_ai/core/theme/neo_theme.dart';
import 'package:neo_ai/core/theme/theme_provider.dart';
import 'package:neo_ai/features/chat/models/chat_models.dart';
import 'package:neo_ai/features/chat/presentation/chat_screen.dart';
import 'package:neo_ai/features/chat/widgets/chat_sidebar.dart';
import 'package:neo_ai/features/chat/widgets/history_button.dart';
import 'package:neo_ai/features/chat/widgets/new_chat_button.dart';
import 'package:neo_ai/services/api/chat_api_service.dart';
import 'package:neo_ai/services/api/dio_client.dart';

class _FakeChatApiService extends ChatApiService {
  _FakeChatApiService() : super(DioClient());

  int _nextId = 100;
  final Map<int, ({ChatConversation convo, List<ChatMessage> msgs})> _db =
      <int, ({ChatConversation convo, List<ChatMessage> msgs})>{};

  void seed(ChatConversation convo, List<ChatMessage> msgs) {
    _db[convo.id] = (convo: convo, msgs: msgs);
  }

  @override
  Future<List<ChatConversation>> listConversations() async =>
      _db.values.map((e) => e.convo).toList();

  @override
  Future<({ChatConversation conversation, List<ChatMessage> messages})?>
      getConversation(int id) async {
    final entry = _db[id];
    if (entry == null) return null;
    return (conversation: entry.convo, messages: entry.msgs);
  }

  @override
  Future<ChatApiResponse> sendMessage(
    String text, {
    int? conversationId,
    List<Map<String, String>> history = const <Map<String, String>>[],
  }) async {
    final DateTime now = DateTime.now();
    final int id = conversationId ?? _nextId++;
    final ChatConversation existing = _db[id]?.convo ??
        ChatConversation(
          id: id,
          title: deriveConversationTitle(text),
          createdAt: now,
          updatedAt: now,
        );
    final List<ChatMessage> msgs = List<ChatMessage>.from(
      _db[id]?.msgs ?? const <ChatMessage>[],
    )
      ..add(ChatMessage(id: now.microsecondsSinceEpoch, role: 'user', content: text, createdAt: now))
      ..add(ChatMessage(id: now.microsecondsSinceEpoch + 1, role: 'assistant', content: 'AI reply: $text', createdAt: now));
    final ChatConversation updated = existing.copyWith(updatedAt: now);
    _db[id] = (convo: updated, msgs: msgs);
    return ChatApiResponse(
      success: true,
      message: 'AI reply: $text',
      conversation: updated,
    );
  }

  @override
  Future<ChatConversation?> renameConversation(int id, String title) async {
    final entry = _db[id];
    if (entry == null) return null;
    final ChatConversation updated = entry.convo.copyWith(title: title);
    _db[id] = (convo: updated, msgs: entry.msgs);
    return updated;
  }

  @override
  Future<bool> deleteConversation(int id) async {
    return _db.remove(id) != null;
  }
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  test('groupConversationsByBucket organizes Today, Yesterday, Previous 7 Days, Older', () {
    final DateTime now = DateTime(2026, 12, 11, 14, 0);
    final List<ChatConversation> sample = <ChatConversation>[
      ChatConversation(id: 1, title: 'Morning plan', createdAt: now, updatedAt: now),
      ChatConversation(
        id: 2,
        title: 'Yesterday notes',
        createdAt: now.subtract(const Duration(days: 1)),
        updatedAt: now.subtract(const Duration(days: 1)),
      ),
      ChatConversation(
        id: 3,
        title: 'Weekly sprint',
        createdAt: now.subtract(const Duration(days: 4)),
        updatedAt: now.subtract(const Duration(days: 4)),
      ),
      ChatConversation(
        id: 4,
        title: 'Archived architecture',
        createdAt: now.subtract(const Duration(days: 18)),
        updatedAt: now.subtract(const Duration(days: 18)),
      ),
    ];

    final grouped = groupConversationsByBucket(sample, now: now);
    expect(grouped[HistoryBucket.today]?.map((c) => c.id), <int>[1]);
    expect(grouped[HistoryBucket.yesterday]?.map((c) => c.id), <int>[2]);
    expect(grouped[HistoryBucket.previous7Days]?.map((c) => c.id), <int>[3]);
    expect(grouped[HistoryBucket.older]?.map((c) => c.id), <int>[4]);
  });

  testWidgets(
    'ChatSidebar has only New Chat & History, supports search, rename, delete, reopen, and Lightbulb theme toggle',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final _FakeChatApiService fakeApi = _FakeChatApiService();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [chatApiServiceProvider.overrideWithValue(fakeApi)],
          child: Consumer(
            builder: (BuildContext context, WidgetRef ref, Widget? _) {
              final ThemeMode mode = ref.watch(themeModeProvider);
              return MaterialApp(
                theme: NeoTheme.lightTheme,
                darkTheme: NeoTheme.darkTheme,
                themeMode: mode,
                home: const ChatScreen(),
              );
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));

      // Send first message -> saves conversation into Today history
      await tester.enterText(
        find.widgetWithText(TextField, 'Ask NEO AI anything...'),
        'Plan my launch',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Send message'));
      await tester.pumpAndSettle();
      expect(find.text('AI reply: Plan my launch'), findsOneWidget);

      // Toggle Dark -> Light via Chat top-bar lightbulb icon
      await tester.tap(find.byTooltip('Switch to Light Theme'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Switch to Dark Theme'), findsOneWidget);

      // Open Sidebar drawer
      await tester.tap(find.byTooltip('Open sidebar'));
      await tester.pumpAndSettle();

      expect(find.byType(ChatSidebar), findsOneWidget);
      expect(find.byType(NewChatButton), findsOneWidget);
      expect(find.byType(HistoryButton), findsOneWidget);

      // Verify zero prohibited ChatGPT extra tabs exist
      for (final String forbidden in <String>[
        'Images',
        'Library',
        'Plugins',
        'Explore',
        'GPTs',
        'Discover',
      ]) {
        expect(find.text(forbidden), findsNothing);
      }

      // First conversation appears under Today in History
      expect(find.text('Today'), findsOneWidget);
      expect(find.text('Plan my launch'), findsWidgets);

      // Tap New Chat -> clears feed to empty welcome view without deleting saved thread
      await tester.tap(find.byType(NewChatButton));
      await tester.pumpAndSettle();
      expect(
        find.text('Start a new conversation by typing or tapping the mic.'),
        findsOneWidget,
      );

      // Send second conversation
      await tester.enterText(
        find.widgetWithText(TextField, 'Ask NEO AI anything...'),
        'Draft email to team',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Send message'));
      await tester.pumpAndSettle();
      expect(find.text('AI reply: Draft email to team'), findsOneWidget);

      // Reopen sidebar, search History, reopen first conversation
      await tester.tap(find.byTooltip('Open sidebar'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Search conversations'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Search conversations...'),
        'launch',
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(ChatSidebar),
          matching: find.text('Plan my launch'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(ChatSidebar),
          matching: find.text('Draft email to team'),
        ),
        findsNothing,
      );

      // Reopen 'Plan my launch' from sidebar tile
      await tester.tap(
        find.descendant(
          of: find.byType(ChatSidebar),
          matching: find.text('Plan my launch'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('AI reply: Plan my launch'), findsOneWidget);

      // Clear search, test Rename & Delete via tile menu
      await tester.tap(find.byTooltip('Open sidebar'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Hide search'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Conversation options').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rename'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Conversation title'),
        'Q1 Launch Roadmap',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Q1 Launch Roadmap'), findsWidgets);

      await tester.tap(find.byTooltip('Conversation options').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Q1 Launch Roadmap'), findsNothing);
    },
  );
}
