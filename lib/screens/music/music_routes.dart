import 'package:flutter/material.dart';
import 'package:mywatchlist/screens/music/home/music_home_screen.dart';
import 'package:mywatchlist/screens/music/home/music_season_screen.dart';
import 'package:mywatchlist/screens/music/library/music_history_screen.dart';
import 'package:mywatchlist/screens/music/library/music_liked_screen.dart';
import 'package:mywatchlist/screens/music/library/music_playlist_screen.dart';
import 'package:mywatchlist/screens/music/library/music_playlists_screen.dart';
import 'package:mywatchlist/screens/music/pages/music_anime_screen.dart';
import 'package:mywatchlist/screens/music/pages/music_artist_screen.dart';
import 'package:mywatchlist/screens/music/pages/music_series_screen.dart';
import 'package:mywatchlist/screens/music/player/music_now_playing_screen.dart';
import 'package:mywatchlist/utils/app_routes.dart';

/// Every way into the music pages (AnimeThemes' openings and endings). The music is the same
/// on MyAnimeList, AniList and Kitsu (not on Simkl: shows and films have no openings); each
/// page reaches the others only through these helpers.
abstract final class MusicRoutes {
  /// The music home: search, random, seasons, playlists. Opened from the home header.
  static Future<void> home(BuildContext context) =>
      AppRoutes.push<void>(context, const MusicHomeScreen());

  /// The songs of a season (`FALL`); the current season when [year] is null.
  static Future<void> season(BuildContext context, {int? year, String? season}) =>
      AppRoutes.push<void>(context, MusicSeasonScreen(year: year, season: season));

  /// The songs of an anime, by its AnimeThemes [slug] or its id on a tracker ([site] `MAL`,
  /// `ANILIST`, `KITSU` and [id]). [title] shows while it loads.
  static Future<void> anime(BuildContext context, {String? slug, String? site, int? id, String? title}) {
    assert(slug != null || (site != null && id != null));
    return AppRoutes.push<void>(context, MusicAnimeScreen(slug: slug, site: site, id: id, title: title));
  }

  /// An artist's songs.
  static Future<void> artist(BuildContext context, String slug, {String? name}) =>
      AppRoutes.push<void>(context, MusicArtistScreen(slug: slug, name: name));

  /// A franchise's songs, anime by anime.
  static Future<void> series(BuildContext context, String slug, {String? title}) =>
      AppRoutes.push<void>(context, MusicSeriesScreen(slug: slug, title: title));

  /// The user's playlists.
  static Future<void> playlists(BuildContext context) =>
      AppRoutes.push<void>(context, const MusicPlaylistsScreen());

  static Future<void> playlist(BuildContext context, int id) =>
      AppRoutes.push<void>(context, MusicPlaylistScreen(id: id));

  static Future<void> liked(BuildContext context) =>
      AppRoutes.push<void>(context, const MusicLikedScreen());

  static Future<void> history(BuildContext context) =>
      AppRoutes.push<void>(context, const MusicHistoryScreen());

  /// The full player: the song playing, its controls, the queue, the video on demand.
  static Future<void> nowPlaying(BuildContext context) => Navigator.of(context).push<void>(
        MaterialPageRoute(fullscreenDialog: true, builder: (_) => const MusicNowPlayingScreen()),
      );
}
