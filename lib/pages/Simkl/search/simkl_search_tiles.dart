import 'package:flutter/material.dart';
import 'package:mywatchlist/constants/constants.dart' show DisplaySubType, DisplayType;
import 'package:mywatchlist/services/api/SimKl/simkl_discover_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_list_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_models.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/Simkl/edit/simkl_entry_actions.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_edit_sheet.dart';
import 'package:mywatchlist/widgets/common/list_sort_filter.dart' show ListDisplay;
import 'package:mywatchlist/widgets/user/list/cards/entry_cards.dart';
import 'package:mywatchlist/widgets/user/list/cards/entry_parts.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:mywatchlist/widgets/user/list/user_list_adapter.dart' show ListEditUnchanged;
import 'package:mywatchlist/widgets/user/list/user_list_tab.dart' show listGridDelegate, listGridPadding;

/// A search hit as a card of the list: the user's entry when the title is in their Simkl list
/// (status, score, progress), the hit's own data otherwise.
ListEntryView simklEntryOf(SimklSearchHit hit, {ListEntryView? listed}) {
  final m = hit.media;
  final type = hit.format ?? (m.kind == SimklKind.movie ? 'movie' : null);
  final release = switch (hit.status) {
    'airing' => ReleaseState.releasing,
    'ended' => ReleaseState.finished,
    'tba' => ReleaseState.notYetReleased,
    _ => ReleaseState.unknown,
  };
  if (listed != null) {
    return ListEntryView(
      id: listed.id,
      malId: listed.malId,
      category: listed.category,
      title: m.title,
      imageUrl: m.posterUrl ?? listed.imageUrl,
      largeImageUrl: m.posterUrl ?? listed.largeImageUrl,
      mediaType: listed.mediaType ?? type,
      releaseState: release == ReleaseState.unknown ? listed.releaseState : release,
      meanScore: m.rating ?? listed.meanScore,
      members: m.watchers ?? listed.members,
      total: listed.total > 0 ? listed.total : (hit.episodes ?? 0),
      genres: listed.genres.isNotEmpty ? listed.genres : m.genres,
      releaseStart: m.year?.toString() ?? listed.releaseStart,
      status: listed.status,
      score: listed.score,
      progress: listed.progress,
      updatedAt: listed.updatedAt,
    );
  }
  return ListEntryView(
    id: m.simklId,
    malId: m.malId,
    category: m.kind.category,
    title: m.title,
    imageUrl: m.posterUrl,
    largeImageUrl: m.posterUrl,
    mediaType: type,
    releaseState: release,
    meanScore: m.rating,
    members: m.watchers,
    total: m.kind == SimklKind.movie ? 1 : (hit.episodes ?? 0),
    genres: m.genres,
    releaseStart: m.year?.toString(),
  );
}

/// One search hit as MyAnimeList's search draws its results: a card of the list (grid or row),
/// the user's status on it; long press opens the Simkl edit sheet (which adds a title that is not
/// in the list yet); its "+" follows Simkl's "Add to list action".
class SimklResultCard extends StatelessWidget {
  final SimklSearchHit hit;
  final ListEntryView? listed;
  final bool grid;
  final DisplaySubType subType;
  final VoidCallback onOpen;

  /// Called after the edit sheet saved (the list changed).
  final VoidCallback? onEdited;

  const SimklResultCard({
    super.key,
    required this.hit,
    required this.grid,
    required this.onOpen,
    this.listed,
    this.subType = DisplaySubType.comfortable,
    this.onEdited,
  });

  @override
  Widget build(BuildContext context) {
    final entry = simklEntryOf(hit, listed: listed);
    final listedEntry = listed;
    final lists = SimklListService.of(hit.media.kind);
    final actions = SimklEntryActions(
      onOpen: (_) => onOpen(),
      onEdit: (_) async {
        final result = await showSimklEditSheet(context, listedEntry ?? entry, service: lists);
        if (result is! ListEditUnchanged) onEdited?.call();
      },
      // "+" of a title off the list: Simkl's "Add to list action" (add at once or the sheet).
      onQuickAdd: (_) async {
        final result = await simklAddOrEdit(context, entry, service: lists);
        if (result is! ListEditUnchanged) onEdited?.call();
      },
      onStep: null,
      canStep: (_) => false,
      busy: EntryActions.idleBusy,
    );
    final style = EntryCardStyle.fromPreferences(Preferences.general, showStatus: listedEntry != null);
    final now = DateTime.now();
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

/// The results as a sliver: the list's grid ([columns] per row) or its rows.
Widget simklResultsSliver(
  BuildContext context, {
  required List<SimklSearchHit> hits,
  required bool grid,
  required Map<int, ListEntryView> listed,
  required void Function(SimklSearchHit hit) onOpen,
  VoidCallback? onEdited,
  int columns = 3,
}) {
  Widget card(int i, {required bool grid, required DisplaySubType subType}) => SimklResultCard(
        key: ValueKey('simkl-hit-${hits[i].media.simklId}'),
        hit: hits[i],
        listed: listed[hits[i].media.simklId],
        grid: grid,
        subType: subType,
        onOpen: () => onOpen(hits[i]),
        onEdited: onEdited,
      );
  if (!grid) {
    return SliverFixedExtentList.builder(
      itemExtent: listRowExtent(DisplaySubType.comfortable),
      itemCount: hits.length,
      itemBuilder: (_, i) => card(i, grid: false, subType: DisplaySubType.comfortable),
    );
  }
  const subType = DisplaySubType.comfortable;
  return SliverPadding(
    padding: listGridPadding(subType),
    sliver: SliverGrid.builder(
      gridDelegate: listGridDelegate(
        ListDisplay(type: DisplayType.grid, subType: subType, gridColumns: columns),
        textScaler: MediaQuery.textScalerOf(context),
      ),
      itemCount: hits.length,
      itemBuilder: (_, i) => card(i, grid: true, subType: subType),
    ),
  );
}

/// A recently opened title as a hit (the recent row draws the same cards).
SimklSearchHit simklHitOf(SimklMedia media) => SimklSearchHit.ofMedia(media);
