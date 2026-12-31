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

/// A horizontal row of the cards the Related section uses ([EntryGridCard], comfortable
/// grid, 122 px wide): poster with the list status, title and tags under it, a tap opens the
/// title, a long press edits it and the corner button adds it. Used by Recommendations so the
/// two rows of the anime page look the same.
class AnimeEntryCardRow extends StatefulWidget {
  const AnimeEntryCardRow({
    super.key,
    required this.items,
    required this.category,
    required this.horizPadding,
  });

  final List<Anime> items;

  /// `anime` or `manga`.
  final String category;
  final double horizPadding;

  /// The width of the Related cards.
  static const double cardWidth = 122;
  static const double cardGap = 10;

  @override
  State<AnimeEntryCardRow> createState() => _AnimeEntryCardRowState();
}

class _AnimeEntryCardRowState extends State<AnimeEntryCardRow> {
  final ListStatusCache _statusCache = ListStatusCache.instance;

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

  /// The card's view of [node]: the list cache's status first (it follows the edits), else
  /// the one MAL sent with the title.
  ListEntryView _viewOf(Anime node) {
    final cached = _statusCache.entryOf(node.id, category: widget.category);
    final manga = widget.category == 'manga';
    final status = cached != null
        ? ListEntryStatus.fromMal(cached.status)
        : ListEntryStatus.fromMal(node.myListStatus?.status);
    final progress = cached?.progress ??
        (manga ? (node.myListStatus?.numChaptersRead ?? 0) : (node.myListStatus?.numEpisodesWatched ?? 0));
    return ListEntryView(
      id: node.id,
      malId: node.id,
      category: widget.category,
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
        if (node.mediaType != null && node.mediaType!.isNotEmpty) node.mediaType!.toUpperCase(),
      ],
      status: status,
      score: cached?.score ?? node.myListStatus?.score ?? 0,
      progress: progress,
      repeating: cached?.repeating ??
          ((node.myListStatus?.isRewatching ?? false) || (node.myListStatus?.isRereading ?? false)),
    );
  }

  bool _newComfortableGrid(BuildContext context) {
    try {
      return context.select((PreferencesBloc b) => b.state.list.newComfortableGrid);
    } on Object {
      return Preferences.list.newComfortableGrid;
    }
  }

  @override
  Widget build(BuildContext context) {
    final seen = <int>{};
    final nodes = [for (final n in widget.items) if (seen.add(n.id)) n];
    if (nodes.isEmpty) return const SizedBox.shrink();
    final newComfortableGrid = _newComfortableGrid(context);
    final cardHeight = dynamicGridCardHeightForWidth(
      tileWidth: AnimeEntryCardRow.cardWidth,
      subType: DisplaySubType.comfortable,
      textScaler: MediaQuery.textScalerOf(context),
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
        itemCount: nodes.length,
        separatorBuilder: (_, __) => const SizedBox(width: AnimeEntryCardRow.cardGap),
        itemBuilder: (context, index) {
          final node = nodes[index];
          final entry = _viewOf(node);
          final actions = EntryActions(
            onOpen: (e) => AppRoutes.openContent(context, id: node.id, category: widget.category),
            onEdit: (e) {
              HapticFeedback.selectionClick();
              showContentEditSheet(context, widget.category, node);
            },
            onQuickAdd: (e) => unawaited(quickAddToDefaultList(context, widget.category, node)),
            onStep: null,
            canStep: (_) => false,
            busy: EntryActions.idleBusy,
          );
          return SizedBox(
            width: AnimeEntryCardRow.cardWidth,
            height: cardHeight,
            child: EntryGridCard(
              key: ValueKey('entry-row-${widget.category}-${node.id}'),
              entry: entry,
              subType: DisplaySubType.comfortable,
              actions: actions,
              style: style,
              now: now,
            ),
          );
        },
      ),
    );
  }
}
