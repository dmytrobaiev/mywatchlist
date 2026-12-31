import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/data/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/data/cache/list_cache/list_status_cache.dart';

class _DetailSnapshot {
  final MalAnime content;
  final CachedListStatus? entry;
  const _DetailSnapshot(this.content, this.entry);
}

/// MAL details of anime and manga pages kept in [QueryCache], so reopening one
/// shows it immediately without re-fetching while fresh and unchanged.
class DetailMemory {
  DetailMemory({
    this.capacity = 40,
    this.freshFor = const Duration(minutes: 10),
    ListStatusCache? cache,
    DateTime Function()? clock,
  })  : _cache = cache,
        _queryCache = (capacity != 40 || clock != null)
            ? QueryCache(maxMemoryEntries: capacity, clock: clock)
            : QueryCache.instance,
        _usesShared = capacity == 40 && clock == null;

  static final DetailMemory instance = DetailMemory();

  final int capacity;

  /// Details younger than this are not asked again, unless the list entry changed since.
  final Duration freshFor;
  final ListStatusCache? _cache;
  final QueryCache _queryCache;
  final bool _usesShared;

  ListStatusCache get _statuses => _cache ?? ListStatusCache.instance;

  static String _key(String category, int id) => 'detail:mal:$category:$id';

  CachedListStatus? _entryOf(String category, int id) =>
      _statuses.entryOf(id, category: category == 'manga' ? 'manga' : 'anime');

  /// The kept details of [id], or null.
  MalAnime? read(String category, int id) {
    final snap = _queryCache.peek<_DetailSnapshot>(_key(category, id));
    return snap?.content;
  }

  /// Whether the kept details of [id] can be shown without asking MAL: young
  /// enough, and the list entry (status, score, progress) is unchanged.
  bool isFresh(String category, int id) {
    final key = _key(category, id);
    if (!_queryCache.isMemoryFresh(key, maxAge: freshFor)) return false;
    final snap = _queryCache.peek<_DetailSnapshot>(key);
    return snap != null && snap.entry == _entryOf(category, id);
  }

  /// Whether the list entry read now ([after]) differs from the one the kept
  /// details hold ([before]).
  static bool entryChanged(MyListStatus? before, MyListStatus? after) {
    if (before == null || after == null) return before != after;
    return before.updatedAt != after.updatedAt || before.status != after.status;
  }

  void write(String category, int id, MalAnime content) {
    _queryCache.putMemory<_DetailSnapshot>(
      _key(category, id),
      _DetailSnapshot(content, _entryOf(category, id)),
      staleAfter: freshFor,
      expireAfter: const Duration(hours: 24),
      tags: const <String>{'detail'},
      tracker: AccountType.myanimelist,
    );
  }

  void evict(String category, int id) =>
      _queryCache.invalidateKey(_key(category, id));

  void clear() {
    if (_usesShared) {
      _queryCache.invalidateByTag('detail');
    } else {
      _queryCache.evictMemory();
    }
  }
}
