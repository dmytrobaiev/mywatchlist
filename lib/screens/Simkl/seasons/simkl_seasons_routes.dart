import 'package:flutter/material.dart';
import 'package:mywatchlist/screens/Simkl/seasons/simkl_episode_sheet.dart';
import 'package:mywatchlist/screens/Simkl/seasons/simkl_season_screen.dart';
import 'package:mywatchlist/screens/Simkl/seasons/simkl_season_watch.dart';
import 'package:mywatchlist/screens/Simkl/seasons/simkl_seasons_screen.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_client.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_season.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

export 'package:mywatchlist/screens/Simkl/seasons/simkl_episode_sheet.dart' show showSimklEpisodeSheet;
export 'package:mywatchlist/widgets/Simkl/seasons/simkl_seasons_row.dart' show SimklSeasonsRow;

/// Opens the seasons of the TMDB show [tmdbTvId] (the Simkl title [simklId], [title] in the
/// app bar). [kind] is the Simkl catalogue (TV show by default; anime maps the user's progress
/// differently, see [SimklSeasonWatch]). [client] and [watch] are for tests.
///
/// Resolves to the title's list entry once the user marked episodes there (null when nothing
/// was written), so the title page can show the new progress.
Future<ListEntryView?> openSimklSeasons(
  BuildContext context, {
  required int tmdbTvId,
  required int simklId,
  required String title,
  SimklKind? kind,
  SimklTmdbClient? client,
  SimklSeasonWatch? watch,
}) =>
    _withWatch(
      watch,
      simklId,
      kind ?? SimklKind.tv,
      (w) => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => SimklSeasonsScreen(
          tmdbTvId: tmdbTvId,
          simklId: simklId,
          title: title,
          kind: kind ?? SimklKind.tv,
          client: client,
          watch: w,
        ),
      )),
    );

/// Opens season [seasonNumber] (0 = specials) of the TMDB show [tmdbTvId]: its episodes, each
/// opening the episode sheet. Resolves like [openSimklSeasons].
Future<ListEntryView?> openSimklSeason(
  BuildContext context, {
  required int tmdbTvId,
  required int seasonNumber,
  required int simklId,
  required String title,
  SimklKind? kind,
  SimklTmdbClient? client,
  SimklSeasonWatch? watch,
}) =>
    _withWatch(
      watch,
      simklId,
      kind ?? SimklKind.tv,
      (w) => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => SimklSeasonScreen(
          tmdbTvId: tmdbTvId,
          seasonNumber: seasonNumber,
          simklId: simklId,
          title: title,
          kind: kind ?? SimklKind.tv,
          client: client,
          watch: w,
        ),
      )),
    );

/// Opens the TMDB episode sheet of episode [number] of season [seasonNumber] of the show
/// [tmdbTvId], with the season's other episodes behind its switcher. Resolves to false when
/// TMDB does not answer or has no such episode (nothing opened: the caller shows another
/// sheet); else, once the sheet is closed, to true and to the entry when a mark was written.
Future<(bool opened, ListEntryView? saved)> openSimklTmdbEpisode(
  BuildContext context, {
  required int tmdbTvId,
  required int seasonNumber,
  required int number,
  required int simklId,
  SimklKind? kind,
  SimklTmdbClient? client,
  SimklSeasonWatch? watch,
}) async {
  final tmdb = client ?? SimklTmdbClient.instance;
  final answers = await Future.wait([tmdb.season(tmdbTvId, seasonNumber), tmdb.tv(tmdbTvId)]);
  final season = SimklTmdbSeason.fromJson(answers[0]);
  final index = season?.episodes.indexWhere((e) => e.number == number) ?? -1;
  if (season == null || index < 0 || !context.mounted) return (false, null);
  final show = SimklTmdbShowSeasons.fromJson(answers[1]);
  final saved = await _withWatch(
    watch,
    simklId,
    kind ?? SimklKind.tv,
    (w) => showSimklEpisodeSheet(
      context,
      tmdbTvId: tmdbTvId,
      episodes: season.episodes,
      index: index,
      imdbId: show?.imdbId,
      fallbackUrl: season.posterLargeUrl,
      watch: w,
    ),
  );
  return (true, saved);
}

/// Runs [open] with [watch], or with a watch of its own (loaded here, disposed after), and
/// resolves to the entry when a mark was written.
Future<ListEntryView?> _withWatch(
  SimklSeasonWatch? watch,
  int simklId,
  SimklKind kind,
  Future<void> Function(SimklSeasonWatch watch) open,
) async {
  final w = watch ?? (SimklSeasonWatch(simklId: simklId, kind: kind)..load());
  try {
    await open(w);
    return w.changed ? w.entry : null;
  } finally {
    if (watch == null) w.dispose();
  }
}
