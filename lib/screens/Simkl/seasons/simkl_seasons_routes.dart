import 'package:flutter/material.dart';
import 'package:mywatchlist/screens/Simkl/seasons/simkl_season_screen.dart';
import 'package:mywatchlist/screens/Simkl/seasons/simkl_season_watch.dart';
import 'package:mywatchlist/screens/Simkl/seasons/simkl_seasons_screen.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_client.dart';

export 'package:mywatchlist/screens/Simkl/seasons/simkl_episode_sheet.dart' show showSimklEpisodeSheet;
export 'package:mywatchlist/widgets/Simkl/seasons/simkl_seasons_row.dart' show SimklSeasonsRow;

/// Opens the seasons of the TMDB show [tmdbTvId] (the Simkl title [simklId], [title] in the
/// app bar). [kind] is the Simkl catalogue (TV show by default; anime maps the user's progress
/// differently, see [SimklSeasonWatch]). [client] and [watch] are for tests.
Future<void> openSimklSeasons(
  BuildContext context, {
  required int tmdbTvId,
  required int simklId,
  required String title,
  SimklKind? kind,
  SimklTmdbClient? client,
  SimklSeasonWatch? watch,
}) =>
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => SimklSeasonsScreen(
        tmdbTvId: tmdbTvId,
        simklId: simklId,
        title: title,
        kind: kind ?? SimklKind.tv,
        client: client,
        watch: watch,
      ),
    ));

/// Opens season [seasonNumber] (0 = specials) of the TMDB show [tmdbTvId]: its episodes, each
/// opening the episode sheet.
Future<void> openSimklSeason(
  BuildContext context, {
  required int tmdbTvId,
  required int seasonNumber,
  required int simklId,
  required String title,
  SimklKind? kind,
  SimklTmdbClient? client,
  SimklSeasonWatch? watch,
}) =>
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => SimklSeasonScreen(
        tmdbTvId: tmdbTvId,
        seasonNumber: seasonNumber,
        simklId: simklId,
        title: title,
        kind: kind ?? SimklKind.tv,
        client: client,
        watch: watch,
      ),
    ));
