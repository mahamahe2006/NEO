import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/neo_constants.dart';
import '../../../core/routes/app_routes.dart';
import '../../../core/theme/neo_colors.dart';
import '../../../core/theme/theme_provider.dart';
import '../../../services/authentication/auth_service.dart';
import '../../../services/startup/startup_state_service.dart';
import '../../../shared/widgets/neo_emblem_view.dart';
import '../models/chat_models.dart';
import '../providers/chat_provider.dart';
import 'chat_history_list.dart';
import 'history_button.dart';
import 'new_chat_button.dart';

/// ChatGPT-inspired, NEO AI-branded sliding sidebar containing ONLY two
/// primary navigation options: New Chat and History.
class ChatSidebar extends ConsumerStatefulWidget {
  const ChatSidebar({super.key, this.isDocked = false});

  final bool isDocked;

  @override
  ConsumerState<ChatSidebar> createState() => _ChatSidebarState();
}

class _ChatSidebarState extends ConsumerState<ChatSidebar> {
  final TextEditingController _searchController = TextEditingController();
  bool _showSearch = false;
  bool _isSigningOut = false;

  Future<void> _handleSignOut() async {
    if (_isSigningOut) {
      return;
    }
    setState(() => _isSigningOut = true);
    final GoRouter router = GoRouter.of(context);
    final NavigatorState? nav =
        widget.isDocked ? null : Navigator.maybeOf(context);
    final AuthSessionNotifier authNotifier =
        ref.read(authSessionProvider.notifier);
    final StartupStateNotifier startupNotifier =
        ref.read(startupStateProvider.notifier);
    try {
      await startupNotifier.onSignedOut();
      await authNotifier.signOut();
    } finally {
      if (mounted) {
        setState(() => _isSigningOut = false);
      }
    }
    if (nav != null && nav.canPop()) {
      nav.pop();
    }
    router.go(AppRoutes.login);
  }

  @override
  void initState() {
    super.initState();
    _searchController.text = ref.read(chatProvider).searchQuery;
    _showSearch = _searchController.text.isNotEmpty;
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _showRenameDialog(ChatConversation conversation) async {
    final String? nextTitle = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) {
        return _RenameConversationDialog(initialTitle: conversation.title);
      },
    );

    if (nextTitle != null && nextTitle != conversation.title) {
      await ref
          .read(chatProvider.notifier)
          .renameConversation(conversation.id, nextTitle);
    }
  }

  Future<void> _confirmDelete(ChatConversation conversation) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: const Text('Delete conversation?'),
          content: Text(
            'This will permanently remove "${conversation.title}" from your history.',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(dialogContext).colorScheme.error,
                foregroundColor: Theme.of(dialogContext).colorScheme.onError,
              ),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );

    if (confirmed == true) {
      await ref.read(chatProvider.notifier).deleteConversation(conversation.id);
    }
  }

  void _closeIfDrawer() {
    if (!widget.isDocked) {
      Navigator.of(context).pop();
    }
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
    final double drawerWidth = widget.isDocked
        ? 300
        : math.min(316, MediaQuery.sizeOf(context).width * 0.85);

    final Widget panelContent = SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // Sidebar Header: NEO AI logo/wordmark (tappable -> front page) + Search + Lightbulb + Close
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 10, 8),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Tooltip(
                    message: 'Go to Voice Assistant',
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () {
                        _closeIfDrawer();
                        context.push(AppRoutes.voiceOrb);
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 4,
                        ),
                        child: Row(
                          children: <Widget>[
                            const NeoEmblemView(
                              size: 36,
                              imageScale: 1.16,
                              glowIntensity: 0.16,
                              featherEdges: false,
                            ),
                            const SizedBox(width: 10),
                            Flexible(
                              child: Text(
                                NeoConstants.appName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.titleMedium?.copyWith(
                                  letterSpacing: 1.0,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: _showSearch ? 'Hide search' : 'Search conversations',
                  visualDensity: VisualDensity.compact,
                  onPressed: () {
                    setState(() {
                      _showSearch = !_showSearch;
                      if (!_showSearch) {
                        _searchController.clear();
                        ref.read(chatProvider.notifier).setSearchQuery('');
                      }
                    });
                  },
                  icon: Icon(
                    _showSearch
                        ? Icons.search_off_rounded
                        : Icons.search_rounded,
                    size: 20,
                    color: _showSearch
                        ? accentText
                        : colorScheme.onSurfaceVariant,
                  ),
                ),
                IconButton(
                  tooltip: themeMode == ThemeMode.dark
                      ? 'Switch to Light Theme'
                      : 'Switch to Dark Theme',
                  visualDensity: VisualDensity.compact,
                  onPressed: () =>
                      ref.read(themeModeProvider.notifier).toggle(),
                  icon: Icon(
                    isDark
                        ? Icons.lightbulb_rounded
                        : Icons.lightbulb_outline_rounded,
                    size: 20,
                    color: isDark ? colorScheme.primary : colorScheme.onSurface,
                  ),
                ),
                if (!widget.isDocked)
                  IconButton(
                    tooltip: 'Close sidebar',
                    visualDensity: VisualDensity.compact,
                    onPressed: _closeIfDrawer,
                    icon: Icon(
                      Icons.close_rounded,
                      size: 20,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),

          // Strictly ONLY Two Primary Navigation Options: New Chat & History
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                NewChatButton(
                  selected:
                      chatState.selectedSection == ChatNavSection.newChat &&
                          chatState.activeConversationId == null,
                  onTap: () {
                    ref.read(chatProvider.notifier).startNewChat();
                    _closeIfDrawer();
                  },
                ),
                const SizedBox(height: 6),
                HistoryButton(
                  selected: chatState.selectedSection == ChatNavSection.history,
                  count: chatState.conversations.length,
                  onTap: () {
                    ref.read(chatProvider.notifier).selectHistorySection();
                  },
                ),
              ],
            ),
          ),

          // Optional compact history search field
          AnimatedCrossFade(
            duration: const Duration(milliseconds: 180),
            crossFadeState: _showSearch
                ? CrossFadeState.showSecond
                : CrossFadeState.showFirst,
            firstChild: const SizedBox(height: 6),
            secondChild: Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
              child: TextField(
                controller: _searchController,
                onChanged: (String value) =>
                    ref.read(chatProvider.notifier).setSearchQuery(value),
                style: textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurface,
                ),
                decoration: InputDecoration(
                  hintText: 'Search conversations...',
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  prefixIcon: Icon(
                    Icons.search_rounded,
                    size: 18,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  suffixIcon: _searchController.text.isNotEmpty
                      ? IconButton(
                          tooltip: 'Clear search',
                          icon: const Icon(Icons.clear_rounded, size: 16),
                          onPressed: () {
                            _searchController.clear();
                            ref.read(chatProvider.notifier).setSearchQuery('');
                          },
                        )
                      : null,
                ),
              ),
            ),
          ),

          Divider(
            height: 1,
            color: colorScheme.outlineVariant.withValues(alpha: 0.45),
          ),

          // Scrollable Chronological History List
          Expanded(
            child: ChatHistoryList(
              conversations: chatState.filteredConversations,
              activeConversationId: chatState.activeConversationId,
              isLoading: chatState.isLoadingHistory,
              searchQuery: chatState.searchQuery,
              errorMessage: chatState.historyError,
              onSelectConversation: (ChatConversation convo) {
                ref.read(chatProvider.notifier).selectConversation(convo);
                _closeIfDrawer();
              },
              onRenameConversation: _showRenameDialog,
              onDeleteConversation: _confirmDelete,
            ),
          ),

          // Minimal Account Footer
          Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 10, 12),
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(
                  color: colorScheme.outlineVariant.withValues(alpha: 0.45),
                ),
              ),
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () {
                      _closeIfDrawer();
                      context.go(
                        authSession.isAuthenticated
                            ? AppRoutes.profile
                            : AppRoutes.login,
                      );
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        children: <Widget>[
                          const NeoEmblemView(
                            size: 34,
                            imageScale: 1.16,
                            showBorder: false,
                            featherEdges: false,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Text(
                                  authSession.isAuthenticated
                                      ? (authSession.user!.fullName.isNotEmpty
                                          ? authSession.user!.fullName
                                          : authSession.user!.firstName)
                                      : 'Guest Session',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.labelLarge?.copyWith(fontSize: 13),
                                ),
                                Text(
                                  authSession.isAuthenticated
                                      ? authSession.user!.email
                                      : 'Sign in to sync history',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.labelMedium?.copyWith(
                                    fontSize: 11,
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (authSession.isAuthenticated) ...<Widget>[
                  IconButton(
                    tooltip: 'Personal Info',
                    onPressed: () {
                      _closeIfDrawer();
                      context.go(AppRoutes.profile);
                    },
                    icon: Icon(
                      Icons.badge_outlined,
                      size: 19,
                      color: accentText,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Sign Out',
                    onPressed: _isSigningOut ? null : _handleSignOut,
                    icon: Icon(
                      Icons.logout_rounded,
                      size: 19,
                      color: colorScheme.error,
                    ),
                  ),
                ] else
                  TextButton(
                    onPressed: () {
                      _closeIfDrawer();
                      context.go(AppRoutes.login);
                    },
                    child: Text(
                      'Sign In',
                      style: textTheme.labelMedium?.copyWith(
                        color: accentText,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );

    final Color bgColor =
        isDark ? NeoColors.darkSurfaceLow : NeoColors.lightSurfaceLow;

    if (widget.isDocked) {
      return Container(
        width: drawerWidth,
        decoration: BoxDecoration(
          color: bgColor,
          border: Border(
            right: BorderSide(
              color: colorScheme.outlineVariant.withValues(alpha: 0.45),
            ),
          ),
        ),
        child: panelContent,
      );
    }

    return Drawer(
      width: drawerWidth,
      backgroundColor: bgColor,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.horizontal(right: Radius.circular(20)),
      ),
      child: panelContent,
    );
  }
}

class _RenameConversationDialog extends StatefulWidget {
  const _RenameConversationDialog({required this.initialTitle});

  final String initialTitle;

  @override
  State<_RenameConversationDialog> createState() =>
      _RenameConversationDialogState();
}

class _RenameConversationDialogState extends State<_RenameConversationDialog> {
  late final TextEditingController _controller;
  final FocusNode _titleFocusNode = FocusNode();
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialTitle);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          _titleFocusNode.canRequestFocus &&
          _titleFocusNode.context != null) {
        _titleFocusNode.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    _titleFocusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final String candidate = _controller.text.trim();
    if (candidate.isEmpty) {
      setState(() => _errorText = 'Title cannot be empty.');
      return;
    }
    Navigator.pop(context, candidate);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Rename conversation'),
      content: TextField(
        controller: _controller,
        focusNode: _titleFocusNode,
        maxLength: 120,
        decoration: InputDecoration(
          hintText: 'Conversation title',
          errorText: _errorText,
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
