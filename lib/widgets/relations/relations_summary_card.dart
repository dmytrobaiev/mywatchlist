import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/constants/constants.dart' show DisplaySubType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/search/general_search_screen.dart';
import 'package:mywatchlist/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/services/api/Tenrai/tenrai_relations_service.dart';
import 'package:mywatchlist/services/api/relations/mal_relations_service.dart';
import 'package:mywatchlist/services/api/relations/relations_timeline_model.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/user/preferences/preferences_bloc.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/MAL/home/animegridcard.dart'
    show quickAddToDefaultList, showContentEditSheet;
import 'package:mywatchlist/widgets/graph/anime_graph_screen.dart';
import 'package:mywatchlist/widgets/graph/related_grid_screen.dart';
import 'package:mywatchlist/widgets/graph/related_groups.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/relations/relations_helpers.dart';
import 'package:mywatchlist/widgets/relations/relations_timeline_screen.dart';
import 'package:mywatchlist/widgets/user/list/cards/entry_cards.dart'
    show EntryGridCard, gridCardNewRadius, gridCardRadius;
import 'package:mywatchlist/widgets/user/list/cards/entry_parts.dart'
    show EntryActions, EntryCardStyle;
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart'
    show ListEntryStatus, ListEntryView, ReleaseState;
import 'package:mywatchlist/widgets/user/list/user_list_tab.dart'
    show dynamicGridCardHeightForWidth, gridPosterAspectRatio;

/// "Related" section for the anime/manga Detail screen:
/// - Header matching the detail page's section title typography (no icon) with
///   `Watch order ›` / `Reading order ›` (or `N entries ›` when cached) opening
///   [RelationsTimelineScreen].
/// - Horizontal scrollable row of Comfortable Grid cards ([EntryGridCard] with
///   [DisplaySubType.comfortable], honoring the user's New Comfortable Grid
///   preference) powered by `api.tenrai.org` (`/{anime|manga}/{id}/relations`),
///   with live list status and quick-edit support.
///
/// Falls back to a horizontal Comfortable Grid row of MAL's direct
/// [fallbackRelated] entries when Tenrai is unavailable.
class RelationsSummaryCard extends StatefulWidget {
  final int id;
  final String category;
  final String? title;
  final double horizPadding;
  final List<RelatedAnime> fallbackRelated;
  final TenraiRelationsLoader? tenraiLoader;
  final RelationsTimelineLoader? loader;
  final void Function(BuildContext context, int malId, String category)?
      onOpenEntry;
  final void Function(BuildContext context, RelationsTimeline timeline)?
      onOpenTimeline;

  const RelationsSummaryCard({
    super.key,
    required this.id,
    this.category = 'anime',
    this.title,
    this.horizPadding = 15.0,
    this.fallbackRelated = const [],
    this.tenraiLoader,
    this.loader,
    this.onOpenEntry,
    this.onOpenTimeline,
  });

  @override
  State<RelationsSummaryCard> createState() => _RelationsSummaryCardState();
}

class _RelationsSummaryCardState extends State<RelationsSummaryCard>
    with AutomaticKeepAliveClientMixin {
  static const double _kCardWidth = 122.0;
  static const double _kCardGap = 10.0;
  static const Set<String> _mangaMediaTypes = {
    'manga',
    'light_novel',
    'one_shot',
    'doujinshi',
    'manhwa',
    'manhua',
    'novel',
  };

  late final ListStatusCache _statusCache;

  List<TenraiRelatedItem>? _tenraiItems;
  RelationsTimeline? _timeline;
  bool _loading = true;
  bool _failed = false;
  List<(int, String)> _watchedKeys = const [];
  List<CachedListStatus?> _watchedStatuses = const [];

  bool get _usesTimelineLoader => widget.loader != null;

  @override
  void initState() {
    super.initState();
    _statusCache = ListStatusCache.instance;
    _statusCache.addListener(_onListStatusChanged);
    _initLoad();
  }

  @override
  void dispose() {
    _statusCache.removeListener(_onListStatusChanged);
    super.dispose();
  }

  @override
  void didUpdateWidget(RelationsSummaryCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id ||
        oldWidget.category != widget.category ||
        oldWidget.tenraiLoader != widget.tenraiLoader ||
        oldWidget.loader != widget.loader) {
      _initLoad();
    } else if (!identical(oldWidget.fallbackRelated, widget.fallbackRelated)) {
      _syncWatchedStatuses();
    }
  }

  String _categoryForAnime(Anime node) {
    final type = node.mediaType?.toLowerCase();
    if (type != null && _mangaMediaTypes.contains(type)) return 'manga';
    if (type != null && type.isNotEmpty) return 'anime';
    return widget.category;
  }

  void _syncWatchedStatuses() {
    final seen = <(int, String)>{};
    final keys = <(int, String)>[];
    final statuses = <CachedListStatus?>[];

    void watch(int? malId, String category) {
      if (malId == null || malId <= 0) return;
      final key = (malId, category);
      if (!seen.add(key)) return;
      keys.add(key);
      statuses.add(_statusCache.entryOf(malId, category: category));
    }

    final tenrai = _tenraiItems;
    if (tenrai != null) {
      for (final item in tenrai) {
        watch(item.malId, item.category);
      }
    }
    final timeline = _timeline;
    if (timeline != null) {
      for (final entry in timeline.allEntries) {
        watch(entry.malId, timeline.category);
      }
      for (final entry in timeline.crossMedia) {
        watch(entry.malId, entry.category);
      }
    }
    for (final rel in widget.fallbackRelated) {
      watch(rel.animenode.id, _categoryForAnime(rel.animenode));
    }

    _watchedKeys = keys;
    _watchedStatuses = statuses;
  }

  void _onListStatusChanged() {
    if (!mounted || _watchedKeys.isEmpty) return;
    var changed = false;
    for (var i = 0; i < _watchedKeys.length; i++) {
      final (malId, category) = _watchedKeys[i];
      final latest = _statusCache.entryOf(malId, category: category);
      if (latest != _watchedStatuses[i]) {
        _watchedStatuses[i] = latest;
        changed = true;
      }
    }
    if (changed) {
      setState(() {});
    }
  }

  void _initLoad() {
    if (_usesTimelineLoader) {
      _tenraiItems = null;
      _timeline = null;
      _loading = true;
      _failed = false;
      _syncWatchedStatuses();
      _fetchTimeline();
      return;
    }

    _timeline = MalRelationsService.instance.hasFullCached(
      malId: widget.id,
      category: widget.category,
    )
        ? MalRelationsService.instance.peek(
            malId: widget.id,
            category: widget.category,
          )
        : null;
    // MAL's own relations came with the details (no extra request, every relation type):
    // they are the source; Tenrai is only asked when MAL gave none.
    if (widget.fallbackRelated.isNotEmpty) {
      _tenraiItems = null;
      _loading = false;
      _failed = false;
      _syncWatchedStatuses();
      return;
    }
    final cached = widget.tenraiLoader == null
        ? TenraiRelationsService.instance.peek(
            malId: widget.id,
            category: widget.category,
          )
        : null;
    if (cached != null) {
      _tenraiItems = cached;
      _loading = false;
      _failed = cached.isEmpty;
      _syncWatchedStatuses();
      return;
    }
    _tenraiItems = null;
    _loading = true;
    _failed = false;
    _syncWatchedStatuses();
    _fetchTenrai();
  }

  Future<void> _fetchTenrai() async {
    try {
      final loadFn = widget.tenraiLoader ?? TenraiRelationsService.instance.load;
      final res = await loadFn(
        malId: widget.id,
        category: widget.category,
        forceRefresh: false,
      );
      if (!mounted) return;
      setState(() {
        _tenraiItems = res;
        _loading = false;
        _failed = res == null || res.isEmpty;
        _syncWatchedStatuses();
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _tenraiItems = null;
        _loading = false;
        _failed = true;
        _syncWatchedStatuses();
      });
    }
  }

  Future<void> _fetchTimeline() async {
    try {
      final res = await widget.loader!(
        malId: widget.id,
        category: widget.category,
        forceRefresh: false,
      );
      if (!mounted) return;
      setState(() {
        _timeline = res;
        _loading = false;
        _failed = res == null || res.allEntries.isEmpty;
        _syncWatchedStatuses();
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _timeline = null;
        _loading = false;
        _failed = true;
        _syncWatchedStatuses();
      });
    }
  }

  void _openTimeline([RelationsTimeline? timeline]) {
    final resolved = timeline ??
        _timeline ??
        (MalRelationsService.instance.hasFullCached(
          malId: widget.id,
          category: widget.category,
        )
            ? MalRelationsService.instance.peek(
                malId: widget.id,
                category: widget.category,
              )
            : null);
    if (widget.onOpenTimeline != null && resolved != null) {
      widget.onOpenTimeline!(context, resolved);
      return;
    }
    AppRoutes.push(
      context,
      RelationsTimelineScreen(
        id: widget.id,
        category: widget.category,
        title: widget.title,
        initialTimeline: resolved,
        loader: widget.loader,
        onOpenEntry: widget.onOpenEntry,
      ),
    );
  }

  void _openEntry({
    required int? malId,
    required String category,
    required String title,
  }) {
    if (malId == null || malId <= 0) {
      final q = title.trim();
      if (q.isNotEmpty) {
        AppRoutes.push(
          context,
          GeneralSearchScreen.byQuery(q, category: category),
        );
      }
      return;
    }
    if (malId == widget.id && category == widget.category) return;
    if (widget.onOpenEntry != null) {
      widget.onOpenEntry!(context, malId, category);
    } else {
      AppRoutes.openContent(context, id: malId, category: category);
    }
  }

  /// Every direct relation grouped by type (the grid of before), with the graph button.
  void _openAllRelations(List<_RelatedGridItem> items) {
    final related = [
      for (final item in items)
        RelatedAnime(
          animenode: item.animeNode,
          relationType: item.relation,
          relationTypeFormatted: item.relation.replaceAll('_', ' '),
        ),
    ];
    AppRoutes.push<void>(
      context,
      RelatedGridScreen(
        category: widget.category,
        groups: groupRelated(related),
        onOpenGraph: () => AppRoutes.push<void>(
          context,
          AnimeGraphScreen(id: widget.id, category: widget.category),
        ),
      ),
    );
  }

  void _editEntry(ListEntryView entry, Anime animeNode) {
    final malId = entry.malId;
    if (malId == null || malId <= 0) return;
    HapticFeedback.selectionClick();
    showContentEditSheet(context, entry.category, animeNode);
  }

  void _quickAddEntry(ListEntryView entry, Anime animeNode) {
    final malId = entry.malId;
    if (malId == null || malId <= 0) return;
    unawaited(quickAddToDefaultList(context, entry.category, animeNode));
  }

  bool _readNewComfortableGrid(BuildContext context) {
    try {
      return context.select((PreferencesBloc b) => b.state.list.newComfortableGrid);
    } on Object {
      return Preferences.list.newComfortableGrid;
    }
  }

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final newComfortableGrid = _readNewComfortableGrid(context);
    final timeline = _timeline;

    if (_loading) {
      return _buildLoadingSkeleton(
        context,
        newComfortableGrid: newComfortableGrid,
      );
    }

    final orderLabel = widget.category == 'manga'
        ? S.current.Rel_Read_Order
        : S.current.Rel_Watch_Order;

    if (!_usesTimelineLoader) {
      final cachedTimeline = _timeline ??
          (MalRelationsService.instance.hasFullCached(
            malId: widget.id,
            category: widget.category,
          )
              ? MalRelationsService.instance.peek(
                  malId: widget.id,
                  category: widget.category,
                )
              : null);
      final trailingLabel = cachedTimeline != null
          ? S.current.Rel_Entries_Count(cachedTimeline.totalCount)
          : orderLabel;
      final tenrai = _tenraiItems;
      if (_failed || tenrai == null || tenrai.isEmpty) {
        return _buildFallback(
          context,
          newComfortableGrid: newComfortableGrid,
          trailingLabel: trailingLabel,
          onOpenTimeline: () => _openTimeline(cachedTimeline),
        );
      }
      final items = _tenraiGridItems(tenrai);
      if (items.isEmpty) {
        return _buildFallback(
          context,
          newComfortableGrid: newComfortableGrid,
          trailingLabel: trailingLabel,
          onOpenTimeline: () => _openTimeline(cachedTimeline),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildHeader(
            context,
            trailingLabel: trailingLabel,
            onTap: () => _openTimeline(cachedTimeline),
          ),
          const SizedBox(height: 10),
          _buildComfortableGridRow(
            context,
            items: items,
            newComfortableGrid: newComfortableGrid,
          ),
        ],
      );
    }

    if (_failed || timeline == null) {
      return _buildFallback(
        context,
        newComfortableGrid: newComfortableGrid,
      );
    }

    final items = _orderedRelatedItems(timeline);
    if (items.isEmpty) {
      if (widget.fallbackRelated.isNotEmpty) {
        return _buildFallback(
          context,
          newComfortableGrid: newComfortableGrid,
          trailingLabel: orderLabel,
          onOpenTimeline: () => _openTimeline(timeline),
        );
      }
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildHeader(
          context,
          trailingLabel: S.current.Rel_Entries_Count(timeline.totalCount),
          onTap: () => _openTimeline(timeline),
        ),
        const SizedBox(height: 10),
        _buildComfortableGridRow(
          context,
          items: items,
          newComfortableGrid: newComfortableGrid,
        ),
      ],
    );
  }

  List<_RelatedGridItem> _tenraiGridItems(List<TenraiRelatedItem> rawItems) {
    final fallbackByKey = <(String, int), RelatedAnime>{};
    for (final rel in widget.fallbackRelated) {
      final node = rel.animenode;
      final cat = _categoryForAnime(node);
      fallbackByKey.putIfAbsent((cat, node.id), () => rel);
    }

    final items = <_RelatedGridItem>[];
    for (final item in rawItems) {
      if (item.malId == widget.id && item.category == widget.category) {
        continue;
      }
      final cached = _statusCache.entryOf(item.malId, category: item.category);
      final fallback = fallbackByKey[(item.category, item.malId)];
      final fbNode = fallback?.animenode;

      final cachedStatus = ListEntryStatus.fromMal(cached?.status);
      final nodeStatus = ListEntryStatus.fromMal(fbNode?.myListStatus?.status);
      final status = cached != null ? cachedStatus : nodeStatus;
      final progress = cached?.progress ??
          (item.category == 'manga'
              ? (fbNode?.myListStatus?.numChaptersRead ?? 0)
              : (fbNode?.myListStatus?.numEpisodesWatched ?? 0));
      final score = cached?.score ?? fbNode?.myListStatus?.score ?? 0;
      final repeating = cached?.repeating ??
          (fbNode?.myListStatus?.isRewatching ?? false) ||
              (fbNode?.myListStatus?.isRereading ?? false);

      final imageUrl = item.imageUrl ??
          (fbNode != null && fbNode.imageUrl.isNotEmpty
              ? fbNode.imageUrl
              : null);
      final largeImageUrl = item.largeImageUrl ?? imageUrl;
      final mediaType = item.mediaType ?? fbNode?.mediaType;
      final tags = <String>[
        if (item.relation.isNotEmpty) item.relation,
        if (mediaType != null && mediaType.isNotEmpty) mediaType,
      ];

      final view = ListEntryView(
        id: item.malId,
        malId: item.malId,
        category: item.category,
        title: item.title,
        imageUrl: imageUrl,
        largeImageUrl: largeImageUrl,
        mediaType: mediaType?.toLowerCase(),
        releaseState: ReleaseState.fromMal(fbNode?.status),
        meanScore: fbNode != null && fbNode.score > 0 ? fbNode.score : null,
        members: fbNode != null && fbNode.members > 0 ? fbNode.members : null,
        total: fbNode?.numEpisodes ?? 0,
        totalVolumes: fbNode?.numVolumes ?? 0,
        genres: tags,
        status: status,
        score: score,
        progress: progress,
        repeating: repeating,
      );
      final animeNode = fbNode ??
          Anime(
            id: item.malId,
            title: item.title,
            imageUrl: imageUrl ?? '',
            score: 0,
            members: 0,
            mediaType: mediaType,
          );
      items.add(_RelatedGridItem(view: view, animeNode: animeNode, relation: _relationKey(item.relation)));
    }
    return _directRelations(items);
  }

  bool _isPickedEntry(RelationEntry entry) =>
      entry.malId != null &&
      entry.malId == widget.id &&
      entry.category == widget.category;

  List<_RelatedGridItem> _orderedRelatedItems(RelationsTimeline timeline) {
    final items = <_RelatedGridItem>[];
    final seen = <(String, int)>{};

    void addEntry(RelationEntry entry, {String? relationLabelOverride}) {
      if (_isPickedEntry(entry)) return;
      if (!seen.add((entry.category, entry.anilistId))) return;
      final cached = entry.malId != null && entry.malId! > 0
          ? _statusCache.entryOf(entry.malId!, category: entry.category)
          : null;
      items.add(_RelatedGridItem(
        view: _relationEntryToListEntryView(
          entry,
          cached: cached,
          relationLabelOverride: relationLabelOverride,
        ),
        animeNode: relationEntryToAnime(entry),
      ));
    }

    // Show only immediate relative entries around the picked title (preceding
    // main entry as Prequel, adjacent detours before/after, and following main
    // entry as Sequel — excluding the picked entry itself). Tapping the header
    // opens the full Watch/Reading Order timeline.
    final timelineItems = timeline.items;
    int? pickedItemIndex;
    for (var i = 0; i < timelineItems.length; i++) {
      final item = timelineItems[i];
      if (item is TimelineMainItem && _isPickedEntry(item.entry)) {
        pickedItemIndex = i;
        break;
      }
      if (item is TimelineDetourItem &&
          item.group.entries.any(_isPickedEntry)) {
        pickedItemIndex = i;
        break;
      }
    }

    if (pickedItemIndex == null) {
      for (final entry in timeline.allEntries) {
        addEntry(entry);
      }
      return items;
    }

    RelationEntry? prevMain;
    final detoursBefore = <RelationEntry>[];
    for (var i = pickedItemIndex - 1; i >= 0; i--) {
      final item = timelineItems[i];
      if (item is TimelineTodayDivider) continue;
      if (item is TimelineMainItem) {
        prevMain = item.entry;
        break;
      }
      if (item is TimelineDetourItem) {
        detoursBefore.insertAll(0, item.group.entries);
      }
    }

    final currentItem = timelineItems[pickedItemIndex];
    final siblingDetours = currentItem is TimelineDetourItem
        ? currentItem.group.entries
        : const <RelationEntry>[];

    RelationEntry? nextMain;
    final detoursAfter = <RelationEntry>[];
    for (var i = pickedItemIndex + 1; i < timelineItems.length; i++) {
      final item = timelineItems[i];
      if (item is TimelineTodayDivider) continue;
      if (item is TimelineMainItem) {
        nextMain = item.entry;
        break;
      }
      if (item is TimelineDetourItem) {
        detoursAfter.addAll(item.group.entries);
      }
    }

    if (prevMain != null) {
      addEntry(prevMain, relationLabelOverride: S.current.Prequel);
    }
    for (final entry in detoursBefore) {
      addEntry(entry);
    }
    for (final entry in siblingDetours) {
      addEntry(entry);
    }
    for (final entry in detoursAfter) {
      addEntry(entry);
    }
    if (nextMain != null) {
      addEntry(nextMain, relationLabelOverride: S.current.Sequel);
    }
    return items;
  }

  ListEntryView _relationEntryToListEntryView(
    RelationEntry entry, {
    required CachedListStatus? cached,
    String? relationLabelOverride,
  }) {
    final releaseState = switch (entry.status.toUpperCase()) {
      'RELEASING' => ReleaseState.releasing,
      'FINISHED' => ReleaseState.finished,
      'NOT_YET_RELEASED' => ReleaseState.notYetReleased,
      'HIATUS' || 'CANCELLED' => ReleaseState.onHiatus,
      _ => ReleaseState.unknown,
    };
    final relationLabel = relationLabelOverride ??
        ((entry.relationType != null && entry.relationType!.isNotEmpty)
            ? detourRelationSentenceLabel(entry.relationType)
            : null);
    final subtitleTags = <String>[
      if (relationLabel != null && relationLabel.isNotEmpty) relationLabel,
      if (entry.displayFormat.isNotEmpty) entry.displayFormat,
      if (entry.startDate.hasYear) '${entry.startDate.year}',
    ];
    return ListEntryView(
      id: entry.malId ?? entry.anilistId,
      malId: entry.malId,
      category: entry.category,
      title: relationDisplayTitle(entry),
      imageUrl: entry.coverUrl,
      largeImageUrl: entry.coverUrl,
      mediaType: entry.format.toLowerCase(),
      releaseState: releaseState,
      meanScore: entry.averageScore != null && entry.averageScore! > 0
          ? entry.averageScore! / 10.0
          : null,
      total: entry.unitCount ?? 0,
      totalVolumes: entry.volumes ?? 0,
      genres: subtitleTags,
      nextEpisode: entry.nextAiringEpisode,
      status: ListEntryStatus.fromMal(cached?.status),
      score: cached?.score ?? 0,
      progress: cached?.progress ?? 0,
      repeating: cached?.repeating ?? false,
      startSeason: entry.season?.toLowerCase(),
      startSeasonYear: entry.startDate.year,
    );
  }

  ListEntryView _fallbackToListEntryView(
    RelatedAnime rel, {
    required String category,
    required CachedListStatus? cached,
  }) {
    final node = rel.animenode;
    final cachedStatus = ListEntryStatus.fromMal(cached?.status);
    final nodeStatus = ListEntryStatus.fromMal(node.myListStatus?.status);
    final status = cached != null ? cachedStatus : nodeStatus;
    final progress = cached?.progress ??
        (category == 'manga'
            ? (node.myListStatus?.numChaptersRead ?? 0)
            : (node.myListStatus?.numEpisodesWatched ?? 0));
    final score = cached?.score ?? node.myListStatus?.score ?? 0;
    final repeating = cached?.repeating ??
        (node.myListStatus?.isRewatching ?? false) ||
            (node.myListStatus?.isRereading ?? false);
    final tags = <String>[
      if (rel.relationTypeFormatted.isNotEmpty) rel.relationTypeFormatted,
      if (node.mediaType != null && node.mediaType!.isNotEmpty)
        node.mediaType!.toUpperCase(),
    ];
    return ListEntryView(
      id: node.id,
      malId: node.id,
      category: category,
      title: node.title,
      imageUrl: node.imageUrl.isNotEmpty ? node.imageUrl : null,
      largeImageUrl: node.imageUrl.isNotEmpty ? node.imageUrl : null,
      mediaType: node.mediaType,
      releaseState: ReleaseState.fromMal(node.status),
      meanScore: node.score > 0 ? node.score : null,
      members: node.members > 0 ? node.members : null,
      total: node.numEpisodes ?? 0,
      totalVolumes: node.numVolumes ?? 0,
      genres: tags,
      status: status,
      score: score,
      progress: progress,
      repeating: repeating,
    );
  }

  Widget _buildHeader(
    BuildContext context, {
    String? trailingLabel,
    VoidCallback? onTap,
  }) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final sidePad = widget.horizPadding + 10;
    final headerText = Semantics(
      header: true,
      child: Text(
        S.current.Dh_Tab_Related,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 22),
      ),
    );

    if (trailingLabel == null || trailingLabel.isEmpty || onTap == null) {
      return Padding(
        padding: EdgeInsetsDirectional.only(
          start: sidePad,
          top: 8,
          end: sidePad,
        ),
        child: headerText,
      );
    }

    return Padding(
      padding: EdgeInsetsDirectional.only(
        start: sidePad,
        top: 2,
        end: sidePad,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(child: headerText),
          const SizedBox(width: 8),
          Flexible(
            flex: 0,
            child: MergeSemantics(
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: onTap,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          trailingLabel,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: cs.onSurfaceVariant,
                            fontWeight: FontWeight.w500,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(width: 2),
                        ExcludeSemantics(
                          child: Icon(
                            Icons.chevron_right_rounded,
                            size: 20,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Cards drawn in the row; past it, a last card opens every relation grouped by type.
  static const int _kMaxRelatedItems = 12;

  Widget _buildComfortableGridRow(
    BuildContext context, {
    required List<_RelatedGridItem> items,
    required bool newComfortableGrid,
  }) {
    final seeAll = items.length > _kMaxRelatedItems;
    final visibleItems = seeAll ? items.sublist(0, _kMaxRelatedItems) : items;
    final textScaler = MediaQuery.textScalerOf(context);
    final cardHeight = dynamicGridCardHeightForWidth(
      tileWidth: _kCardWidth,
      subType: DisplaySubType.comfortable,
      textScaler: textScaler,
      newComfortableGrid: newComfortableGrid,
    );
    final style = EntryCardStyle(
      showStatus: true,
      showAiringInfo: Preferences.general.showAiringInfo,
      newComfortableGrid: newComfortableGrid,
      gridShowsGenres: true,
      hideUserScoreAndProgress: true,
    );
    final now = DateTime.now();

    return SizedBox(
      height: cardHeight,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.symmetric(horizontal: widget.horizPadding),
        itemCount: visibleItems.length + (seeAll ? 1 : 0),
        separatorBuilder: (_, __) => const SizedBox(width: _kCardGap),
        itemBuilder: (context, index) {
          if (index == visibleItems.length) {
            return _SeeAllCard(
              width: _kCardWidth,
              height: cardHeight,
              count: items.length,
              onTap: () => _openAllRelations(items),
            );
          }
          final item = visibleItems[index];
          final entry = item.view;
          final canEdit = entry.malId != null && entry.malId! > 0;
          final statusText = entry.status?.label(isAnime: entry.isAnime);
          final semanticLabel = statusText != null
              ? '${entry.title}, $statusText'
              : entry.title;
          final actions = EntryActions(
            onOpen: (e) => _openEntry(
              malId: e.malId,
              category: e.category,
              title: e.title,
            ),
            onEdit: canEdit ? (e) => _editEntry(e, item.animeNode) : null,
            onQuickAdd: canEdit ? (e) => _quickAddEntry(e, item.animeNode) : null,
            onStep: null,
            canStep: (_) => false,
            busy: EntryActions.idleBusy,
          );
          return SizedBox(
            width: _kCardWidth,
            height: cardHeight,
            child: Semantics(
              button: true,
              label: semanticLabel,
              onTap: () => _openEntry(
                malId: entry.malId,
                category: entry.category,
                title: entry.title,
              ),
              customSemanticsActions: canEdit
                  ? {
                      CustomSemanticsAction(
                        label: S.current.UserList_Edit_Entry,
                      ): () => _editEntry(entry, item.animeNode),
                    }
                  : null,
              child: ExcludeSemantics(
                child: EntryGridCard(
                  key: ValueKey('rel-grid-${entry.category}-${entry.id}'),
                  entry: entry,
                  subType: DisplaySubType.comfortable,
                  actions: actions,
                  style: style,
                  now: now,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildLoadingSkeleton(
    BuildContext context, {
    required bool newComfortableGrid,
  }) {
    final boxColor = AppColors.of(context).shimmerBase;
    final posterHeight = (_kCardWidth * gridPosterAspectRatio).roundToDouble();
    final cardHeight = dynamicGridCardHeightForWidth(
      tileWidth: _kCardWidth,
      subType: DisplaySubType.comfortable,
      textScaler: MediaQuery.textScalerOf(context),
      newComfortableGrid: newComfortableGrid,
    );
    final radius = newComfortableGrid ? gridCardNewRadius : gridCardRadius;

    return Semantics(
      container: true,
      liveRegion: true,
      label: S.current.Rel_Loading_Order,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildHeader(context),
          const SizedBox(height: 10),
          ExcludeSemantics(
            child: SizedBox(
              height: cardHeight,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                physics: const NeverScrollableScrollPhysics(),
                padding: EdgeInsets.symmetric(horizontal: widget.horizPadding),
                itemCount: 4,
                separatorBuilder: (_, __) => const SizedBox(width: _kCardGap),
                itemBuilder: (_, __) => SizedBox(
                  width: _kCardWidth,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: _kCardWidth,
                        height: posterHeight,
                        decoration: BoxDecoration(
                          color: boxColor,
                          borderRadius: BorderRadius.circular(radius),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Container(
                        width: _kCardWidth * 0.85,
                        height: 12,
                        decoration: BoxDecoration(
                          color: boxColor,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                      const SizedBox(height: 5),
                      Container(
                        width: _kCardWidth * 0.55,
                        height: 9,
                        decoration: BoxDecoration(
                          color: boxColor,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFallback(
    BuildContext context, {
    required bool newComfortableGrid,
    String? trailingLabel,
    VoidCallback? onOpenTimeline,
  }) {
    final seen = <int>{};
    final items = <_RelatedGridItem>[];
    for (final rel in widget.fallbackRelated) {
      final node = rel.animenode;
      if (!seen.add(node.id)) continue;
      final cat = _categoryForAnime(node);
      final cached = _statusCache.entryOf(node.id, category: cat);
      items.add(_RelatedGridItem(
        view: _fallbackToListEntryView(rel, category: cat, cached: cached),
        animeNode: node,
        relation: _relationKey(rel.relationType.isNotEmpty ? rel.relationType : rel.relationTypeFormatted),
      ));
    }
    final direct = _directRelations(items);
    items
      ..clear()
      ..addAll(direct);
    if (items.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildHeader(
          context,
          trailingLabel: trailingLabel,
          onTap: onOpenTimeline,
        ),
        const SizedBox(height: 10),
        _buildComfortableGridRow(
          context,
          items: items,
          newComfortableGrid: newComfortableGrid,
        ),
      ],
    );
  }
}

class _RelatedGridItem {
  final ListEntryView view;
  final Anime animeNode;

  /// MAL's relation word (`sequel`, `side_story`, `character`…), '' when unknown.
  final String relation;

  const _RelatedGridItem({
    required this.view,
    required this.animeNode,
    this.relation = '',
  });
}

/// MAL's relation word from either source (`side_story`, or Tenrai's "Side Story").
String _relationKey(String raw) => raw.trim().toLowerCase().replaceAll(RegExp(r'[\s-]+'), '_');

/// Direct relations in reading order: what to watch before and after first, then the rest.
const List<String> _relationOrder = [
  'prequel',
  'sequel',
  'parent_story',
  'full_story',
  'side_story',
  'spin_off',
  'alternative_setting',
  'alternative_version',
  'character',
  'summary',
  'other',
];

/// Adaptations and sources live in the Adaptations section, not here: drops them and orders
/// the rest by [_relationOrder] (stable within one relation).
List<_RelatedGridItem> _directRelations(List<_RelatedGridItem> items) {
  int rank(String relation) {
    final i = _relationOrder.indexOf(relation);
    return i < 0 ? _relationOrder.length - 1 : i;
  }

  final kept = [
    for (final item in items)
      if (item.relation != 'adaptation' && item.relation != 'source') item,
  ];
  final indexed = kept.indexed.toList()
    ..sort((a, b) {
      final byRelation = rank(a.$2.relation).compareTo(rank(b.$2.relation));
      return byRelation != 0 ? byRelation : a.$1.compareTo(b.$1);
    });
  return [for (final e in indexed) e.$2];
}

/// End of a long Related row: "View All (93)" and a chevron in the style of the "Watch order"
/// link of the section title, centred on the cards' height (no card around it).
class _SeeAllCard extends StatelessWidget {
  const _SeeAllCard({required this.width, required this.height, required this.count, required this.onTap});

  final double width;
  final double height;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return SizedBox(
      height: height,
      child: Center(
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${S.current.View_All} ($count)',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: cs.onSurfaceVariant,
                      fontWeight: FontWeight.w500,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(Icons.chevron_right_rounded, size: 20, color: cs.onSurfaceVariant),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
