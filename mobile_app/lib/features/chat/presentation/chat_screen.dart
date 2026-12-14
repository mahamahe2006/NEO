import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/neo_constants.dart';
import '../../../core/routes/app_routes.dart';
import '../../../core/theme/neo_colors.dart';
import '../../../core/theme/theme_provider.dart';
import '../../../services/authentication/auth_service.dart';
import '../../../shared/widgets/neo_brand_pill.dart';
import '../../../shared/widgets/neo_emblem_view.dart';
import '../../../shared/widgets/neo_scaffold_frame.dart';
import '../providers/chat_provider.dart';
import '../widgets/chat_input_bar.dart';
import '../widgets/chat_message_bubble.dart';
import '../widgets/chat_sidebar.dart';

/// NEO AI Chat screen featuring a ChatGPT-style sliding conversation drawer,
/// clean New Chat welcome screen, lightbulb Dark/Light theme switcher,
/// animated message bubbles, typing indicator, and real PHP/MySQL history.
class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key});

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  bool _desktopSidebarOpen = true;

  @override
  void dispose() {
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _handleSend([String? presetText]) async {
    final String raw = presetText ?? _inputController.text;
    if (raw.trim().isEmpty) {
      return;
    }
    if (presetText == null) {
      _inputController.clear();
    }
    await ref.read(chatProvider.notifier).sendMessage(raw);
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final ThemeMode themeMode = ref.watch(themeModeProvider);
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color accentText = NeoColors.accentTextFor(context);

    final ChatState chatState = ref.watch(chatProvider);
    final AuthSession authSession = ref.watch(authSessionProvider);
    final String activeTitle =
        chatState.activeConversation?.title ?? NeoConstants.appName;

    ref.listen<int>(
      chatProvider.select((ChatState s) => s.activeMessages.length),
      (int? prev, int next) {
        if (next > (prev ?? 0)) {
          _scrollToBottom();
        }
      },
    );

    final double screenWidth = MediaQuery.sizeOf(context).width;
    final bool isLaptop = NeoBreakpoints.isLaptop(screenWidth);

    final Widget chatMainWorkspace = DecoratedBox(
      decoration: BoxDecoration(
        color: isDark ? NeoColors.darkBackground : null,
        gradient: isDark
            ? null
            : const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[
                  NeoColors.lightBackground,
                  NeoColors.lightBackground,
                  NeoColors.lightBackgroundWarmBottom,
                ],
                stops: <double>[0.0, 0.55, 1.0],
              ),
      ),
      child: SafeArea(
        bottom: false,
        child: SizedBox.expand(
          child: Column(
            children: <Widget>[
              // Full-width Top Bar: Sidebar Button | Conversation Title | Lightbulb & New Chat
              Padding(
                padding: EdgeInsets.fromLTRB(
                  isLaptop ? 24 : 16,
                  10,
                  isLaptop ? 24 : 16,
                  10,
                ),
                child: Row(
                  children: <Widget>[
                    NeoCircleIconButton(
                      icon: isLaptop && _desktopSidebarOpen
                          ? Icons.menu_open_rounded
                          : Icons.menu_rounded,
                      tooltip: isLaptop ? 'Toggle sidebar' : 'Open sidebar',
                      onPressed: () {
                        if (isLaptop) {
                          setState(
                            () => _desktopSidebarOpen = !_desktopSidebarOpen,
                          );
                        } else {
                          _scaffoldKey.currentState?.openDrawer();
                        }
                      },
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        activeTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    _ThemeLightButton(
                      isDark: isDark,
                      tooltip: themeMode == ThemeMode.dark
                          ? 'Switch to Light Theme'
                          : 'Switch to Dark Theme',
                      onTap: () =>
                          ref.read(themeModeProvider.notifier).toggle(),
                    ),
                    const SizedBox(width: 8),
                    NeoCircleIconButton(
                      icon: Icons.edit_note_rounded,
                      tooltip: 'New chat',
                      iconColor: accentText,
                      onPressed: () =>
                          ref.read(chatProvider.notifier).startNewChat(),
                    ),
                  ],
                ),
              ),

              Divider(
                height: 1,
                color: colorScheme.outlineVariant.withValues(alpha: 0.45),
              ),

              // Conversation Feed or Empty New Chat Welcome View
              Expanded(
                child: LayoutBuilder(
                  builder: (BuildContext context, BoxConstraints feedBounds) {
                    final double feedSidePad = feedBounds.maxWidth > 820
                        ? (feedBounds.maxWidth - 820) / 2 + 18
                        : 18;
                    return AnimatedSwitcher(
                      duration: const Duration(milliseconds: 200),
                      child: chatState.isLoadingConversation &&
                              chatState.activeMessages.isEmpty
                          ? Center(
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                                color: colorScheme.primary,
                              ),
                            )
                          : chatState.activeMessages.isEmpty
                              ? _NewChatWelcomeView(
                                  userName: authSession.isAuthenticated
                                      ? authSession.user!.firstName
                                      : null,
                                  onQuickPrompt: (String prompt) =>
                                      _handleSend(prompt),
                                )
                              : ListView.builder(
                                  key: ValueKey<int?>(
                                    chatState.activeConversationId,
                                  ),
                                  controller: _scrollController,
                                  padding: EdgeInsets.symmetric(
                                    horizontal: feedSidePad,
                                    vertical: 16,
                                  ),
                                  itemCount: chatState.activeMessages.length +
                                      (chatState.isSending ? 1 : 0),
                                  itemBuilder:
                                      (BuildContext context, int index) {
                                    if (index ==
                                        chatState.activeMessages.length) {
                                      return const _TypingStatusRow();
                                    }
                                    return ChatMessageBubble(
                                      message: chatState.activeMessages[index],
                                    );
                                  },
                                ),
                    );
                  },
                ),
              ),

              // Unified Message Input Bar (centered max 860 on large screens)
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 860),
                  child: ChatInputBar(
                    controller: _inputController,
                    isSending: chatState.isSending,
                    onSend: _handleSend,
                    onVoicePressed: () => context.push(AppRoutes.voiceOrb),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return Scaffold(
      key: _scaffoldKey,
      drawer: isLaptop ? null : const ChatSidebar(),
      body: isLaptop
          ? Row(
              children: <Widget>[
                if (_desktopSidebarOpen) const ChatSidebar(isDocked: true),
                Expanded(child: chatMainWorkspace),
              ],
            )
          : chatMainWorkspace,
    );
  }
}

class _ThemeLightButton extends StatelessWidget {
  const _ThemeLightButton({
    required this.isDark,
    required this.tooltip,
    required this.onTap,
  });

  final bool isDark;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: colorScheme.surface,
      shape: CircleBorder(
        side: BorderSide(
          color: isDark
              ? colorScheme.primary.withValues(alpha: 0.55)
              : colorScheme.outlineVariant,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Tooltip(
          message: tooltip,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Icon(
              isDark
                  ? Icons.lightbulb_rounded
                  : Icons.lightbulb_outline_rounded,
              size: 19,
              color: isDark ? colorScheme.primary : colorScheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}

class _NewChatWelcomeView extends StatelessWidget {
  const _NewChatWelcomeView({
    required this.userName,
    required this.onQuickPrompt,
  });

  final String? userName;
  final ValueChanged<String> onQuickPrompt;

  static const List<String> _starterPrompts = <String>[
    'Summarize my day and top priorities',
    'Draft a clear follow-up message',
    'Explain a complex topic simply',
  ];

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final Color accentText = NeoColors.accentTextFor(context);

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const NeoEmblemView(
              size: 78,
              glowIntensity: 0.22,
              showBorder: false,
              featherEdges: true,
            ),
            const SizedBox(height: 18),
            Text.rich(
              TextSpan(
                text: userName != null ? 'Hi $userName, ' : 'How can ',
                style: textTheme.headlineMedium,
                children: <InlineSpan>[
                  TextSpan(
                    text: userName != null ? 'how can NEO help?' : 'NEO AI help?',
                    style: textTheme.headlineMedium?.copyWith(
                      fontStyle: FontStyle.italic,
                      color: accentText,
                    ),
                  ),
                ],
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'Start a new conversation by typing or tapping the mic.',
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 22),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: _starterPrompts.map((String prompt) {
                return ActionChip(
                  label: Text(
                    prompt,
                    style: textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurface,
                    ),
                  ),
                  backgroundColor: colorScheme.surfaceContainerLow,
                  side: BorderSide(
                    color: colorScheme.outlineVariant.withValues(alpha: 0.7),
                  ),
                  shape: const StadiumBorder(),
                  onPressed: () => onQuickPrompt(prompt),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }
}

class _TypingStatusRow extends StatelessWidget {
  const _TypingStatusRow();

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: <Widget>[
          const NeoEmblemView(
            size: 32,
            glowIntensity: 0.12,
            showBorder: false,
            featherEdges: true,
          ),
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: colorScheme.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: colorScheme.outlineVariant.withValues(alpha: 0.55),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: colorScheme.primary,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  'NEO AI is thinking...',
                  style: textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
