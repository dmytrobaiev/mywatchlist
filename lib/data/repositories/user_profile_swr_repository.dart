import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/data/cache/query_cache.dart';

/// Persistent SWR Data Layer repository for user profiles across all trackers
/// (`memory -> SQLite query_cache -> network`).
class UserProfileSwrRepository {
  UserProfileSwrRepository({QueryCache? cache}) : _cache = cache;

  final QueryCache? _cache;
  QueryCache get cache => _cache ?? QueryCache.instance;

  static const Duration defaultStaleAfter = Duration(minutes: 15);
  static const Duration defaultExpireAfter = Duration(days: 7);

  static String cacheKey({
    required AccountType tracker,
    required String username,
    String section = 'overview',
  }) =>
      'profile:${tracker.name}:${username.trim().toLowerCase()}:$section';

  Stream<QuerySnapshot<T>> watchProfile<T>({
    required AccountType tracker,
    required String username,
    required Future<T> Function() fetcher,
    required String Function(T value) encode,
    required T Function(String raw) decode,
    String section = 'overview',
    Duration staleAfter = defaultStaleAfter,
    Duration expireAfter = defaultExpireAfter,
    bool forceRefresh = false,
  }) {
    final normUser = username.trim().toLowerCase();
    final key = cacheKey(
      tracker: tracker,
      username: normUser,
      section: section,
    );
    return cache.watch<T>(
      key: key,
      fetcher: fetcher,
      encode: encode,
      decode: decode,
      staleAfter: staleAfter,
      expireAfter: expireAfter,
      tags: <String>{
        'profile',
        'profile:${tracker.name}',
        'profile:${tracker.name}:$normUser',
      },
      tracker: tracker,
      forceRefresh: forceRefresh,
    );
  }

  Future<void> invalidateUser(AccountType tracker, String username) =>
      cache.invalidateByTag(
        'profile:${tracker.name}:${username.trim().toLowerCase()}',
      );

  Future<void> invalidateTracker(AccountType tracker) =>
      cache.invalidateByTag('profile:${tracker.name}');
}
