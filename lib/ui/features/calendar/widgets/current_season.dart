import 'package:mywatchlist/domain/models/enums.dart' show SeasonType;
import 'package:mywatchlist/data/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/data/services/api/MAL/mal_api.dart';
import 'package:mywatchlist/data/cache/session_memo.dart';

/// Every anime of the current MAL season (500 titles), asked once for the calendar and the
/// home screen widgets: cover, list status and episode count, by id.
///
/// Kept for the session ([keepFor]); the list statuses it holds are only a fallback, the
/// app's list status cache is read first, so a status changed meanwhile shows at once.
abstract final class CurrentSeason {
  static const List<String> fields = [
    'main_picture',
    'my_list_status',
    'num_episodes',
    'nsfw',
  ];

  static const Duration keepFor = Duration(minutes: 30);

  /// Asks MAL for one season; tests replace it.
  static Future<Map<int, Anime>> Function(SeasonType season, int year) fetch = _fetch;

  static final SessionMemo<Map<int, Anime>> _memo = SessionMemo(
    keepFor: keepFor,
    maxEntries: 2,
    // MAL always lists titles for a season: an empty answer is another page.
    isComplete: (season) => season.isNotEmpty,
  );

  static Future<Map<int, Anime>> _fetch(SeasonType season, int year) async {
    // Always ask with nsfw=1 so adult/R+ seasonal anime still receive their cover
    // and nsfw flag on the calendar (masked with a spoiler when Adult Content is off).
    final result = await MalApi.getAnimeSeasonalResult(
      season,
      year,
      limit: 500,
      fields: fields,
      nsfw: true,
    );
    return {for (final a in result.data) a.id: a};
  }

  /// The season's anime by id; [force] asks MAL again (pull to refresh).
  static Future<Map<int, Anime>> load({bool force = false}) {
    final season = MalApi.getSeasonType();
    final year = MalApi.getCurrentSeasonYear();
    return _memo.get('${season.name}-$year', () => fetch(season, year), force: force);
  }

  static void clear() => _memo.clear();
}
