import 'package:flutter/material.dart';
import 'package:mywatchlist/domain/models/constants.dart' show TabType, gotoPage;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/detail/detail_data.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/detail/detail_sections.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/detail/sections/episode_cards.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/detail/sections/section_states.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/episodes/episodes_screen.dart';
import 'package:mywatchlist/data/services/api/MAL/scrapper/episodes_page.dart';
import 'package:mywatchlist/data/services/api/meta/meta_api.dart';
import 'package:mywatchlist/ui/core/widgets/common/media_cards.dart';

/// The episodes of an anime as a row of pictures (#498); the arrow opens the full list.
/// Anime only, from 2 episodes: one episode (a music video, an OVA, a movie…) has no list
/// to show (#532). A movie whose count is still unknown has none either (#494).
DetailSection? episodesSection(DetailData data) {
  if (!data.isAnime || !data.hasContent) return null;
  final type = (data.content?.mediaType ?? data.node?.mediaType)?.toLowerCase();
  final count = data.content?.numEpisodes ?? 0;
  if (count == 1) return null;
  if (type == 'movie' && count == 0) return null;
  return DetailSection(
    TabType.Episodes,
    _EpisodesRow(data: data),
    onViewAll: (context) => gotoPage(
      context: context,
      newPage: EpisodesScreen(
          animeId: data.id, title: data.title, videos: data.videos, coverUrl: data.coverUrl),
    ),
  );
}

class _EpisodesRow extends StatefulWidget {
  final DetailData data;
  const _EpisodesRow({required this.data});

  @override
  State<_EpisodesRow> createState() => _EpisodesRowState();
}

class _EpisodesRowState extends State<_EpisodesRow> with AutomaticKeepAliveClientMixin {
  late Future<EpisodesPage> _future = MalEpisodesPage.load(widget.data.id);
  late final Future<Map<int, MetaEpisode>> _meta = MetaApi.malEpisodes(widget.data.id);

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final s = S.of(context);
    return FutureBuilder<EpisodesPage>(
      future: _future,
      builder: (context, snap) {
        if (snap.hasError) {
          return SectionMessage.error(
            message: s.Ep_Failed,
            onRetry: () => setState(() => _future = MalEpisodesPage.load(widget.data.id)),
          );
        }
        final page = snap.data;
        if (page == null) {
          return const SizedBox(height: 160, child: Center(child: CircularProgressIndicator()));
        }
        if (page.episodes.isEmpty) {
          return SectionMessage(icon: Icons.movie_outlined, message: s.Ep_Empty);
        }
        final cachedMeta = MetaApi.peekMalEpisodes(widget.data.id);
        return FutureBuilder<Map<int, MetaEpisode>>(
          future: _meta,
          initialData: cachedMeta,
          builder: (context, meta) {
            final pending =
                cachedMeta == null && meta.connectionState != ConnectionState.done;
            final extras = EpisodeExtras.of(
              meta.data ?? const {},
              widget.data.videos,
              cover: widget.data.coverUrl,
              pendingMeta: pending,
            );
            return CardRow(
              count: page.episodes.length,
              horizPadding: detailHorizPadding,
              itemBuilder: (_, i) => EpisodeCard(
                animeId: widget.data.id,
                episode: page.episodes[i],
                extras: extras,
                episodes: page.episodes,
              ),
            );
          },
        );
      },
    );
  }
}
