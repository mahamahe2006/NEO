import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/neo_constants.dart';
import '../../core/router/neo_router.dart';
import '../../core/theme/neo_spacing.dart';
import '../../shared/providers/neo_providers.dart';
import '../../shared/widgets/neo_empty_state.dart';
import '../../shared/widgets/neo_skeleton.dart';
import '../smart_widgets/smart_widget_models.dart';
import '../smart_widgets/smart_widget_renderer.dart';

/// Perplexity-inspired AI Smart Search screen distinguishing retrieved sources
/// from AI summaries, without fabricating URLs or citations.
class SmartSearchScreen extends ConsumerStatefulWidget {
  const SmartSearchScreen({super.key});

  @override
  ConsumerState<SmartSearchScreen> createState() => _SmartSearchScreenState();
}

class _SmartSearchScreenState extends ConsumerState<SmartSearchScreen> {
  final TextEditingController _searchController = TextEditingController();

  static const List<String> _suggestions = <String>[
    'Search the latest AI developments and explain in Tamil',
    'Compare Qwen2.5 7B vs 14B for local mobile assistant tasks',
    'Recent Flutter Material 3 accessibility best practices',
  ];

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _triggerSearch(String query) {
    _searchController.text = query;
    _searchController.selection = TextSelection.collapsed(offset: query.length);
    ref.read(searchProvider.notifier).runSearch(query);
  }

  void _showFiltersSheet(SearchState search) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Search Filters',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Sort by'),
                  subtitle: Text(search.sortFilter),
                  trailing: SegmentedButton<String>(
                    segments: const <ButtonSegment<String>>[
                      ButtonSegment<String>(
                        value: 'Relevance',
                        label: Text('Relevance'),
                      ),
                      ButtonSegment<String>(
                        value: 'Latest',
                        label: Text('Latest'),
                      ),
                    ],
                    selected: <String>{search.sortFilter},
                    onSelectionChanged: (Set<String> s) {
                      ref
                          .read(searchProvider.notifier)
                          .setFilters(sortFilter: s.first);
                      Navigator.pop(sheetContext);
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final SearchState search = ref.watch(searchProvider);
    final TextTheme textTheme = Theme.of(context).textTheme;

    return SafeArea(
      child: ListView(
        padding: NeoSpacing.pagePadding,
        children: <Widget>[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Text('Smart Search', style: textTheme.headlineSmall),
              IconButton(
                tooltip: 'Search filters',
                onPressed: () => _showFiltersSheet(search),
                icon: const Icon(Icons.tune_rounded),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _searchController,
            textInputAction: TextInputAction.search,
            onSubmitted: (String value) =>
                ref.read(searchProvider.notifier).runSearch(value),
            decoration: InputDecoration(
              hintText: 'Ask anything or search with citations...',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: IconButton(
                tooltip: 'Run search',
                onPressed: () => ref
                    .read(searchProvider.notifier)
                    .runSearch(_searchController.text),
                icon: const Icon(Icons.arrow_forward_rounded),
              ),
            ),
          ),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: SearchCategory.values.map((SearchCategory cat) {
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(cat.label),
                    selected: search.category == cat,
                    onSelected: (_) =>
                        ref.read(searchProvider.notifier).selectCategory(cat),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 18),
          if (search.isSearching) ...<Widget>[
            Text('Searching "${search.query}"...', style: textTheme.titleMedium),
            const SizedBox(height: 12),
            const NeoSkeletonCard(),
            const SizedBox(height: 10),
            const NeoSkeletonCard(),
          ] else if (search.hasSearched) ...<Widget>[
            Text(
              'Query (${search.category.label}): "${search.query}"',
              style: textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            SmartWidgetRenderer(
              data: SearchWidgetData(
                isConnected: false,
                query: search.query,
                unconnectedReason:
                    'No live search API is connected yet. NEO distinguishes retrieved web sources from AI summaries and never invents citations or URLs.',
              ),
              onConnectTap: () => context.go(NeoRoutes.automations),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () {
                ref.read(chatProvider.notifier).startNewConversation();
                ref.read(chatProvider.notifier).submitMessage(search.query);
                context.push(NeoRoutes.chat);
              },
              icon: const Icon(Icons.chat_outlined, size: 18),
              label: const Text('Continue in Conversation'),
            ),
          ] else ...<Widget>[
            if (search.recentSearches.isNotEmpty) ...<Widget>[
              Text('Recent Searches', style: textTheme.titleMedium),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: search.recentSearches.map((String q) {
                  return ActionChip(
                    avatar: const Icon(Icons.history_rounded, size: 16),
                    label: Text(q),
                    onPressed: () => _triggerSearch(q),
                  );
                }).toList(),
              ),
              const SizedBox(height: 18),
            ],
            Text('Try Asking NEO', style: textTheme.titleMedium),
            const SizedBox(height: 10),
            ..._suggestions.map((String s) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Card(
                  child: ListTile(
                    leading: const Icon(Icons.travel_explore_rounded),
                    title: Text(s),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => _triggerSearch(s),
                  ),
                ),
              );
            }),
            const SizedBox(height: 8),
            NeoEmptyState(
              icon: Icons.verified_outlined,
              title: 'Citation-First AI Search',
              description:
                  'Retrieved sources and AI-generated explanations are strictly separated once your backend Search API is connected.',
              actionLabel: 'Configure Search API',
              onAction: () => context.go(NeoRoutes.automations),
            ),
          ],
        ],
      ),
    );
  }
}
