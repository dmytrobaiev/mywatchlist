import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_discover_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_media.dart';
import 'package:mywatchlist/widgets/Anilist/explore/anilist_explore_categories.dart';
import 'package:mywatchlist/widgets/Anilist/explore/anilist_explore_sections.dart' show AnilistSeasonPicker;
import 'package:mywatchlist/widgets/Anilist/explore/anilist_explore_ui.dart';
import 'package:mywatchlist/widgets/Anilist/search/anilist_result_tiles.dart';
import 'package:mywatchlist/widgets/Anilist/search/anilist_search_history.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';

/// What the autocomplete knows right now: the first titles (or people) matching [query].
@immutable
class AnilistSuggestions {
  final String query;
  final List<AnilistSearchMedia> items;
  final List<AnilistSearchHit> hits;
  final bool loading;

  const AnilistSuggestions({this.query = '', this.items = const [], this.hits = const [], this.loading = false});

  static const idle = AnilistSuggestions();

  bool get isActive => query.isNotEmpty;
  bool get isEmpty => items.isEmpty && hits.isEmpty;
}

/// The search screen before a search, MyAnimeList's `SearchHomeView`: the autocomplete while
/// typing, the recent searches, the recently opened anime and manga, the season picker, then
/// the anime and manga rankings as picture cards (each opens its list). Nothing here asks
/// AniList anything: the history is on the device and the cards are bundled.
class AnilistSearchHomeView extends StatelessWidget {
  final AnilistSearchHistory history;
  final ValueListenable<AnilistSuggestions> suggestions;

  /// Runs [query] as typed (a past search, "Search for").
  final ValueChanged<String> onQuery;

  /// A title was picked (suggestion or recent).
  final void Function(AnilistMedia media) onOpen;

  /// Test hook of the season picker and the seasonal rankings.
  final DateTime Function()? now;

  const AnilistSearchHomeView({
    super.key,
    required this.history,
    required this.suggestions,
    required this.onQuery,
    required this.onOpen,
    this.now,
  });

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      key: const PageStorageKey('alx-search-home'),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        _SuggestionsSliver(suggestions: suggestions, onQuery: onQuery, onOpen: onOpen),
        _QueriesSliver(history: history, onQuery: onQuery),
        _RecentSliver(history: history, category: 'anime', onOpen: onOpen),
        _RecentSliver(history: history, category: 'manga', onOpen: onOpen),
        _Header.sliver(S.current.Srch_By_Season),
        SliverToBoxAdapter(child: AnilistSeasonPicker(now: now)),
        _Header.sliver(S.current.Srch_Anime_Categories),
        SliverToBoxAdapter(child: AnilistRankingsRow(category: 'anime', now: now)),
        _Header.sliver(S.current.Srch_Manga_Categories),
        SliverToBoxAdapter(child: AnilistRankingsRow(category: 'manga', now: now)),
        const SliverToBoxAdapter(child: SizedBox(height: 80)),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  final String title;
  final VoidCallback? onClear;

  const _Header(this.title, {this.onClear});

  static Widget sliver(String title, {VoidCallback? onClear}) =>
      SliverToBoxAdapter(child: _Header(title, onClear: onClear));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(kAnilistExplorePadding, 24, kAnilistExplorePadding, 8),
      child: Row(
        children: [
          Expanded(child: Text(title, style: theme.textTheme.titleLarge)),
          if (onClear != null)
            TextButton(
              onPressed: onClear,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(S.current.Srch_Clear),
            ),
        ],
      ),
    );
  }
}

class _SuggestionsSliver extends StatelessWidget {
  final ValueListenable<AnilistSuggestions> suggestions;
  final ValueChanged<String> onQuery;
  final void Function(AnilistMedia media) onOpen;

  const _SuggestionsSliver({required this.suggestions, required this.onQuery, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AnilistSuggestions>(
      valueListenable: suggestions,
      builder: (context, state, _) {
        if (!state.isActive) return const SliverToBoxAdapter(child: SizedBox.shrink());
        final theme = Theme.of(context);
        return SliverMainAxisGroup(
          slivers: [
            _Header.sliver(S.current.Srch_Suggestions),
            SliverToBoxAdapter(
              child: ListTile(
                key: const ValueKey('alx-search-for'),
                dense: true,
                leading: const Icon(Icons.search_rounded),
                title: Text(S.current.Srch_Search_For(state.query)),
                trailing: state.loading
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : null,
                onTap: () => onQuery(state.query),
              ),
            ),
            SliverList.builder(
              itemCount: state.items.length,
              itemBuilder: (context, i) => _SuggestionTile(item: state.items[i], onOpen: onOpen),
            ),
            SliverFixedExtentList.builder(
              itemExtent: AnilistHitRow.height,
              itemCount: state.hits.length,
              itemBuilder: (context, i) => AnilistHitRow(hit: state.hits[i]),
            ),
            if (!state.loading && state.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Text(
                    S.current.Srch_No_Suggestions,
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _SuggestionTile extends StatelessWidget {
  final AnilistSearchMedia item;
  final void Function(AnilistMedia media) onOpen;

  const _SuggestionTile({required this.item, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final m = item.media;
    return InkWell(
      key: ValueKey('alx-suggestion-${m.id}'),
      onTap: () => onOpen(m),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        child: Row(
          children: [
            AppImage(
              url: m.coverUrl,
              width: 40,
              height: 56,
              borderRadius: BorderRadius.circular(6),
              placeholderColor: theme.colorScheme.surfaceContainerHigh,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(m.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
                  const SizedBox(height: 2),
                  Text(
                    anilistTypeLine(item),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            if (item.score != null) ...[
              const SizedBox(width: 8),
              AnilistScoreLabel(score: item.score!),
            ],
          ],
        ),
      ),
    );
  }
}

class _QueriesSliver extends StatelessWidget {
  final AnilistSearchHistory history;
  final ValueChanged<String> onQuery;

  const _QueriesSliver({required this.history, required this.onQuery});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<String>>(
      valueListenable: history.queries,
      builder: (context, queries, _) {
        if (queries.isEmpty) return const SliverToBoxAdapter(child: SizedBox.shrink());
        final muted = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.5);
        return SliverMainAxisGroup(
          slivers: [
            _Header.sliver(S.current.Srch_History, onClear: history.clearQueries),
            SliverList.builder(
              itemCount: queries.length,
              itemBuilder: (context, i) {
                final query = queries[i];
                return ListTile(
                  key: ValueKey('alx-history-$query'),
                  dense: true,
                  leading: Icon(Icons.history_rounded, size: 20, color: muted),
                  title: Text(query),
                  trailing: IconButton(
                    tooltip: S.current.Srch_Remove,
                    icon: Icon(Icons.close_rounded, size: 18, color: muted),
                    onPressed: () => history.removeQuery(query),
                  ),
                  onTap: () => onQuery(query),
                );
              },
            ),
          ],
        );
      },
    );
  }
}

class _RecentSliver extends StatelessWidget {
  final AnilistSearchHistory history;
  final String category;
  final void Function(AnilistMedia media) onOpen;

  const _RecentSliver({required this.history, required this.category, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<AnilistMedia>>(
      valueListenable: history.recent,
      builder: (context, all, _) {
        final items = [
          for (final m in all)
            if (m.category == category) m,
        ];
        if (items.isEmpty) return const SliverToBoxAdapter(child: SizedBox.shrink());
        final scheme = Theme.of(context).colorScheme;
        return SliverMainAxisGroup(
          slivers: [
            _Header.sliver(
              category == 'manga' ? S.current.Srch_Recent_Manga : S.current.Srch_Recent_Anime,
              onClear: () => history.clearRecent(category: category),
            ),
            SliverToBoxAdapter(
              child: AnilistStrip(
                key: PageStorageKey('alx-recent-$category'),
                height: anilistExploreTitleCardHeight(context),
                count: items.length,
                itemBuilder: (context, i) {
                  final m = items[i];
                  return Stack(
                    children: [
                      anilistExploreTitleCard(context, m, key: ValueKey('alx-recent-${m.id}'), onTap: () => onOpen(m)),
                      PositionedDirectional(
                        top: 2,
                        end: 2,
                        child: Material(
                          color: scheme.surface.withValues(alpha: 0.8),
                          shape: const CircleBorder(),
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () => history.removeRecent(m.id),
                            child: Padding(
                              padding: const EdgeInsets.all(3),
                              child: Icon(Icons.close_rounded, size: 16, semanticLabel: S.current.Srch_Remove),
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}
