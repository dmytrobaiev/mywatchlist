import 'package:mywatchlist/services/api/SimKl/simkl_detail_models.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_detail_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_list_service.dart' show SimklNextToWatch;
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_client.dart';
import 'package:mywatchlist/widgets/user/list/user_list_adapter.dart' show ListEditResult;

/// What the sections of the Simkl title page ask the screen to do: open another page, write
/// to the user's list (only on the user's tap), load the lazy sub-pages. The screen implements
/// it; tests pass a fake.
abstract interface class SimklDetailHost {
  SimklDetailService get service;
  SimklTmdbClient get tmdbClient;

  /// The clock of the countdowns (tests).
  DateTime now();

  /// A write of the next-episode card is running.
  bool get marking;
  bool get checkingIn;

  /// Bumped by a pull to refresh: the lazy Forums blocks load again.
  int get forumsGeneration;

  /// Simkl's own next episode to watch of [simklId], from the last list pull.
  SimklNextToWatch? nextToWatch(int simklId);

  void openTitle(SimklLinkedTitle item);

  /// Opens the Simkl page of a TMDB title (looked up by its TMDB id).
  void openTmdbTitle(int tmdbId, {required bool isTv});

  /// Opens the list editor of another title (long press on a card). With [quickAdd] (the "+" of
  /// a card off the list), Simkl's "Add to list action" decides: added at once, or the editor.
  /// Completes with what the editor saved (null when nothing opened).
  Future<ListEditResult?> editLinked(SimklLinkedTitle item, {bool quickAdd = false});

  void openPerson(int tmdbPersonId, String name);
  void openFullCast();
  void openSeasons();
  void openSeason(int number);

  /// The watch order of the title (relations, collection or franchise); completes when it is
  /// closed.
  Future<void> openWatchOrder();

  /// How many titles the watch order holds, when the franchise is in memory (no request).
  int? watchOrderCount();

  void openEpisodes();
  void openEpisode(SimklEpisode episode);
  void openReviews();
  void openComments();
  void openMemos();
  void openUrl(String url, {bool external = false});
  void playVideo(String url);

  Future<void> markWatched(int number);
  Future<void> checkIn(int number, {int? season, int? place});
  Future<void> markMovieWatched();
}
