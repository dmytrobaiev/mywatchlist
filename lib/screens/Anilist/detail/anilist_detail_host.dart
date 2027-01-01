import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_data.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_media_detail.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_social_service.dart';

/// What the sections of the AniList title page ask the screen: open another page, write to
/// the user's AniList (only on the user's tap), load the lazy parts. The screen implements
/// it; tests pass a fake.
abstract interface class AnilistDetailHost {
  AnilistSocialService get social;

  /// The clock of the countdowns (tests).
  DateTime now();

  /// Bumped by a pull to refresh: the lazy blocks (recent activity) load again.
  int get generation;

  /// The characters of the Characters section, each with its Japanese voice actor like
  /// MAL's title page (null while the page loads).
  List<AnilistCastEdge>? get characters;

  void openTitle(AnilistTitleRef ref);

  /// The AniList editor of a linked title (long press on its card).
  Future<void> editLinked(AnilistTitleRef ref);

  /// The user's entry: the editor.
  Future<void> edit();

  void vote(AnilistRecommendation r, AnilistRecommendationVote vote);

  void openEpisode(AnilistEpisode episode);
  void openEpisodes();
  void openAllCharacters();
  void openAllStaff();
  void openAllRecommendations();
  void openAllReviews();
  void openAllThreads();
  void openActivity();

  /// The title's latest activities (the Community section's block), kept with the page.
  Future<List<AnilistActivity>> recentActivity();

  /// Entries of the title's watch order once its franchise is known (read by the watch order
  /// in this session), else null: the Related link then says "Watch order".
  int? get franchiseEntries;

  /// The watch order of the title; [graph] its relation graph.
  void openWatchOrder({bool graph = false});

  void openUrl(String url);
  void playTrailer(AnilistTrailer trailer);
}
