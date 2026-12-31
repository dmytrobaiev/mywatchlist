import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/data/cache/query_cache.dart';

/// Persistent SWR Data Layer repository for Explore strips and Seasonal anime
/// grids (`memory -> SQLite query_cache -> network`).
///
/// Volatile search queries and live forum threads stay RAM-only and do NOT use
/// this persistent disk tier.
class ExploreSeasonalRepository {
  ExploreSeasonalRepository({QueryCache? cache}) : _cache = cache;

  final QueryCache? _cache;
  QueryCache get cache => _cache ?? QueryCache.instance;

  static const Duration defaultStaleAfter = Duration(minutes: 30);
  static const Duration defaultExpireAfter = Duration(days: 7);

  static String exploreKey({
    required AccountType tracker,
    required String category,
    required String strip,
    int page = 1,
  }) =>
      'explore:${tracker.name}:$category:$strip:p$page';

  static String seasonalKey({
    required int year,
    required String season,
    AccountType tracker = AccountType.myanimelist,
  }) =>
      'seasonal:${tracker.name}:$year:${season.toLowerCase()}';

  Stream<QuerySnapshot<T>> watchExploreStrip<T>({
    required AccountType tracker,
    required String category,
    required String strip,
    required Future<T> Function() fetcher,
    required String Function(T value) encode,
    required T Function(String raw) decode,
    int page = 1,
    Duration staleAfter = defaultStaleAfter,
    Duration expireAfter = defaultExpireAfter,
    bool forceRefresh = false,
  }) {
    final key = exploreKey(
      tracker: tracker,
      category: category,
      strip: strip,
      page: page,
    );
    return cache.watch<T>(
      key: key,
      fetcher: fetcher,
      encode: encode,
      decode: decode,
      staleAfter: staleAfter,
      expireAfter: expireAfter,
      tags: <String>{
        'explore',
        'explore:${tracker.name}',
        'explore:${tracker.name}:$category',
      },
      tracker: tracker,
      forceRefresh: forceRefresh,
    );
  }

  Stream<QuerySnapshot<T>> watchSeasonal<T>({
    required int year,
    required String season,
    required Future<T> Function() fetcher,
    required String Function(T value) encode,
    required T Function(String raw) decode,
    AccountType tracker = AccountType.myanimelist,
    Duration staleAfter = defaultStaleAfter,
    Duration expireAfter = defaultExpireAfter,
    bool forceRefresh = false,
  }) {
    final key = seasonalKey(year: year, season: season, tracker: tracker);
    return cache.watch<T>(
      key: key,
      fetcher: fetcher,
      encode: encode,
      decode: decode,
      staleAfter: staleAfter,
      expireAfter: expireAfter,
      tags: <String>{'seasonal', 'seasonal:$year:${season.toLowerCase()}'},
      tracker: tracker,
      forceRefresh: forceRefresh,
    );
  }

  Future<void> invalidateExplore([AccountType? tracker]) =>
      cache.invalidateByTag(
        tracker == null ? 'explore' : 'explore:${tracker.name}',
      );

  Future<void> invalidateSeason(int year, String season) =>
      cache.invalidateByTag('seasonal:$year:${season.toLowerCase()}');
}
