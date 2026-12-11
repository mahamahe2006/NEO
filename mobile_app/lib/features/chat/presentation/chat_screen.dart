import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/neo_constants.dart';
import '../../../core/routes/app_routes.dart';
import '../../../core/theme/neo_colors.dart';
import '../../../services/api/chat_api_service.dart';
import '../../../shared/widgets/neo_brand_pill.dart';
import '../../../shared/widgets/neo_emblem_view.dart';
import '../../../shared/widgets/neo_scaffold_frame.dart';

class _PlaceRecommendation {
  const _PlaceRecommendation({
    required this.name,
    required this.distance,
    required this.rating,
    required this.icon,
  });

  final String name;
  final String distance;
  final String rating;
  final IconData icon;
}

class _ChatEntry {
  const _ChatEntry({
    required this.text,
    required this.isUser,
    this.isNotice = false,
    this.places = const <_PlaceRecommendation>[],
  });

  final String text;
  final bool isUser;
  final bool isNotice;
  final List<_PlaceRecommendation> places;
}

/// Figma AI Assistant Chat screen (`19:1428` Dark & `22:238` Wabi Light)
/// wired to the PHP `/api/chat` backend.
class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key});

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  final List<_ChatEntry> _messages = <_ChatEntry>[
    const _ChatEntry(
      text: 'Hi Alex! How may I help you today?',
      isUser: false,
    ),
    const _ChatEntry(
      text: 'Find me a 5-star coffee near me.',
      isUser: true,
    ),
    const _ChatEntry(
      text: 'Sure! Here are some great coffee shops near you.',
      isUser: false,
      places: <_PlaceRecommendation>[
        _PlaceRecommendation(
          name: 'Brew & Co.',
          distance: '0.4 km',
          rating: '4.8',
          icon: Icons.coffee_rounded,
        ),
        _PlaceRecommendation(
          name: 'Green Leaf Café',
          distance: '1.2 km',
          rating: '4.5',
          icon: Icons.local_cafe_rounded,
        ),
      ],
    ),
    const _ChatEntry(
      text: 'What type of coffee do you prefer?\nEspresso, latte, or something else?',
      isUser: false,
    ),
  ];

  bool _isSending = false;

  @override
  void dispose() {
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _sendMessage([String? presetText]) async {
    final String text = (presetText ?? _inputController.text).trim();
    if (text.isEmpty || _isSending) {
      return;
    }

    final List<Map<String, String>> history = _messages
        .where((_ChatEntry entry) => !entry.isNotice && entry.text.trim().isNotEmpty)
        .skip(_messages.length > 13 ? _messages.length - 13 : 0)
        .map((_ChatEntry entry) => <String, String>{
              'role': entry.isUser ? 'user' : 'assistant',
              'content': entry.text,
            })
        .toList();

    if (presetText == null) {
      _inputController.clear();
    }
    setState(() {
      _messages.add(_ChatEntry(text: text, isUser: true));
      _isSending = true;
    });
    _scrollToBottom();

    final ChatApiResponse reply = await ref
        .read(chatApiServiceProvider)
        .sendMessage(text, history: history);
    if (!mounted) {
      return;
    }

    setState(() {
      _isSending = false;
      _messages.add(
        _ChatEntry(
          text: reply.message,
          isUser: false,
          isNotice: !reply.success,
        ),
      );
    });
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
    final Color accentText = NeoColors.accentTextFor(context);

    return NeoScaffoldFrame(
      useWarmLightGradient: true,
      padding: const EdgeInsets.symmetric(
        horizontal: NeoConstants.pageMargin,
        vertical: NeoConstants.gutterMd,
      ),
      child: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(bottom: NeoConstants.gutterMd),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                NeoCircleIconButton(
                  icon: Icons.menu_rounded,
                  tooltip: 'Back to home',
                  onPressed: () => context.go(AppRoutes.splashAmber),
                ),
                Text(NeoConstants.appName, style: textTheme.titleMedium),
                NeoCircleIconButton(
                  icon: Icons.graphic_eq_rounded,
                  tooltip: 'Switch to voice mode',
                  iconColor: accentText,
                  onPressed: () => context.go(AppRoutes.voiceOrb),
                ),
              ],
            ),
          ),
          Divider(
            height: 1,
            color: colorScheme.outlineVariant.withValues(alpha: 0.5),
          ),
          Expanded(
            child: ListView.builder(
              controller: _scrollController,
              padding: const EdgeInsets.symmetric(
                vertical: NeoConstants.gutterMd,
              ),
              itemCount: _messages.length + (_isSending ? 1 : 0),
              itemBuilder: (BuildContext context, int index) {
                if (index == _messages.length) {
                  return Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(
                      children: <Widget>[
                        const NeoEmblemView(
                          size: 34,
                          glowIntensity: 0.12,
                          showBorder: true,
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: colorScheme.surface,
                              borderRadius: const BorderRadius.only(
                                topLeft: Radius.circular(24),
                                topRight: Radius.circular(24),
                                bottomRight: Radius.circular(24),
                                bottomLeft: Radius.circular(8),
                              ),
                              border: Border.all(
                                color: colorScheme.outlineVariant
                                    .withValues(alpha: 0.55),
                              ),
                            ),
                            child: Text(
                              'Connecting to PHP backend...',
                              style: textTheme.bodySmall,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }

                final _ChatEntry entry = _messages[index];
                if (entry.isUser) {
                  return Align(
                    alignment: Alignment.centerRight,
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 14),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      constraints: const BoxConstraints(maxWidth: 280),
                      decoration: BoxDecoration(
                        color: colorScheme.surfaceContainerHigh,
                        borderRadius: const BorderRadius.only(
                          topLeft: Radius.circular(24),
                          topRight: Radius.circular(24),
                          bottomLeft: Radius.circular(24),
                          bottomRight: Radius.circular(8),
                        ),
                        border: Border.all(
                          color: accentText.withValues(alpha: 0.72),
                        ),
                      ),
                      child: Text(
                        entry.text,
                        style: textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurface,
                        ),
                      ),
                    ),
                  );
                }

                return Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: <Widget>[
                          const NeoEmblemView(
                            size: 34,
                            glowIntensity: 0.12,
                            showBorder: true,
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: colorScheme.surface,
                                borderRadius: const BorderRadius.only(
                                  topLeft: Radius.circular(24),
                                  topRight: Radius.circular(24),
                                  bottomRight: Radius.circular(24),
                                  bottomLeft: Radius.circular(8),
                                ),
                                border: Border.all(
                                  color: entry.isNotice
                                      ? colorScheme.error
                                          .withValues(alpha: 0.45)
                                      : colorScheme.outlineVariant
                                          .withValues(alpha: 0.55),
                                ),
                              ),
                              child: Text(
                                entry.text,
                                style: textTheme.bodySmall?.copyWith(
                                  color: entry.isNotice
                                      ? colorScheme.error
                                      : colorScheme.onSurface,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (entry.places.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 10),
                        Padding(
                          padding: const EdgeInsets.only(left: 42),
                          child: Row(
                            children: entry.places.map((_PlaceRecommendation p) {
                              final bool isLast = p == entry.places.last;
                              return Expanded(
                                child: Padding(
                                  padding: EdgeInsets.only(
                                    right: isLast ? 0 : 8,
                                  ),
                                  child: InkWell(
                                    onTap: () => _sendMessage(
                                      'Tell me about ${p.name}',
                                    ),
                                    borderRadius: BorderRadius.circular(16),
                                    child: Container(
                                      padding: const EdgeInsets.all(9),
                                      decoration: BoxDecoration(
                                        color: colorScheme.surfaceContainerLow,
                                        borderRadius: BorderRadius.circular(16),
                                        border: Border.all(
                                          color: colorScheme.outlineVariant
                                              .withValues(alpha: 0.7),
                                        ),
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: <Widget>[
                                          Container(
                                            height: 82,
                                            width: double.infinity,
                                            decoration: BoxDecoration(
                                              color: colorScheme
                                                  .surfaceContainerLowest,
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                            ),
                                            child: Center(
                                              child: Icon(
                                                p.icon,
                                                size: 26,
                                                color: accentText
                                                    .withValues(alpha: 0.55),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(height: 8),
                                          Text(
                                            p.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: textTheme.labelMedium
                                                ?.copyWith(
                                              color: colorScheme.onSurface,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          const SizedBox(height: 3),
                                          Row(
                                            mainAxisAlignment:
                                                MainAxisAlignment.spaceBetween,
                                            children: <Widget>[
                                              Flexible(
                                                child: Text(
                                                  p.distance,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: textTheme.labelMedium
                                                      ?.copyWith(
                                                    color: colorScheme
                                                        .onSurfaceVariant,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 4),
                                              Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: <Widget>[
                                                  Icon(
                                                    Icons.star_rounded,
                                                    size: 14,
                                                    color: colorScheme.primary,
                                                  ),
                                                  const SizedBox(width: 2),
                                                  Text(
                                                    p.rating,
                                                    style: textTheme.labelMedium
                                                        ?.copyWith(
                                                      color:
                                                          colorScheme.onSurface,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
          ),
          Container(
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              color: colorScheme.surface,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: colorScheme.outlineVariant.withValues(alpha: 0.7),
              ),
            ),
            child: Row(
              children: <Widget>[
                SizedBox(
                  width: 44,
                  height: 44,
                  child: IconButton(
                    tooltip: 'Attach file',
                    onPressed: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'File uploads activate when backend storage is connected.',
                          ),
                        ),
                      );
                    },
                    icon: Icon(
                      Icons.attach_file_rounded,
                      size: 20,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                Expanded(
                  child: TextField(
                    controller: _inputController,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _sendMessage(),
                    style: textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurface,
                    ),
                    decoration: const InputDecoration(
                      hintText: 'Type your message...',
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: EdgeInsets.symmetric(horizontal: 6),
                    ),
                  ),
                ),
                Material(
                  color: colorScheme.primary,
                  shape: const CircleBorder(),
                  child: InkWell(
                    onTap: _isSending ? null : _sendMessage,
                    customBorder: const CircleBorder(),
                    child: Tooltip(
                      message: 'Send message',
                      child: SizedBox(
                        width: 44,
                        height: 44,
                        child: Icon(
                          Icons.send_rounded,
                          size: 20,
                          color: colorScheme.onPrimary,
                        ),
                      ),
                    ),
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
