import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Simkl/seasons/simkl_episode_sheet.dart';
import 'package:mywatchlist/screens/Simkl/seasons/simkl_season_watch.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_client.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_season.dart';
import 'package:mywatchlist/widgets/Simkl/media/simkl_media_sections.dart' show SimklExpandableText;
import 'package:mywatchlist/widgets/Simkl/person/simkl_person_widgets.dart' show SimklPersonMessage;
import 'package:mywatchlist/widgets/Simkl/seasons/simkl_season_widgets.dart';
import 'package:mywatchlist/widgets/common/image_preview.dart';

/// One TMDB season of a Simkl show or anime: header (poster, name, air date, rating, overview),
/// then its episodes in the look of MAL's episode list; a tap opens [showSimklEpisodeSheet].
class SimklSeasonScreen extends StatefulWidget {
  final int tmdbTvId;
  final int seasonNumber;
  final int simklId;
  final String title;
  final SimklKind kind;
  final SimklTmdbClient? client;

  /// The user's progress; built (and loaded) by the screen when null.
  final SimklSeasonWatch? watch;

  const SimklSeasonScreen({
    super.key,
    required this.tmdbTvId,
    required this.seasonNumber,
    required this.simklId,
    required this.title,
    this.kind = SimklKind.tv,
    this.client,
    this.watch,
  });

  @override
  State<SimklSeasonScreen> createState() => _SimklSeasonScreenState();
}

class _SimklSeasonScreenState extends State<SimklSeasonScreen> {
  SimklTmdbClient get _client => widget.client ?? SimklTmdbClient.instance;

  late final SimklSeasonWatch _watch =
      widget.watch ?? SimklSeasonWatch(simklId: widget.simklId, kind: widget.kind);
  late Future<(SimklTmdbSeason?, SimklTmdbShowSeasons?)> _future = _load();

  Future<(SimklTmdbSeason?, SimklTmdbShowSeasons?)> _load() async {
    final results = await Future.wait([
      _client.season(widget.tmdbTvId, widget.seasonNumber),
      _client.tv(widget.tmdbTvId),
    ]);
    final show = SimklTmdbShowSeasons.fromJson(results[1]);
    if (widget.kind == SimklKind.anime && _watch.animeSeason == null && show?.regularSeasonCount == 1) {
      _watch.animeSeason = show!.seasons.firstWhere((s) => !s.isSpecials).number;
    }
    return (SimklTmdbSeason.fromJson(results[0]), show);
  }

  @override
  void initState() {
    super.initState();
    _watch.addListener(_changed);
    if (widget.watch == null) _watch.load();
  }

  @override
  void dispose() {
    _watch.removeListener(_changed);
    if (widget.watch == null) _watch.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: FutureBuilder<(SimklTmdbSeason?, SimklTmdbShowSeasons?)>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final season = snap.data?.$1;
          if (season == null) {
            return SimklPersonMessage.error(
              height: 300,
              onRetry: () => setState(() => _future = _load()),
            );
          }
          final show = snap.data?.$2;
          final episodes = season.episodes;
          return ListView.builder(
            padding: EdgeInsets.only(bottom: 16 + MediaQuery.viewPaddingOf(context).bottom),
            itemCount: episodes.isEmpty ? 2 : episodes.length + 1,
            itemBuilder: (context, i) {
              if (i == 0) return _SeasonHeader(season: season);
              if (episodes.isEmpty) {
                return SimklPersonMessage(icon: Icons.movie_outlined, message: S.current.Ep_Empty, height: 200);
              }
              final e = episodes[i - 1];
              final last = show?.lastAired;
              return SimklEpisodeTile(
                episode: e,
                watched: _watch.isWatched(e.season, e.number),
                next: _watch.isNext(e.season, e.number),
                latest: last != null && last.season == e.season && last.number == e.number,
                fallbackUrl: season.posterLargeUrl,
                onTap: () => showSimklEpisodeSheet(
                  context,
                  tmdbTvId: widget.tmdbTvId,
                  episodes: episodes,
                  index: i - 1,
                  imdbId: show?.imdbId,
                  fallbackUrl: season.posterLargeUrl,
                  watch: _watch,
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _SeasonHeader extends StatelessWidget {
  final SimklTmdbSeason season;

  const _SeasonHeader({required this.season});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final s = season;
    final date = simklSeasonDate(context, s.firstAired);
    final rating = s.rating;
    final metaStyle = theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant);
    final posters = [
      for (final p in s.posters)
        if (SimklTmdbImages.original(p) case final url?) url,
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GestureDetector(
                onTap: posters.isEmpty ? null : () => zoomInImageList(context, posters),
                child: SimklSeasonPoster(url: s.posterUrl, number: s.number, width: 100, height: 150),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(simklSeasonName(s.number, s.name), style: theme.textTheme.titleLarge),
                    const SizedBox(height: 6),
                    if (date.isNotEmpty) Text(date, style: metaStyle),
                    Text(S.current.Sks_Episode_Count(s.episodes.length), style: metaStyle),
                    if (rating != null) ...[
                      const SizedBox(height: 6),
                      SimklStarScore(rating, size: 18, style: theme.textTheme.titleMedium),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (s.overview != null) ...[
            const SizedBox(height: 14),
            SimklExpandableText(s.overview!, maxLines: 4, style: theme.textTheme.bodyMedium),
          ],
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}
