import 'package:mywatchlist/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';

/// MAL details of the anime and manga pages opened this session, so that opening one again
/// shows it at once. In memory only, the [capacity] most recent pages.
class DetailMemory {
  DetailMemory({
    this.capacity = 40,
    this.freshFor = const Duration(minutes: 10),
    ListStatusCache? cache,
    DateTime Function()? clock,
  })  : _cache = cache,
        _clock = clock ?? DateTime.now;

  static final DetailMemory instance = DetailMemory();

  final int capacity;

  /// Details younger than this are not asked again, unless the list entry changed since.
  final Duration freshFor;
  final ListStatusCache? _cache;
  final DateTime Function() _clock;

  final Map<String, ({MalAnime content, DateTime at, CachedListStatus? entry})> _items = {};

  ListStatusCache get _statuses => _cache ?? ListStatusCache.instance;

  static String _key(String category, int id) => '$category:$id';

  CachedListStatus? _entryOf(String category, int id) =>
      _statuses.entryOf(id, category: category == 'manga' ? 'manga' : 'anime');

  /// The kept details of [id], or null.
  MalAnime? read(String category, int id) {
    final key = _key(category, id);
    final kept = _items.remove(key);
    if (kept == null) return null;
    _items[key] = kept; // most recent last
    return kept.content;
  }

  /// Whether the kept details of [id] can be shown without asking MAL: young enough, and the
  /// list entry (status, score, progress) is the same as when they were read.
  bool isFresh(String category, int id) {
    final kept = _items[_key(category, id)];
    return kept != null &&
        _clock().difference(kept.at) < freshFor &&
        kept.entry == _entryOf(category, id);
  }

  /// Whether the list entry read now ([after]) differs from the one the kept details hold
  /// ([before]): added, removed, or changed (MAL moves `updated_at` on every change).
  static bool entryChanged(MyListStatus? before, MyListStatus? after) {
    if (before == null || after == null) return before != after;
    return before.updatedAt != after.updatedAt || before.status != after.status;
  }

  void write(String category, int id, MalAnime content) {
    final key = _key(category, id);
    _items.remove(key);
    _items[key] = (content: content, at: _clock(), entry: _entryOf(category, id));
    while (_items.length > capacity) {
      _items.remove(_items.keys.first);
    }
  }

  void evict(String category, int id) => _items.remove(_key(category, id));

  void clear() => _items.clear();
}
