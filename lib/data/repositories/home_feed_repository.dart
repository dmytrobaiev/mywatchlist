import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/data/cache/query_cache.dart';

/// Persistent Stale-While-Revalidate (SWR) Data Layer repository for Home feed
/// sections across all trackers (`memory -> SQLite query_cache -> network`).
class HomeFeedRepository {
  HomeFeedRepository({QueryCache? cache}) : _cache = cache;

  final QueryCache? _cache;
  QueryCache get cache => _cache ?? QueryCache.instance;

  static const Duration defaultStaleAfter = Duration(minutes: 10);
  static const Duration defaultExpireAfter = Duration(days: 3);

  static String cacheKey({
    required AccountType tracker,
    required String sectionKey,
    String? userScope,
  }) =>
      userScope == null || userScope.isEmpty
          ? 'home:${tracker.name}:$sectionKey'
          : 'home:${tracker.name}:$userScope:$sectionKey';

  Stream<QuerySnapshot<T>> watchSection<T>({
    required AccountType tracker,
    required String sectionKey,
    required Future<T> Function() fetcher,
    required String Function(T value) encode,
    required T Function(String raw) decode,
    String? userScope,
    Duration staleAfter = defaultStaleAfter,
    Duration expireAfter = defaultExpireAfter,
    bool forceRefresh = false,
  }) {
    final key = cacheKey(
      tracker: tracker,
      sectionKey: sectionKey,
      userScope: userScope,
    );
    return cache.watch<T>(
      key: key,
      fetcher: fetcher,
      encode: encode,
      decode: decode,
      staleAfter: staleAfter,
      expireAfter: expireAfter,
      tags: <String>{'home', 'home:${tracker.name}', 'home:section:$sectionKey'},
      tracker: tracker,
      forceRefresh: forceRefresh,
    );
  }

  Future<T> fetchSection<T>({
    required AccountType tracker,
    required String sectionKey,
    required Future<T> Function() fetcher,
    required String Function(T value) encode,
    required T Function(String raw) decode,
    String? userScope,
    Duration staleAfter = defaultStaleAfter,
    Duration expireAfter = defaultExpireAfter,
    bool forceRefresh = false,
  }) {
    final key = cacheKey(
      tracker: tracker,
      sectionKey: sectionKey,
      userScope: userScope,
    );
    return cache.fetch<T>(
      key: key,
      fetcher: fetcher,
      encode: encode,
      decode: decode,
      staleAfter: staleAfter,
      expireAfter: expireAfter,
      tags: <String>{'home', 'home:${tracker.name}', 'home:section:$sectionKey'},
      tracker: tracker,
      forceRefresh: forceRefresh,
    );
  }

  Future<void> invalidateTracker(AccountType tracker) =>
      cache.invalidateByTag('home:${tracker.name}');

  Future<void> invalidateSection(String sectionKey) =>
      cache.invalidateByTag('home:section:$sectionKey');
}
