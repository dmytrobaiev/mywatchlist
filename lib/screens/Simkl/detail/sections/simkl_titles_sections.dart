import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Simkl/detail/simkl_detail_data.dart';
import 'package:mywatchlist/screens/Simkl/detail/simkl_detail_host.dart';
import 'package:mywatchlist/screens/Simkl/detail/simkl_detail_sections.dart';
import 'package:mywatchlist/screens/Simkl/relations/simkl_relations_routes.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_relations_model.dart' show simklRelationWord;
import 'package:mywatchlist/services/api/SimKl/simkl_detail_models.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_title.dart';
import 'package:mywatchlist/widgets/Simkl/detail/simkl_detail_widgets.dart';
import 'package:mywatchlist/widgets/Simkl/media/simkl_media_format.dart';
import 'package:mywatchlist/widgets/Simkl/media/simkl_media_lists.dart' show SimklListScreen;
import 'package:mywatchlist/widgets/Simkl/relations/simkl_related_summary.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

/// The card view of a title linked by Simkl, with the user's status and progress when it is on
/// their list.
ListEntryView simklLinkedEntry(SimklDetailData data, SimklLinkedTitle item, {String? caption}) {
  final kind = item.kind ?? data.kind;
  final mine = kind == data.kind ? data.byId[item.simklId] : null;
  return ListEntryView(
    id: item.simklId,
    category: kind.category,
    title: item.title,
    imageUrl: item.posterUrl,
    largeImageUrl: item.posterUrl,
    mediaType: item.animeType,
    total: mine?.total ?? 0,
    genres: [
      if (caption != null && caption.isNotEmpty)
        caption
      else if (SimklFormat.type(item.animeType) case final t?)
        t
      else if (item.year != null)
        '${item.year}',
    ],
    status: mine?.status,
    score: mine?.score ?? 0,
    progress: mine?.progress ?? 0,
  );
}

/// The card view of a TMDB title (not on Simkl's list until it is opened).
ListEntryView simklTmdbEntry(SimklTmdbTitleRef ref) => ListEntryView(
      id: ref.id,
      category: ref.isTv ? 'tv' : 'movie',
      title: ref.title,
      imageUrl: ref.posterUrl,
      largeImageUrl: ref.posterUrl,
      meanScore: (ref.voteAverage ?? 0) > 0 && ref.voteCount > 0 ? ref.voteAverage : null,
      genres: [if (ref.year != null) '${ref.year}'],
    );

/// What the Related section shows: a movie's collection, Simkl's relations, else (a show
/// without relations) TMDB's recommendations.
enum SimklRelatedSource { collection, relations, tmdbRecommendations }

SimklRelatedSource? simklRelatedSource(SimklDetailData data) {
  final t = data.title;
  if (t == null) return null;
  final parts = data.tmdb?.collection?.parts ?? const [];
  if (data.isMovie && parts.length > 1) return SimklRelatedSource.collection;
  if (t.relations.isNotEmpty) return SimklRelatedSource.relations;
  if (!data.isMovie && !data.isAnime && (data.tmdb?.recommendations.isNotEmpty ?? false)) {
    return SimklRelatedSource.tmdbRecommendations;
  }
  return null;
}

/// Related: the movies of the collection in release order, the anime / show relations (with
/// their relation), or TMDB's recommendations for a show without any: the MAL page's Related
/// section ("Watch order" next to the title, "View All (N)" at the end of the row opens every relation
/// grouped by type; the graph is in the watch order's app bar).
SimklDetailSection? simklRelatedSection(SimklDetailData data, SimklDetailHost host) {
  final source = simklRelatedSource(data);
  if (source == null) return null;
  final t = data.title!;
  late final List<ListEntryView> entries;
  late final void Function(int) open;
  void Function(int)? edit;
  void Function(int)? quickAdd;
  switch (source) {
    case SimklRelatedSource.collection:
      final parts = data.tmdb!.collection!.parts;
      entries = [for (final p in parts) simklTmdbEntry(p)];
      open = (i) {
        if (parts[i].id != data.tmdb!.id) host.openTmdbTitle(parts[i].id, isTv: false);
      };
    case SimklRelatedSource.relations:
      entries = [for (final r in t.relations) simklLinkedEntry(data, r, caption: SimklFormat.relation(r.relationType))];
      open = (i) => host.openTitle(t.relations[i]);
      edit = (i) => host.editLinked(t.relations[i]);
      quickAdd = (i) => host.editLinked(t.relations[i], quickAdd: true);
    case SimklRelatedSource.tmdbRecommendations:
      final recs = data.tmdb!.recommendations;
      entries = [for (final r in recs) simklTmdbEntry(r)];
      open = (i) => host.openTmdbTitle(recs[i].id, isTv: recs[i].isTv);
  }
  final watchOrder = source != SimklRelatedSource.tmdbRecommendations ||
      t.franchises.any((f) => f.items.any((i) => i.simklId != t.simklId));
  final seeAll = source == SimklRelatedSource.relations
      ? (BuildContext context) => openSimklRelatedGrid(
            context,
            simklId: t.simklId,
            kind: data.kind,
            title: t.title,
            items: [
              for (final r in t.relations)
                SimklRelatedGridItem(
                  relation: simklRelationWord(r.relationType),
                  label: SimklFormat.relation(r.relationType),
                  view: simklLinkedEntry(data, r),
                  onOpen: () => host.openTitle(r),
                  onEdit: () => host.editLinked(r),
                  onQuickAdd: () => host.editLinked(r, quickAdd: true),
                ),
            ],
          )
      : null;
  return SimklDetailSection(
    SimklSectionType.related,
    Builder(
      builder: (context) => SimklRelatedSummary(
        horizPadding: simklDetailPadding,
        onOpenWatchOrder: watchOrder ? host.openWatchOrder : null,
        entriesCount: host.watchOrderCount,
        row: SimklEntryCardRow(
          entries: entries,
          onOpen: open,
          onEdit: edit,
          onQuickAdd: quickAdd,
          horizPadding: simklDetailPadding,
          onSeeAll: seeAll == null ? null : () => seeAll(context),
        ),
      ),
    ),
    skipTitle: true,
  );
}

/// Recommendations: Simkl's users' picks and TMDB's recommendations (movies and shows; not
/// already in Related), then the similar titles (Simkl's, TMDB's).
SimklDetailSection? simklRecommendationsSection(SimklDetailData data, SimklDetailHost host) {
  final t = data.title;
  if (t == null) return null;
  final tm = data.isAnime ? null : data.tmdb;
  final relatedUsesTmdb = simklRelatedSource(data) == SimklRelatedSource.tmdbRecommendations;
  final seen = <String>{
    for (final r in [...t.recommendations, ...t.similar]) _key(r.title, r.year),
  };
  final tmdbRecs = relatedUsesTmdb
      ? const <SimklTmdbTitleRef>[]
      : [for (final r in tm?.recommendations ?? const <SimklTmdbTitleRef>[]) if (seen.add(_key(r.title, r.year))) r];
  final tmdbSimilar = [
    for (final r in tm?.similar ?? const <SimklTmdbTitleRef>[]) if (seen.add(_key(r.title, r.year))) r,
  ];

  // (card, open, long press: the editor, "+": the add to list action)
  final recs = <(ListEntryView, VoidCallback, VoidCallback?, VoidCallback?)>[
    for (final r in t.recommendations)
      (
        simklLinkedEntry(data, r, caption: _recCaption(r)),
        () => host.openTitle(r),
        () => host.editLinked(r),
        () => host.editLinked(r, quickAdd: true),
      ),
    for (final r in tmdbRecs) (simklTmdbEntry(r), () => host.openTmdbTitle(r.id, isTv: r.isTv), null, null),
  ];
  final similar = <(ListEntryView, VoidCallback, VoidCallback?, VoidCallback?)>[
    for (final r in t.similar)
      (
        simklLinkedEntry(data, r, caption: r.year?.toString()),
        () => host.openTitle(r),
        () => host.editLinked(r),
        () => host.editLinked(r, quickAdd: true),
      ),
    for (final r in tmdbSimilar) (simklTmdbEntry(r), () => host.openTmdbTitle(r.id, isTv: r.isTv), null, null),
  ];
  if (recs.isEmpty && similar.isEmpty) return null;

  Widget row(List<(ListEntryView, VoidCallback, VoidCallback?, VoidCallback?)> items) => SimklEntryCardRow(
        entries: [for (final i in items) i.$1],
        onOpen: (i) => items[i].$2(),
        onEdit: (i) => items[i].$3?.call(),
        onQuickAdd: (i) => items[i].$4?.call(),
        horizPadding: simklDetailPadding,
      );
  return SimklDetailSection(
    SimklSectionType.recommendations,
    Builder(builder: (context) {
      final theme = Theme.of(context);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (recs.isNotEmpty) row(recs),
          if (similar.isNotEmpty) ...[
            if (recs.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(simklDetailPadding + 10, 18, simklDetailPadding, 12),
                child: Text(S.current.Smp_Similar, style: theme.textTheme.titleMedium),
              ),
            row(similar),
          ],
        ],
      );
    }),
  );
}

String _key(String title, int? year) => '${title.trim().toLowerCase()}|${year ?? ''}';

String? _recCaption(SimklLinkedTitle r) {
  final parts = [
    if ((r.usersPercent ?? 0) > 0) SimklFormat.percent(r.usersPercent!),
    if ((r.usersCount ?? 0) > 0) '${SimklFormat.count(r.usersCount!)} ♥',
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}

/// TMDB's user lists that contain the title, as the MAL page's Interest Stacks cards; the
/// arrow lists all of them.
SimklDetailSection? simklListsSection(SimklDetailData data, SimklDetailHost host) {
  final lists = data.tmdb?.lists ?? const <SimklTmdbList>[];
  if (lists.isEmpty) return null;
  final cover = data.coverUrl;
  return SimklDetailSection(
    SimklSectionType.lists,
    SizedBox(
      height: SimklTmdbListCard.height,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: simklDetailPadding),
        itemCount: lists.take(8).length,
        separatorBuilder: (_, __) => const SizedBox(width: 14),
        itemBuilder: (context, i) => SimklTmdbListCard(
          list: lists[i],
          fallbackPicture: cover,
          onTap: () => host.openUrl(lists[i].pageUrl),
        ),
      ),
    ),
    onViewAll: (context) => Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => SimklListScreen<SimklTmdbList>(
        title: S.current.Skd_Tab_Lists,
        initial: lists,
        itemBuilder: (context, l) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: simklDetailPadding, vertical: 6),
          child: SimklTmdbListCard(list: l, fallbackPicture: cover, wide: true, onTap: () => host.openUrl(l.pageUrl)),
        ),
      ),
    )),
  );
}

/// A TMDB list: its picture (the title's poster when the list has none), its name and
/// "5,799 titles · ♥ 3".
class SimklTmdbListCard extends StatelessWidget {
  final SimklTmdbList list;
  final String? fallbackPicture;
  final VoidCallback onTap;
  final bool wide;

  static const double width = 200;
  static const double height = 246;

  const SimklTmdbListCard({
    super.key,
    required this.list,
    required this.onTap,
    this.fallbackPicture,
    this.wide = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final meta = [
      S.current.Skd_List_Items(list.itemCount, SimklFormat.count(list.itemCount)),
      if (list.favoriteCount > 0) '♥ ${SimklFormat.count(list.favoriteCount)}',
    ].join(' · ');
    final picture = ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Stack(fit: StackFit.expand, children: [
        AppImage(
          url: list.pictureUrl ?? fallbackPicture,
          fit: BoxFit.cover,
          placeholderColor: scheme.surfaceContainerHighest,
        ),
        if (list.pictureUrl == null) ColoredBox(color: Colors.black.withValues(alpha: .35)),
        if (list.pictureUrl == null)
          const Center(child: Icon(Icons.playlist_play_rounded, size: 44, color: Colors.white)),
      ]),
    );
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(list.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 2),
        Text(meta,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
        if (wide && list.description != null) ...[
          const SizedBox(height: 6),
          Text(list.description!, maxLines: 3, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall),
        ],
      ],
    );
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: wide
          ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 120, height: 80, child: picture),
              const SizedBox(width: 12),
              Expanded(child: text),
            ])
          : SizedBox(
              width: width,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: width, height: 170, child: picture),
                  const SizedBox(height: 8),
                  text,
                ],
              ),
            ),
    );
  }
}
