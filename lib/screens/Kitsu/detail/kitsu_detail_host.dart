import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_data.dart' show KitsuRanking;
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';

/// What the sections of the Kitsu title page ask the screen: open another page, write to the
/// user's Kitsu library (only on the user's tap), load the lazy parts. The screen implements
/// it; tests pass a fake.
abstract interface class KitsuDetailHost {
  /// The clock of the countdowns (tests).
  DateTime now();

  /// Bumped by a pull to refresh: the lazy blocks load again.
  int get generation;

  void openTitle(KitsuMediaRef ref);

  /// The user's entry: Kitsu's edit sheet.
  Future<void> edit();

  /// The episodes or chapters shown by the page: the first page of the read, or the page
  /// around the user's progress once it is read.
  KitsuConnection<KitsuUnit> get shownUnits;

  void openUnit(KitsuUnit unit);
  void openUnits();
  void openAllCharacters();
  void openAllStaff();
  void openAllReactions();
  void openPosts();
  void openPost(KitsuPost post);
  void openCategory(KitsuCategory category);
  void openCompany(KitsuProduction production);

  /// The titles a ranking counts, in its order.
  void openRanking(KitsuRanking ranking);

  /// The first characters with their voices (JSON:API), read when the Characters section comes
  /// near; a pull to refresh reads them again.
  Future<KitsuConnection<KitsuCharacterRole>?> cast();

  /// Those characters when they are kept and fresh: the section opens filled, nothing sent.
  KitsuConnection<KitsuCharacterRole>? get keptCast;

  /// The rating histogram, read when the Score stats section comes near.
  Future<KitsuRatingFrequencies?> ratings();

  /// Entries of the title's watch order once the watch order knows them, else null: the
  /// Related link then says "Watch order".
  int? get franchiseEntries;

  /// The watch order of the title (the relation graph opens from there).
  void openWatchOrder();

  void openUrl(String url);
  void playTrailer(String youtubeId);
}
