import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Simkl/seasons/simkl_seasons_routes.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_client.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_season.dart';
import 'package:mywatchlist/widgets/Simkl/media/simkl_media_sections.dart' show SimklSection;
import 'package:mywatchlist/widgets/Simkl/seasons/simkl_season_widgets.dart';

/// The Seasons section of a Simkl title page: a row of season cards (the current season
/// marked, specials last) and View all to the seasons list. Nothing while TMDB loads, when it
/// fails, or when the show has no seasons.
class SimklSeasonsRow extends StatefulWidget {
  final int tmdbTvId;
  final int simklId;
  final String title;
  final SimklKind? kind;
  final SimklTmdbClient? client;

  const SimklSeasonsRow({
    super.key,
    required this.tmdbTvId,
    required this.simklId,
    required this.title,
    this.kind,
    this.client,
  });

  @override
  State<SimklSeasonsRow> createState() => _SimklSeasonsRowState();
}

class _SimklSeasonsRowState extends State<SimklSeasonsRow> {
  SimklTmdbClient get _client => widget.client ?? SimklTmdbClient.instance;
  late Future<SimklTmdbShowSeasons?> _future = _load();

  Future<SimklTmdbShowSeasons?> _load() async => SimklTmdbShowSeasons.fromJson(await _client.tv(widget.tmdbTvId));

  @override
  void didUpdateWidget(SimklSeasonsRow old) {
    super.didUpdateWidget(old);
    if (old.tmdbTvId != widget.tmdbTvId) _future = _load();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<SimklTmdbShowSeasons?>(
      future: _future,
      builder: (context, snap) {
        final show = snap.data;
        if (show == null || show.seasons.isEmpty) return const SizedBox.shrink();
        final current = show.regularSeasonCount > 1 ? show.currentSeason : null;
        return SimklSection(
          title: S.current.Sks_Seasons,
          onViewAll: () => openSimklSeasons(
            context,
            tmdbTvId: widget.tmdbTvId,
            simklId: widget.simklId,
            title: widget.title,
            kind: widget.kind,
            client: widget.client,
          ),
          child: SizedBox(
            height: SimklSeasonCard.posterHeight + 52,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: show.seasons.length,
              separatorBuilder: (a, b) => const SizedBox(width: 12),
              itemBuilder: (context, i) {
                final s = show.seasons[i];
                return SimklSeasonCard(
                  season: s,
                  current: s.number == current,
                  onTap: () => openSimklSeason(
                    context,
                    tmdbTvId: widget.tmdbTvId,
                    seasonNumber: s.number,
                    simklId: widget.simklId,
                    title: widget.title,
                    kind: widget.kind,
                    client: widget.client,
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}
