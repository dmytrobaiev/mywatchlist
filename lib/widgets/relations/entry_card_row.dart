import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/constants/constants.dart' show DisplaySubType;
import 'package:mywatchlist/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/MAL/home/animegridcard.dart'
    show quickAddToDefaultList, showContentEditSheet;
import 'package:mywatchlist/widgets/user/list/cards/entry_cards.dart' show EntryGridCard;
import 'package:mywatchlist/widgets/user/list/cards/entry_parts.dart'
    show EntryActions, EntryCardStyle;
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart'
    show ListEntryStatus, ListEntryView, ReleaseState;
import 'package:mywatchlist/widgets/user/list/user_list_tab.dart' show dynamicGridCardHeightForWidth;

/// `anime` or `manga` of one title of a mixed list (an adaptation of an anime is a manga).
typedef EntryCategoryOf = String Function(Anime node);

/// The line under the title (relation, media type), or null for the media type alone.
typedef EntryTagOf = String? Function(Anime node);

/// A horizontal row of the cards the Related section uses ([EntryGridCard], comfortable
/// grid, 122 px wide): poster with the list status, title and tags under it, a tap opens the
/// title, a long press edits it and the corner button adds it. Used by Recommendations and
/// Adaptations so the rows of the anime page look the same.
class AnimeEntryCardRow extends StatefulWidget {
  const AnimeEntryCardRow({
    super.key,
    required this.items,
    required this.category,
    required this.horizPadding,
    this.categoryOf,
    this.tagOf,
  });

  final List<Anime> items;

  /// `anime` or `manga`, unless [categoryOf] says otherwise for a title.
  final String category;
  final double horizPadding;
  final EntryCategoryOf? categoryOf;
  final EntryTagOf? tagOf;

  /// The width of the Related cards.
  static const double cardWidth = 122;
  static const double cardGap = 10;

  @override
  State<AnimeEntryCardRow> createState() => _AnimeEntryCardRowState();
}

class _AnimeEntryCardRowState extends State<AnimeEntryCardRow> with _EntryCards<AnimeEntryCardRow> {
  @override
  String get defaultCategory => widget.category;
  @override
  EntryCategoryOf? get categoryOf => widget.categoryOf;
  @override
  EntryTagOf? get tagOf => widget.tagOf;

  @override
  Widget build(BuildContext context) {
    final nodes = uniqueNodes(widget.items);
    if (nodes.isEmpty) return const SizedBox.shrink();
    final newComfortableGrid = readNewComfortableGrid(context);
    final cardHeight = cardHeightFor(context, AnimeEntryCardRow.cardWidth, newComfortableGrid);
    final style = cardStyle(newComfortableGrid);
    final now = DateTime.now();
    return SizedBox(
      height: cardHeight,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.symmetric(horizontal: widget.horizPadding),
        itemCount: nodes.length,
        separatorBuilder: (_, __) => const SizedBox(width: AnimeEntryCardRow.cardGap),
        itemBuilder: (context, index) => SizedBox(
          width: AnimeEntryCardRow.cardWidth,
          height: cardHeight,
          child: card(context, nodes[index], style, now),
        ),
      ),
    );
  }
}

/// The same cards as [AnimeEntryCardRow] in a vertical grid (three or more columns), for a
/// page listing many titles (every relation of a title, grouped by type).
class AnimeEntryCardGrid extends StatefulWidget {
  const AnimeEntryCardGrid({
    super.key,
    required this.items,
    required this.category,
    this.categoryOf,
    this.tagOf,
    this.padding = const EdgeInsets.fromLTRB(12, 12, 12, 40),
  });

  final List<Anime> items;
  final String category;
  final EntryCategoryOf? categoryOf;
  final EntryTagOf? tagOf;
  final EdgeInsets padding;

  @override
  State<AnimeEntryCardGrid> createState() => _AnimeEntryCardGridState();
}

class _AnimeEntryCardGridState extends State<AnimeEntryCardGrid> with _EntryCards<AnimeEntryCardGrid> {
  @override
  String get defaultCategory => widget.category;
  @override
  EntryCategoryOf? get categoryOf => widget.categoryOf;
  @override
  EntryTagOf? get tagOf => widget.tagOf;

  @override
  Widget build(BuildContext context) {
    final nodes = uniqueNodes(widget.items);
    final newComfortableGrid = readNewComfortableGrid(context);
    final style = cardStyle(newComfortableGrid);
    final now = DateTime.now();
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = AnimeEntryCardRow.cardGap;
        final inner = constraints.maxWidth - widget.padding.horizontal;
        // As many Related-sized cards as fit, three at least.
        final columns = ((inner + gap) / (AnimeEntryCardRow.cardWidth + gap)).floor().clamp(3, 8);
        final width = (inner - gap * (columns - 1)) / columns;
        final height = cardHeightFor(context, width, newComfortableGrid);
        return GridView.builder(
          padding: widget.padding,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisExtent: height,
            crossAxisSpacing: gap,
            mainAxisSpacing: 14,
          ),
          itemCount: nodes.length,
          itemBuilder: (context, index) => card(context, nodes[index], style, now),
        );
      },
    );
  }
}

/// What the row and the grid share: the list-status cache, the card view of a title, the
/// card's style and size, and the card itself.
mixin _EntryCards<T extends StatefulWidget> on State<T> {
  final ListStatusCache _statusCache = ListStatusCache.instance;

  String get defaultCategory;
  EntryCategoryOf? get categoryOf;
  EntryTagOf? get tagOf;

  @override
  void initState() {
    super.initState();
    _statusCache.addListener(_onStatuses);
  }

  @override
  void dispose() {
    _statusCache.removeListener(_onStatuses);
    super.dispose();
  }

  void _onStatuses() {
    if (mounted) setState(() {});
  }

  String categoryOfNode(Anime node) => categoryOf?.call(node) ?? defaultCategory;

  List<Anime> uniqueNodes(List<Anime> items) {
    final seen = <String>{};
    return [
      for (final n in items)
        if (seen.add('${categoryOfNode(n)}:${n.id}')) n,
    ];
  }

  bool readNewComfortableGrid(BuildContext context) {
    try {
      return context.select((PreferencesBloc b) => b.state.list.newComfortableGrid);
    } on Object {
      return Preferences.list.newComfortableGrid;
    }
  }

  double cardHeightFor(BuildContext context, double width, bool newComfortableGrid) =>
      dynamicGridCardHeightForWidth(
        tileWidth: width,
        subType: DisplaySubType.comfortable,
        textScaler: MediaQuery.textScalerOf(context),
        newComfortableGrid: newComfortableGrid,
      );

  EntryCardStyle cardStyle(bool newComfortableGrid) => EntryCardStyle(
        showStatus: true,
        showAiringInfo: Preferences.general.showAiringInfo,
        newComfortableGrid: newComfortableGrid,
        gridShowsGenres: true,
        hideUserScoreAndProgress: true,
      );

  /// The card view of [node]: the list cache's status first (it follows the edits), else the
  /// one MAL sent with the title.
  ListEntryView viewOf(Anime node) {
    final category = categoryOfNode(node);
    final cached = _statusCache.entryOf(node.id, category: category);
    final manga = category == 'manga';
    final status = cached != null
        ? ListEntryStatus.fromMal(cached.status)
        : ListEntryStatus.fromMal(node.myListStatus?.status);
    final progress = cached?.progress ??
        (manga ? (node.myListStatus?.numChaptersRead ?? 0) : (node.myListStatus?.numEpisodesWatched ?? 0));
    final tag = tagOf?.call(node);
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
      genres: [
        if (tag != null && tag.isNotEmpty)
          tag
        else if (node.mediaType != null && node.mediaType!.isNotEmpty)
          node.mediaType!.toUpperCase(),
      ],
      status: status,
      score: cached?.score ?? node.myListStatus?.score ?? 0,
      progress: progress,
      repeating: cached?.repeating ??
          ((node.myListStatus?.isRewatching ?? false) || (node.myListStatus?.isRereading ?? false)),
    );
  }

  Widget card(BuildContext context, Anime node, EntryCardStyle style, DateTime now) {
    final category = categoryOfNode(node);
    final actions = EntryActions(
      onOpen: (e) => AppRoutes.openContent(context, id: node.id, category: category),
      onEdit: (e) {
        HapticFeedback.selectionClick();
        showContentEditSheet(context, category, node);
      },
      onQuickAdd: (e) => unawaited(quickAddToDefaultList(context, category, node)),
      onStep: null,
      canStep: (_) => false,
      busy: EntryActions.idleBusy,
    );
    return EntryGridCard(
      key: ValueKey('entry-card-$category-${node.id}'),
      entry: viewOf(node),
      subType: DisplaySubType.comfortable,
      actions: actions,
      style: style,
      now: now,
    );
  }
}
