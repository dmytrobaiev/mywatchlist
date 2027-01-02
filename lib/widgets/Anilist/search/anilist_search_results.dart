import 'package:flutter/material.dart';
import 'package:mywatchlist/constants/constants.dart' show DisplaySubType, DisplayType;
import 'package:mywatchlist/services/api/Anilist/anilist_discover_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_service.dart' show anilistMediaType, anilistStatus;
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/Anilist/search/anilist_result_tiles.dart';
import 'package:mywatchlist/widgets/Anilist/search/anilist_search_links.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/common/list_sort_filter.dart' show ListDisplay;
import 'package:mywatchlist/widgets/user/list/cards/entry_cards.dart';
import 'package:mywatchlist/widgets/user/list/cards/entry_parts.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:mywatchlist/widgets/user/list/user_list_tab.dart' show listGridDelegate, listGridPadding;

ReleaseState _release(String? status) => switch (status) {
      'RELEASING' => ReleaseState.releasing,
      'FINISHED' => ReleaseState.finished,
      'NOT_YET_RELEASED' => ReleaseState.notYetReleased,
      'HIATUS' => ReleaseState.onHiatus,
      _ => ReleaseState.unknown,
    };

/// A search result as a card of the list (MyAnimeList's search draws its results so): the
/// title's own data, with the signed-in user's status, score and progress when it is on their
/// list. AniList gives the next episode itself, so the shared airing schedule is never read.
ListEntryView anilistSearchEntryView(AnilistSearchMedia item) {
  final m = item.media;
  final json = item.entry?.json ?? const <String, dynamic>{};
  int whole(Object? v) => v is num ? v.round() : 0;
  final anime = m.isAnime;
  return ListEntryView(
    id: m.id,
    malId: m.malId,
    category: m.category,
    title: m.title,
    otherTitles: [if (m.altTitle != null) m.altTitle!],
    imageUrl: m.coverUrl,
    largeImageUrl: m.coverUrl,
    mediaType: anilistMediaType(m.format),
    releaseState: _release(m.status),
    meanScore: m.score,
    members: m.popularity,
    total: anime ? (m.episodes ?? 0) : (m.chapters ?? 0),
    totalVolumes: anime ? 0 : (item.volumes ?? 0),
    genres: m.genres,
    releaseStart: (item.startYear ?? m.seasonYear)?.toString(),
    nextEpisode: anime ? m.nextEpisode : null,
    nextAiringAt: anime ? m.nextAiringAt : null,
    ownSchedule: true,
    episodeSeconds: anime ? (item.duration ?? 0) * 60 : 0,
    status: anilistStatus(item.entry?.status),
    score: whole(json['score']),
    progress: whole(json['progress']),
    progressVolumes: whole(json['progressVolumes']),
    repeating: item.entry?.status == 'REPEATING',
  );
}

/// One title of the search as a card of the list (grid or row): a tap opens the AniList title
/// page, a long press (or the status button) AniList's own editor when signed in.
class AnilistSearchResultCard extends StatelessWidget {
  final AnilistSearchMedia item;
  final bool grid;
  final bool editable;
  final VoidCallback onOpen;
  final ValueChanged<AnilistSearchMedia>? onEdited;

  const AnilistSearchResultCard({
    super.key,
    required this.item,
    required this.grid,
    required this.onOpen,
    this.editable = false,
    this.onEdited,
  });

  @override
  Widget build(BuildContext context) {
    final entry = anilistSearchEntryView(item);
    Future<void> edit(ListEntryView _) async {
      final edited = await editAnilistSearchEntry(context, item);
      if (edited != null) onEdited?.call(edited);
    }

    final actions = EntryActions(
      onOpen: (_) => onOpen(),
      onEdit: editable ? edit : null,
      onStep: null,
      canStep: (_) => false,
      busy: EntryActions.idleBusy,
    );
    final style = EntryCardStyle.fromPreferences(
      Preferences.general,
      showStatus: entry.status != null,
      showDashWhenNoScore: editable,
    );
    final now = DateTime.now();
    const subType = DisplaySubType.comfortable;
    return grid
        ? EntryGridCard(entry: entry, subType: subType, actions: actions, style: style, now: now)
        : EntryListTile(
            entry: entry,
            subType: subType,
            actions: actions,
            style: style,
            now: now,
            locale: Localizations.localeOf(context).toString(),
          );
  }
}

/// The titles found, as a sliver: the list's grid or its rows, built lazily.
Widget anilistMediaResultsSliver(
  BuildContext context, {
  required List<AnilistSearchMedia> items,
  required bool grid,
  required bool editable,
  required void Function(AnilistSearchMedia item) onOpen,
  ValueChanged<AnilistSearchMedia>? onEdited,
  int columns = 3,
}) {
  Widget card(int i, {required bool grid}) => RepaintBoundary(
        child: AnilistSearchResultCard(
          key: ValueKey('alx-result-${items[i].id}'),
          item: items[i],
          grid: grid,
          editable: editable,
          onOpen: () => onOpen(items[i]),
          onEdited: onEdited,
        ),
      );
  const subType = DisplaySubType.comfortable;
  if (!grid) {
    return SliverFixedExtentList.builder(
      itemExtent: listRowExtent(subType),
      itemCount: items.length,
      itemBuilder: (_, i) => card(i, grid: false),
    );
  }
  return SliverPadding(
    padding: listGridPadding(subType),
    sliver: SliverGrid.builder(
      gridDelegate: listGridDelegate(
        ListDisplay(type: DisplayType.grid, subType: subType, gridColumns: columns),
        textScaler: MediaQuery.textScalerOf(context),
      ),
      itemCount: items.length,
      itemBuilder: (_, i) => card(i, grid: true),
    ),
  );
}

/// Width and picture height of a person card of the grid.
const double kAnilistHitCardWidth = 110;
const double kAnilistHitCardImage = 156;

/// The characters, staff, studios or users found, as a sliver: rows, or a grid of cards.
Widget anilistHitResultsSliver({required List<AnilistSearchHit> hits, required bool grid}) {
  if (!grid || hits.isNotEmpty && hits.first.kind == AnilistSearchKind.studios) {
    return SliverFixedExtentList.builder(
      itemExtent: AnilistHitRow.height,
      itemCount: hits.length,
      itemBuilder: (_, i) => AnilistHitRow(key: ValueKey('alx-hit-${hits[i].kind.name}-${hits[i].id}'), hit: hits[i]),
    );
  }
  return SliverPadding(
    padding: const EdgeInsets.symmetric(horizontal: 12),
    sliver: SliverLayoutBuilder(builder: (context, constraints) {
      const spacing = 10.0;
      final width = constraints.crossAxisExtent;
      final columns = ((width + spacing) / (kAnilistHitCardWidth + spacing)).floor().clamp(2, 8);
      final cell = (width - spacing * (columns - 1)) / columns;
      final image = cell * kAnilistHitCardImage / kAnilistHitCardWidth;
      return SliverGrid.builder(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          crossAxisSpacing: spacing,
          mainAxisSpacing: 12,
          mainAxisExtent: image + 8 + MediaQuery.textScalerOf(context).scale(36),
        ),
        itemCount: hits.length,
        itemBuilder: (context, i) => AnilistHitCard(
          key: ValueKey('alx-hit-${hits[i].kind.name}-${hits[i].id}'),
          hit: hits[i],
          width: cell,
          imageHeight: image,
        ),
      );
    }),
  );
}

/// A character, staff member or user of the search as a card: picture and name.
class AnilistHitCard extends StatelessWidget {
  final AnilistSearchHit hit;
  final double width;
  final double imageHeight;

  const AnilistHitCard({super.key, required this.hit, required this.width, required this.imageHeight});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final round = hit.kind == AnilistSearchKind.users;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => openAnilistSearchHit(context, hit),
      child: Column(
        crossAxisAlignment: round ? CrossAxisAlignment.center : CrossAxisAlignment.start,
        children: [
          AppImage(
            url: hit.imageUrl,
            width: round ? width * 0.9 : width,
            height: round ? width * 0.9 : imageHeight,
            borderRadius: BorderRadius.circular(round ? width : 12),
            placeholderColor: scheme.surfaceContainerHighest,
            person: true,
          ),
          const SizedBox(height: 6),
          Text(
            hit.name,
            maxLines: 2,
            textAlign: round ? TextAlign.center : TextAlign.start,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
