import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_media.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_search_service.dart';
import 'package:mywatchlist/widgets/Kitsu/cards/kitsu_title_card.dart';
import 'package:mywatchlist/widgets/Kitsu/explore/kitsu_explore_categories.dart' show KitsuRankingsRow;
import 'package:mywatchlist/widgets/Kitsu/explore/kitsu_explore_sections.dart' show KitsuSeasonPicker;
import 'package:mywatchlist/widgets/Kitsu/explore/kitsu_explore_ui.dart';
import 'package:mywatchlist/widgets/Kitsu/search/kitsu_search_history.dart';
import 'package:mywatchlist/widgets/Kitsu/search/kitsu_search_results.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';

/// What the autocomplete knows right now: the first titles (or people) matching [query].
@immutable
class KitsuSuggestions {
  final String query;
  final List<KitsuMedia> items;
  final List<KitsuSearchHit> hits;
  final bool loading;

  const KitsuSuggestions({this.query = '', this.items = const [], this.hits = const [], this.loading = false});

  static const idle = KitsuSuggestions();

  bool get isActive => query.isNotEmpty;
  bool get isEmpty => items.isEmpty && hits.isEmpty;
}

/// The search screen before a search (the layout of `SearchHomeView`): the autocomplete while
/// typing, the recent searches, the recently opened anime and manga, the season picker, then
/// the anime and manga rankings as picture cards (each opens its list). Nothing here asks
/// Kitsu anything: the history is on the device and the cards are bundled.
class KitsuSearchHomeView extends StatelessWidget {
  final KitsuSearchHistory history;
  final ValueListenable<KitsuSuggestions> suggestions;

  /// Runs [query] as typed (a past search, "Search for").
  final ValueChanged<String> onQuery;

  /// A title was picked (suggestion or recent).
  final void Function(KitsuMedia media) onOpen;

  /// Test hook of the season picker and the seasonal rankings.
  final DateTime Function()? now;

  const KitsuSearchHomeView({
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
      key: const PageStorageKey('kse-search-home'),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        _SuggestionsSliver(suggestions: suggestions, onQuery: onQuery, onOpen: onOpen),
        _QueriesSliver(history: history, onQuery: onQuery),
        _RecentSliver(history: history, isAnime: true, onOpen: onOpen),
        _RecentSliver(history: history, isAnime: false, onOpen: onOpen),
        _Header.sliver(S.current.Srch_By_Season),
        SliverToBoxAdapter(child: KitsuSeasonPicker(now: now)),
        _Header.sliver(S.current.Srch_Anime_Categories),
        SliverToBoxAdapter(child: KitsuRankingsRow(isAnime: true, now: now)),
        _Header.sliver(S.current.Srch_Manga_Categories),
        SliverToBoxAdapter(child: KitsuRankingsRow(isAnime: false, now: now)),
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
      padding: const EdgeInsets.fromLTRB(kKitsuExplorePadding, 24, kKitsuExplorePadding, 8),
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
  final ValueListenable<KitsuSuggestions> suggestions;
  final ValueChanged<String> onQuery;
  final void Function(KitsuMedia media) onOpen;

  const _SuggestionsSliver({required this.suggestions, required this.onQuery, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<KitsuSuggestions>(
      valueListenable: suggestions,
      builder: (context, state, _) {
        if (!state.isActive) return const SliverToBoxAdapter(child: SizedBox.shrink());
        final theme = Theme.of(context);
        return SliverMainAxisGroup(
          slivers: [
            _Header.sliver(S.current.Srch_Suggestions),
            SliverToBoxAdapter(
              child: ListTile(
                key: const ValueKey('kse-search-for'),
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
              itemBuilder: (context, i) => _SuggestionTile(media: state.items[i], onOpen: onOpen),
            ),
            SliverFixedExtentList.builder(
              itemExtent: KitsuHitRow.height,
              itemCount: state.hits.length,
              itemBuilder: (context, i) => KitsuHitRow(hit: state.hits[i]),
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
  final KitsuMedia media;
  final void Function(KitsuMedia media) onOpen;

  const _SuggestionTile({required this.media, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final m = media;
    final score = kitsuApproval(m);
    return InkWell(
      key: ValueKey('kse-suggestion-${m.category}-${m.id}'),
      onTap: () => onOpen(m),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        child: Row(
          children: [
            AppImage(
              url: m.posterUrl ?? m.largePosterUrl,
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
                    kitsuTypeLine(m),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            if (score != null) ...[
              const SizedBox(width: 8),
              Icon(Icons.favorite_rounded, size: 14, color: kitsuScoreRole(context, score).color),
              const SizedBox(width: 3),
              Text('$score%', style: theme.textTheme.labelMedium),
            ],
          ],
        ),
      ),
    );
  }
}

class _QueriesSliver extends StatelessWidget {
  final KitsuSearchHistory history;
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
                  key: ValueKey('kse-history-$query'),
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
  final KitsuSearchHistory history;
  final bool isAnime;
  final void Function(KitsuMedia media) onOpen;

  const _RecentSliver({required this.history, required this.isAnime, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<KitsuMedia>>(
      valueListenable: history.recent,
      builder: (context, all, _) {
        final items = [
          for (final m in all)
            if (m.isAnime == isAnime) m,
        ];
        if (items.isEmpty) return const SliverToBoxAdapter(child: SizedBox.shrink());
        final scheme = Theme.of(context).colorScheme;
        return SliverMainAxisGroup(
          slivers: [
            _Header.sliver(
              isAnime ? S.current.Srch_Recent_Anime : S.current.Srch_Recent_Manga,
              onClear: () => history.clearRecent(isAnime: isAnime),
            ),
            SliverToBoxAdapter(
              child: KitsuStrip(
                key: PageStorageKey('kse-recent-$isAnime'),
                height: kitsuStripCardHeight(context),
                gap: 0,
                count: items.length,
                itemBuilder: (context, i) {
                  final m = items[i];
                  return SizedBox(
                    width: kKitsuStripCardWidth + 12,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        KitsuTitleCard.media(m, key: ValueKey('kse-recent-${m.category}-${m.id}'), onTap: () => onOpen(m)),
                        PositionedDirectional(
                          top: 6,
                          end: 8,
                          child: Material(
                            color: scheme.surface.withValues(alpha: 0.8),
                            shape: const CircleBorder(),
                            child: InkWell(
                              customBorder: const CircleBorder(),
                              onTap: () => history.removeRecent(m),
                              child: Padding(
                                padding: const EdgeInsets.all(3),
                                child: Icon(Icons.close_rounded, size: 16, semanticLabel: S.current.Srch_Remove),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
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
