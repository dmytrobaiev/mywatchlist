import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Simkl/seasons/simkl_season_screen.dart';
import 'package:mywatchlist/screens/Simkl/seasons/simkl_season_watch.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_client.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_season.dart';
import 'package:mywatchlist/widgets/Simkl/person/simkl_person_widgets.dart' show SimklPersonMessage;
import 'package:mywatchlist/widgets/Simkl/seasons/simkl_season_widgets.dart';

/// Every TMDB season of a Simkl show or anime (specials last): poster, name, year, episode
/// count, rating, overview, and the user's watched share when it maps. A tap opens the season.
class SimklSeasonsScreen extends StatefulWidget {
  final int tmdbTvId;
  final int simklId;
  final String title;
  final SimklKind kind;
  final SimklTmdbClient? client;
  final SimklSeasonWatch? watch;

  const SimklSeasonsScreen({
    super.key,
    required this.tmdbTvId,
    required this.simklId,
    required this.title,
    this.kind = SimklKind.tv,
    this.client,
    this.watch,
  });

  @override
  State<SimklSeasonsScreen> createState() => _SimklSeasonsScreenState();
}

class _SimklSeasonsScreenState extends State<SimklSeasonsScreen> {
  SimklTmdbClient get _client => widget.client ?? SimklTmdbClient.instance;

  late final SimklSeasonWatch _watch =
      widget.watch ?? SimklSeasonWatch(simklId: widget.simklId, kind: widget.kind);
  late Future<SimklTmdbShowSeasons?> _future = _load();

  Future<SimklTmdbShowSeasons?> _load() async {
    final show = SimklTmdbShowSeasons.fromJson(await _client.tv(widget.tmdbTvId));
    if (widget.kind == SimklKind.anime && _watch.animeSeason == null && show?.regularSeasonCount == 1) {
      _watch.animeSeason = show!.seasons.firstWhere((s) => !s.isSpecials).number;
    }
    return show;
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
      body: FutureBuilder<SimklTmdbShowSeasons?>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final show = snap.data;
          if (show == null) {
            return SimklPersonMessage.error(height: 300, onRetry: () => setState(() => _future = _load()));
          }
          if (show.seasons.isEmpty) {
            return SimklPersonMessage(icon: Icons.video_library_outlined, message: S.current.Sks_No_Seasons, height: 300);
          }
          final current = show.currentSeason;
          return ListView.separated(
            padding: EdgeInsets.only(top: 4, bottom: 16 + MediaQuery.viewPaddingOf(context).bottom),
            itemCount: show.seasons.length,
            separatorBuilder: (a, b) => const Divider(height: 1, indent: 100),
            itemBuilder: (context, i) {
              final s = show.seasons[i];
              return SimklSeasonTile(
                season: s,
                current: show.regularSeasonCount > 1 && s.number == current,
                watched: _watch.watchedIn(s.number, s.episodeCount),
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => SimklSeasonScreen(
                    tmdbTvId: widget.tmdbTvId,
                    seasonNumber: s.number,
                    simklId: widget.simklId,
                    title: widget.title,
                    kind: widget.kind,
                    client: widget.client,
                    watch: _watch,
                  ),
                )),
              );
            },
          );
        },
      ),
    );
  }
}
