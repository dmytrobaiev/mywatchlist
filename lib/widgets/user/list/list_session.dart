import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

/// What one list tab had loaded, kept for the session so that coming back to the tab shows
/// it at once instead of downloading the list again.
class ListSnapshot {
  final List<ListEntryView> entries;
  final bool hasMore;

  /// When the entries came from the tracker (an edit applied on the device keeps it).
  final DateTime loadedAt;

  /// [ListSession.revision] when the snapshot was written.
  final int revision;

  const ListSnapshot({
    required this.entries,
    required this.hasMore,
    required this.loadedAt,
    required this.revision,
  });
}

/// Loaded list tabs and tab counts of the session, by tracker, owner, category and query
/// shape. In memory only: the next start of the app reads the tracker again.
///
/// A snapshot is shown at once; it is checked against the tracker in the background when it
/// is older than [freshFor], or when the list status cache changed since it was written (an
/// edit made on a detail page, a widget, a notification).
class ListSession {
  ListSession({this.freshFor = const Duration(minutes: 5)});

  static final ListSession instance = ListSession();

  final Duration freshFor;

  final Map<String, ListSnapshot> _tabs = {};
  final Map<String, ({Map<ListEntryStatus, int> counts, DateTime at, int revision})> _counts = {};
  final Set<ListStatusCache> _followed = {};
  int _revision = 0;

  /// Bumped on every change of a followed status cache.
  int get revision => _revision;

  /// Counts the changes of [cache] from now on (once per cache).
  void follow(ListStatusCache cache) {
    if (_followed.add(cache)) cache.addListener(_bump);
  }

  void _bump() => _revision++;

  ListSnapshot? read(String key) => _tabs[key];

  void write(String key, {required List<ListEntryView> entries, required bool hasMore, required DateTime loadedAt}) =>
      _tabs[key] = ListSnapshot(entries: entries, hasMore: hasMore, loadedAt: loadedAt, revision: _revision);

  /// Whether [snapshot] can be shown without asking the tracker again at [now].
  bool isFresh(ListSnapshot snapshot, DateTime now) =>
      snapshot.revision == _revision && now.difference(snapshot.loadedAt) < freshFor;

  /// The kept tab counts of [key] when they are fresh at [now], else null.
  Map<ListEntryStatus, int>? counts(String key, DateTime now) {
    final kept = _counts[key];
    if (kept == null || kept.revision != _revision || now.difference(kept.at) >= freshFor) return null;
    return kept.counts;
  }

  /// Keeps tab counts; [loaded] true when they come from the tracker (an adjustment made on
  /// the device keeps the time of the last load).
  void writeCounts(String key, Map<ListEntryStatus, int> counts, DateTime now, {required bool loaded}) {
    final at = loaded ? now : (_counts[key]?.at ?? now);
    _counts[key] = (counts: counts, at: at, revision: _revision);
  }

  /// Forgets every tab (app restarted in place: restored backup, cleared caches).
  void clear() {
    _tabs.clear();
    _counts.clear();
  }
}
