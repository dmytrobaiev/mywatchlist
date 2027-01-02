import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/services/api/SimKl/simkl_client.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_detail_models.dart' show SimklEpisode;
import 'package:mywatchlist/services/api/SimKl/simkl_detail_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_models.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_store.dart';
import 'package:mywatchlist/services/notifications/notification_models.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/user/user_simkl_v2.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

/// A list answer, parsed: the entries, Simkl's next episode of the watching ones, and the items
/// as Simkl sent them (a JSON array), which is what the saved copy holds.
typedef SimklListAnswer = ({List<ListEntryView> items, Map<int, SimklNextToWatch> next, String raw});

/// What a check found that the list shown before it did not have: the entries changed or added,
/// and the ids taken off the list.
typedef SimklListChanges = void Function(SimklKind kind, List<ListEntryView> changed, Set<int> removed);

/// A paused viewing session reported by a scrobbler (`GET /sync/playback/anime`): the title, the
/// episode and how far the viewer got.
class SimklPlayback {
  final int simklId;
  final int? malId;
  final String title;
  final String? posterUrl;
  final int? episode;

  /// 0-100.
  final double progress;
  final DateTime? pausedAt;

  const SimklPlayback({
    required this.simklId,
    this.malId,
    required this.title,
    this.posterUrl,
    this.episode,
    required this.progress,
    this.pausedAt,
  });

  /// The sessions of a playback answer, latest first; items without a Simkl id or a title are skipped.
  static List<SimklPlayback> parseAll(Object? data) {
    if (data is! List) return const [];
    final out = <SimklPlayback>[];
    for (final raw in data) {
      if (raw is! Map) continue;
      final show = raw['show'] is Map
          ? raw['show'] as Map
          : (raw['anime'] is Map ? raw['anime'] as Map : (raw['movie'] is Map ? raw['movie'] as Map : null));
      if (show == null) continue;
      final ids = show['ids'] is Map ? show['ids'] as Map : const {};
      final id = _int(ids['simkl'] ?? ids['simkl_id']);
      final title = show['title'];
      if (id == null || title is! String || title.isEmpty) continue;
      final episode = raw['episode'];
      final poster = show['poster'];
      out.add(SimklPlayback(
        simklId: id,
        malId: _int(ids['mal']),
        title: title,
        posterUrl: poster is String && poster.isNotEmpty ? SimklImages.poster(poster) : null,
        episode: episode is Map ? _int(episode['episode'] ?? episode['number']) : _int(episode),
        progress: ((raw['progress'] as num?)?.toDouble() ?? 0).clamp(0, 100).toDouble(),
        pausedAt: DateTime.tryParse(raw['paused_at'] as String? ?? '')?.toUtc(),
      ));
    }
    out.sort((a, b) {
      final x = a.pausedAt;
      final y = b.pausedAt;
      if (x == null) return y == null ? 0 : 1;
      return y == null ? -1 : y.compareTo(x);
    });
    return out;
  }

  static int? _int(Object? v) => v is num ? v.toInt() : int.tryParse('$v');
}

/// What Simkl says the viewer should watch next (`next_to_watch_info` of a `watching` item,
/// asked with `next_watch_info=yes`): the episode, its title and when it aired or airs.
class SimklNextToWatch {
  /// Shows only: the season of [episode] (anime count episodes from 1 without seasons).
  final int? season;
  final int episode;
  final String? title;
  final DateTime? date;

  const SimklNextToWatch({this.season, required this.episode, this.title, this.date});

  /// Simkl id to next episode, for the items of a list answer that carry the field.
  static Map<int, SimklNextToWatch> parseAll(Object? data, [SimklKind kind = SimklKind.anime]) {
    final list = data is Map ? data[kind.syncKey] : null;
    if (list is! List) return const {};
    final out = <int, SimklNextToWatch>{};
    for (final raw in list) {
      if (raw is! Map) continue;
      final show = raw['show'];
      final ids = show is Map && show['ids'] is Map ? show['ids'] as Map : const {};
      final id = SimklPlayback._int(ids['simkl'] ?? ids['simkl_id']);
      final raw0 = raw['next_to_watch_info'];
      final info = raw0 is Map ? raw0 : const {};
      // Shows: `next_to_watch` names the episode inside its season ("S02E09").
      final code = kind == SimklKind.tv && raw['next_to_watch'] is String
          ? RegExp(r'S(\d+)E(\d+)', caseSensitive: false).firstMatch(raw['next_to_watch'] as String)
          : null;
      if (id == null || (raw0 is! Map && code == null)) continue;
      final episode = code != null ? int.parse(code.group(2)!) : SimklPlayback._int(info['episode']);
      if (episode == null) continue;
      final title = info['title'];
      out[id] = SimklNextToWatch(
        season: code != null ? int.parse(code.group(1)!) : null,
        episode: episode,
        title: title is String && title.trim().isNotEmpty ? title.trim() : null,
        date: DateTime.tryParse(info['date'] is String ? info['date'] as String : '')?.toUtc(),
      );
    }
    return out;
  }
}

/// A second check-in came before Simkl's 20 second per-user lock expired (Simkl answers that
/// with a 400 `RATE_LIMIT`); nothing was sent.
class SimklCheckInTooSoon implements Exception {
  final Duration wait;
  const SimklCheckInTooSoon(this.wait);

  @override
  String toString() => 'SimklCheckInTooSoon(${wait.inSeconds}s)';
}

/// Simkl's episode list of a show is shorter than the progress asked for: nothing was sent.
class SimklEpisodesMissing implements Exception {
  final int simklId;
  const SimklEpisodesMissing(this.simklId);

  @override
  String toString() => 'SimklEpisodesMissing($simklId)';
}

/// The community score of a title (`GET /ratings/anime`).
class SimklCommunityRating {
  final double rating;
  final int votes;

  const SimklCommunityRating(this.rating, this.votes);

  /// `id` (Simkl id) to rating, from `[{"id":1,"simkl":{"rating":8.4,"votes":120}}]`.
  static Map<int, SimklCommunityRating> parseAll(Object? data, [SimklKind kind = SimklKind.anime]) {
    final list = data is Map ? (data[kind.api] ?? data[kind.syncKey] ?? data['items'] ?? data['ratings']) : data;
    if (list is! List) return const {};
    final out = <int, SimklCommunityRating>{};
    for (final raw in list) {
      if (raw is! Map) continue;
      final rating = raw['simkl'];
      final id = raw['id'] ?? (raw['ids'] is Map ? (raw['ids'] as Map)['simkl'] : null);
      if (rating is! Map || id is! num) continue;
      final value = rating['rating'];
      if (value is! num || value <= 0) continue;
      final votes = rating['votes'];
      out[id.toInt()] = SimklCommunityRating(value.toDouble(), votes is num ? votes.toInt() : 0);
    }
    return out;
  }
}

/// The signed-in user's Simkl anime list: kept for [ttl] and shared by the list tab, the home
/// sections, the profile and the notifications. Simkl has no manga, no paging and no per-status
/// server sort.
///
/// The list is not downloaded again each time: `GET /sync/activities` (the cheapest call) says
/// whether anything changed. Nothing changed: the kept list stays. Only entries changed or added:
/// `GET /sync/all-items/anime?date_from=` brings those and they are merged in. A removal (or a
/// first load, or another account) downloads the whole list. The community score of each title
/// comes from one `GET /ratings/anime` call, kept longer than the list.
///
/// The list is also saved in the app's database ([SimklStore], per account and kind): the items
/// as Simkl sent them, with the activities stamps they match and the community scores. After a
/// restart the saved list is shown at once and the same activities check runs behind it against
/// the saved stamps: nothing changed sends no list request, changes bring only the delta, a
/// removal the whole list. What that check changes is announced through [onChanges] (by default
/// to the list status cache, which the open list tabs follow).
class SimklListService {
  SimklListService({
    this.kind = SimklKind.anime,
    SimklClient? client,
    DateTime Function()? clock,
    String? Function()? owner,
    this.ttl = const Duration(minutes: 3),
    this.ratingsTtl = const Duration(hours: 12),
    Future<List<SimklEpisode>> Function(int simklId)? episodes,
    SimklListChanges? onChanges,
  })  : _episodes = episodes,
        _client = client ?? SimklClient.instance,
        _clock = clock ?? DateTime.now,
        _owner = owner ?? (() => UserSimklV2.instance.username),
        _onChanges = onChanges ?? _toStatusCache;

  /// Shared instance of the anime list; tests build their own with a fake [SimklClient].
  static SimklListService instance = SimklListService();

  static final Map<SimklKind, SimklListService> _others = {};

  /// The shared list of [kind] ([instance] for anime).
  static SimklListService of(SimklKind kind) =>
      kind == SimklKind.anime ? instance : _others.putIfAbsent(kind, () => SimklListService(kind: kind));

  /// Replaces the shared list of [kind] (tests).
  static void setFor(SimklKind kind, SimklListService service) {
    if (kind == SimklKind.anime) {
      instance = service;
    } else {
      _others[kind] = service;
    }
  }

  /// Calls [action] on the shared list of every kind (sign out, pull to refresh).
  static void forEach(void Function(SimklListService service) action) {
    for (final k in SimklKind.values) {
      action(of(k));
    }
  }

  /// How long a saved list is kept without being read again (the activities decide before that).
  static const Duration savedFor = Duration(days: 30);

  /// The catalogue this list holds (shows, anime or movies).
  final SimklKind kind;

  final SimklClient _client;
  final Future<List<SimklEpisode>> Function(int simklId)? _episodes;
  final DateTime Function() _clock;
  final String? Function() _owner;
  final SimklListChanges _onChanges;
  final Duration ttl;
  final Duration ratingsTtl;

  List<ListEntryView>? _items;
  DateTime? _at;
  String? _cachedFor;
  Future<List<ListEntryView>>? _inflight;

  /// `anime.all` and `anime.removed_from_list` of the activities the kept list matches.
  String? _stamp;
  String? _removedStamp;

  Map<int, SimklCommunityRating> _ratings = const {};

  /// `next_to_watch_info` of the kept list by Simkl id (only `watching` items have one).
  Map<int, SimklNextToWatch> _next = const {};

  /// Titles the last ratings call was made for (a title nobody rated is not asked again).
  Set<int> _ratingAsked = const {};
  DateTime? _ratingsAt;
  DateTime? _ratingsTried;

  /// The account whose saved list was looked for (once per account and run), and that read.
  String? _savedLookedFor;
  Future<bool>? _readingSaved;

  /// The stamps of the saved items and the last meta written, so an unchanged check writes
  /// nothing.
  String? _savedItemsStamp;
  String? _savedMeta;

  /// Whether the last check read something from Simkl (a delta or the whole list).
  bool _pulled = false;

  /// Requests the service has made, by kind (tests and diagnostics).
  int fullPulls = 0;
  int deltaPulls = 0;

  /// Marks the kept list as out of date (after a write elsewhere or a pull to refresh): the next
  /// read asks Simkl what changed instead of downloading everything.
  void invalidate() {
    _at = null;
    _activitiesGen++;
  }

  /// After a write of ours: Simkl's timestamps have a one second grain, so the next read pulls
  /// the entries changed since the kept stamp even if the stamp looks the same.
  bool _dirty = false;

  /// Bumped by each write of ours: a refresh that started before the write must not make the
  /// list it read look fresh.
  int _writeGen = 0;

  /// [_writeGen] of the last removal (a removal cannot be merged: the list is downloaded again).
  int _removalGen = -1;

  /// [_writeGen] when the running [_inflight] refresh started.
  int _inflightGen = 0;

  void _wrote({bool removal = false}) {
    _writeGen++;
    _dirty = true;
    if (removal) {
      _stamp = null;
      _removalGen = _writeGen;
    }
    invalidate();
    // The saved copy too: after a restart the next check pulls the change (or everything).
    final who = _cachedFor;
    if (who != null && _items != null) unawaited(_saveMeta(who));
  }

  /// Forgets everything kept (sign out, another account). The saved copy stays: [clearSaved]
  /// forgets it.
  void reset() {
    _items = null;
    _at = null;
    _stamp = null;
    _removedStamp = null;
    _dirty = false;
    _ratings = const {};
    _next = const {};
    _ratingAsked = const {};
    _ratingsAt = null;
    _ratingsTried = null;
    _savedLookedFor = null;
    _savedItemsStamp = null;
    _savedMeta = null;
  }

  /// The whole list. [force] checks Simkl even inside the [ttl].
  Future<List<ListEntryView>> entries({bool force = false}) => anime(force: force);

  /// The whole list of [kind] (named after the first catalogue it held). [force] checks Simkl
  /// even inside the [ttl].
  Future<List<ListEntryView>> anime({bool force = false}) {
    final who = _owner();
    final items = _items;
    final at = _at;
    if (!force && items != null && at != null && who == _cachedFor && _clock().difference(at) < ttl) {
      return Future.value(items);
    }
    if (who != null && (_readingSaved != null || (items == null && _savedLookedFor != who))) {
      return _fromSaved(who, force: force);
    }
    return _check(who, force: force);
  }

  /// Completes when the check running behind the list (if any) is done (tests).
  @visibleForTesting
  Future<void> get pendingCheck async {
    final running = _inflight;
    if (running != null) await running.then<void>((_) {}, onError: (Object _) {});
  }

  /// The activities check (and the list requests it calls for), shared while it runs.
  Future<List<ListEntryView>> _check(String? who, {bool force = false}) {
    final running = _inflight;
    if (running != null && _inflightGen == _writeGen) return running;
    // None running, or the running one started before a write of ours: (re)read after it.
    final gen = _writeGen;
    final next = running == null
        ? _refresh(who, gen, force: force)
        : running.then<void>((_) {}, onError: (Object _) {}).then((_) => _refresh(who, gen, force: force));
    late final Future<List<ListEntryView>> tracked;
    tracked = next.whenComplete(() {
      if (identical(_inflight, tracked)) _inflight = null;
    });
    _inflight = tracked;
    _inflightGen = gen;
    return tracked;
  }

  /// First read of the run for [who]: the saved list at once, the activities check behind it
  /// ([force]: after it). Without a saved list, the check as before.
  Future<List<ListEntryView>> _fromSaved(String who, {required bool force}) async {
    if (_savedLookedFor != who) {
      _savedLookedFor = who;
      final reading = _readSaved(who);
      _readingSaved = reading;
      reading.whenComplete(() {
        if (identical(_readingSaved, reading)) _readingSaved = null;
      }).ignore();
    }
    final shown = await (_readingSaved ?? Future.value(false));
    if (_owner() != who) return anime(force: force);
    final saved = _items;
    if (!shown || force || saved == null) return _check(who, force: force);
    if (_inflight == null) {
      _check(who).then((fresh) => _announce(saved, fresh), onError: (Object _) {}).ignore();
    }
    return saved;
  }

  /// Reads the saved list of [who]; true when it is now the kept list.
  Future<bool> _readSaved(String who) async {
    try {
      final now = _clock();
      final metaText = await SimklStore.readText(_metaKey(who), maxAge: savedFor, now: now);
      if (metaText == null) return false;
      final itemsText = await SimklStore.readText(_itemsKey(who), maxAge: savedFor, now: now);
      if (itemsText == null) return false;
      final meta = jsonDecode(metaText);
      if (meta is! Map || meta['v'] != 1) return false;
      final saved = await _decodeSaved(itemsText, kind);
      if (saved == null || _owner() != who || _items != null) return false;
      _cachedFor = who;
      _next = saved.next;
      _removedStamp = saved.removed;
      _savedItemsStamp = saved.stamp;
      final base = meta['base'];
      // The meta names the stamp the saved items were read at; a write of ours made after it
      // (dirty) or a removal (no base), in the last run or in this one before the list was
      // read, asks for the change or for everything.
      _stamp = base is String && _removalGen < 0 ? saved.stamp : null;
      _dirty = _dirty || meta['dirty'] == true || base != saved.stamp;
      _ratings = _ratingsFrom(meta['ratings']);
      final asked = meta['asked'];
      _ratingAsked = asked is List ? {for (final id in asked) if (id is num) id.toInt()} : const {};
      final ra = meta['ratings_at'];
      _ratingsAt = ra is num ? DateTime.fromMillisecondsSinceEpoch(ra.toInt(), isUtc: true) : null;
      _savedMeta = metaText;
      _items = [for (final e in saved.items) _scored(e)];
      // Shown as the kept list while its check runs.
      _at = now;
      return true;
    } catch (_) {
      return false; // an unreadable copy: read from Simkl
    }
  }

  /// What a check behind the saved list changed, for the open tabs.
  void _announce(List<ListEntryView> before, List<ListEntryView> after) {
    if (!_pulled || identical(before, after)) return;
    final old = {for (final e in before) e.id: e};
    final changed = [
      for (final e in after)
        if (old[e.id] case final o when o == null || o.status != e.status || o.score != e.score ||
            o.progress != e.progress || o.updatedAt != e.updatedAt)
          e,
    ];
    final ids = {for (final e in after) e.id};
    final removed = {for (final id in old.keys) if (!ids.contains(id)) id};
    if (changed.isEmpty && removed.isEmpty) return;
    try {
      _onChanges(kind, changed, removed);
    } catch (_) {}
  }

  static void _toStatusCache(SimklKind kind, List<ListEntryView> changed, Set<int> removed) {
    final cache = ListStatusCache.instance;
    cache.putAll({
      for (final e in changed)
        if (e.status != null)
          e.id: CachedListStatus(
            status: e.status!.malValue(isAnime: e.isAnime),
            score: e.score,
            progress: e.progress,
            repeating: e.repeating,
          ),
    }, category: kind.category, tracker: AccountType.simkl);
    for (final id in removed) {
      cache.remove(id, category: kind.category, tracker: AccountType.simkl);
    }
  }

  Future<List<ListEntryView>> _refresh(String? who, int gen, {bool force = false}) async {
    if (who != _cachedFor) {
      final previous = _cachedFor;
      reset();
      // Another account: the previous one's saved data goes.
      if (previous != null) unawaited(SimklStore.clearUser(previous));
    }
    // Read first: a change made while the list downloads is then seen by the next check.
    final activities = await _activities(who, force: force);
    final stamp = _kindStamp(activities, 'all');
    final removed = _kindStamp(activities, 'removed_from_list');
    final kept = _items;
    List<ListEntryView> list;
    _pulled = false;
    String? rawItems;
    var merged = false;
    final base = _stamp;
    if (kept != null && _stamp != null && stamp != null && stamp == _stamp && !_dirty) {
      list = kept; // nothing changed
    } else if (kept != null && _stamp != null && stamp != null && removed == _removedStamp) {
      deltaPulls++;
      final answer = await _client.getAuthParsed('/sync/all-items/${kind.syncKey}', _parserFor(kind),
          query: {'date_from': _stamp!, ..._nextQuery});
      final changed = answer.items;
      final ids = {for (final c in changed) c.id};
      // A changed item is read again: the one it had no longer holds.
      _next = {
        for (final e in _next.entries)
          if (!ids.contains(e.key)) e.key: e.value,
        ...answer.next,
      };
      list = _merge(kept, changed);
      _pulled = true;
      rawItems = answer.raw;
      merged = true;
    } else {
      fullPulls++;
      final answer = await _client.getAuthParsed('/sync/all-items/${kind.syncKey}', _parserFor(kind), query: _nextQuery);
      _next = answer.next;
      list = answer.items;
      _pulled = true;
      rawItems = answer.raw;
    }
    _cachedFor = who;
    list = await _withCommunity(list);
    _items = list;
    _removedStamp = removed;
    if (gen == _writeGen) {
      _stamp = stamp;
      _dirty = false;
      _at = _clock();
    } else {
      // A write of ours landed while this list was read: keep it as a base, but the next read
      // pulls what changed since the stamp read before the write (or everything after a removal).
      _stamp = _removalGen > gen ? null : stamp;
      _dirty = true;
      _at = null;
    }
    if (who != null && _owner() == who) {
      await _save(who, rawItems, merged: merged, base: base, stamp: stamp, removed: removed);
    }
    return list;
  }

  String _itemsKey(String who) => '${SimklStore.userPrefix(who)}list:${kind.name}:items';
  String _metaKey(String who) => '${SimklStore.userPrefix(who)}list:${kind.name}:meta';

  /// Saves what the check read: the items (the whole list, or the saved one with [rawItems]
  /// merged in when [merged]), then the meta. A delta that cannot be merged into the saved copy
  /// drops it (the next run reads everything).
  Future<void> _save(String who, String? rawItems,
      {required bool merged, required String? base, required String? stamp, required String? removed}) async {
    try {
      final now = _clock();
      if (rawItems != null) {
        String? items = rawItems;
        if (merged) {
          final savedText = await SimklStore.readText(_itemsKey(who), maxAge: savedFor, now: now);
          items = savedText == null || _savedItemsStamp != base ? null : await _mergeSaved(savedText, rawItems, kind);
        }
        if (items == null) {
          _savedItemsStamp = null;
          _savedMeta = null;
          await SimklStore.remove(_metaKey(who));
          await SimklStore.remove(_itemsKey(who));
          return;
        }
        final payload = '{"v":1,"s":${jsonEncode(stamp)},"r":${jsonEncode(removed)},"items":$items}';
        await SimklStore.write(_itemsKey(who), payload, maxAge: savedFor, now: now);
        _savedItemsStamp = stamp;
      }
      if (_savedItemsStamp == null) return;
      await _saveMeta(who);
    } catch (_) {
      // no disk: memory only
    }
  }

  /// The stamps and community scores of the saved items (written when they change).
  Future<void> _saveMeta(String who) async {
    if (_savedItemsStamp == null) return;
    final meta = jsonEncode({
      'v': 1,
      'base': _stamp,
      'dirty': _dirty,
      'ratings_at': _ratingsAt?.millisecondsSinceEpoch,
      'asked': _ratingAsked.toList(),
      'ratings': {for (final e in _ratings.entries) '${e.key}': [e.value.rating, e.value.votes]},
    });
    if (meta == _savedMeta) return;
    _savedMeta = meta;
    await SimklStore.write(_metaKey(who), meta, maxAge: savedFor, now: _clock());
  }

  /// Forgets the saved lists of [who] (every kind).
  static Future<void> clearSaved(String who) => SimklStore.clearUser(who);

  static Map<int, SimklCommunityRating> _ratingsFrom(Object? raw) {
    if (raw is! Map) return const {};
    final out = <int, SimklCommunityRating>{};
    raw.forEach((key, value) {
      final id = int.tryParse('$key');
      if (id == null || value is! List || value.length < 2) return;
      final r = value[0];
      final v = value[1];
      if (r is num && v is num) out[id] = SimklCommunityRating(r.toDouble(), v.toInt());
    });
    return out;
  }

  /// How long a finished `/sync/activities` answer is shared by the lists of every kind.
  static const Duration sharedActivitiesFor = Duration(seconds: 3);

  /// One activities request for the shows, anime and movie lists (the answer covers the three):
  /// shared while it runs and for [sharedActivitiesFor] after, until a write or [invalidate].
  static ({SimklClient client, String? who, int gen, Future<Map<String, dynamic>?> future, DateTime? at})?
      _sharedActivities;
  static int _activitiesGen = 0;

  Future<Map<String, dynamic>?> _activities(String? who, {bool force = false}) {
    final s = _sharedActivities;
    if (s != null && identical(s.client, _client) && s.who == who && s.gen == _activitiesGen) {
      final at = s.at;
      if (at == null || (!force && _clock().difference(at) < sharedActivitiesFor)) return s.future;
    }
    final gen = _activitiesGen;
    final future = _fetchActivities();
    _sharedActivities = (client: _client, who: who, gen: gen, future: future, at: null);
    future.then((_) {
      if (identical(_sharedActivities?.future, future)) {
        _sharedActivities = (client: _client, who: who, gen: gen, future: future, at: _clock());
      }
    }, onError: (Object _) {
      if (identical(_sharedActivities?.future, future)) _sharedActivities = null;
    }).ignore();
    return future;
  }

  /// `GET /sync/activities`; null when Simkl cannot say (the list is then downloaded whole). A
  /// dead session or a back-off still reaches the caller.
  Future<Map<String, dynamic>?> _fetchActivities() async {
    try {
      final data = await _client.getAuth('/sync/activities');
      return data is Map<String, dynamic> ? data : null;
    } on SimklSessionExpired {
      rethrow;
    } on SimklRateLimited {
      rethrow;
    } catch (_) {
      return null;
    }
  }

  /// Parses a list answer (run off the UI isolate for a large one): static, so the closure
  /// carries only [kind].
  static SimklListAnswer Function(Object? data) _parserFor(SimklKind kind) => (data) {
        final items = data is Map ? data[kind.syncKey] : null;
        return (
          items: parseSimklList(data, kind),
          next: SimklNextToWatch.parseAll(data, kind),
          raw: jsonEncode(items is List ? items : const []),
        );
      };

  Map<String, String> get _nextQuery => kind.hasEpisodes ? const {'next_watch_info': 'yes'} : const {};

  /// Simkl's own "next to watch" of [simklId] from the last list pull; null when it has none (not
  /// watching, or nothing aired left to watch).
  SimklNextToWatch? nextToWatch(int simklId) => _next[simklId];

  String? _kindStamp(Map<String, dynamic>? activities, String key) {
    final block = activities?[kind.activitiesKey];
    final v = block is Map ? block[key] : null;
    return v is String && v.isNotEmpty ? v : null;
  }

  /// [changed] replaces the entries of [kept] with the same id; new ones come first.
  List<ListEntryView> _merge(List<ListEntryView> kept, List<ListEntryView> changed) {
    if (changed.isEmpty) return kept;
    final byId = {for (final e in changed) e.id: e};
    final keptIds = {for (final k in kept) k.id};
    return [
      ...changed.where((e) => !keptIds.contains(e.id)),
      for (final e in kept) byId[e.id] ?? e,
    ];
  }

  /// Puts the community score on every title. A failure leaves the list without scores, never
  /// without the list.
  Future<List<ListEntryView>> _withCommunity(List<ListEntryView> list) async {
    final now = _clock();
    final fetched = _ratingsAt;
    final tried = _ratingsTried;
    final missing = list.any((e) => !_ratingAsked.contains(e.id));
    final stale = fetched == null || now.difference(fetched) >= ratingsTtl;
    final cooled = tried == null || now.difference(tried) >= const Duration(minutes: 10);
    if (list.isNotEmpty && (stale || missing) && cooled) {
      _ratingsTried = now;
      try {
        final data = await _client.getAuth('/ratings/${kind.api}', query: {
          'user_watchlist': kind.hasEpisodes
              ? 'watching,plantowatch,completed,hold,notinteresting'
              : 'plantowatch,completed,notinteresting',
          'fields': 'simkl',
        });
        _ratings = SimklCommunityRating.parseAll(data, kind);
        _ratingAsked = {for (final e in list) e.id};
        _ratingsAt = now;
      } on SimklSessionExpired {
        rethrow;
      } catch (_) {
        // no community score this time
      }
    }
    return [for (final e in list) _scored(e)];
  }

  /// [e] with Simkl's community score; every other field is kept (airing, own schedule,
  /// episode length, notes…).
  ListEntryView _scored(ListEntryView e) {
    final r = _ratings[e.id];
    if (r == null) return e;
    return e.copyWith(meanScore: r.rating, scoringUsers: r.votes > 0 ? r.votes : null);
  }

  /// The user's paused viewing sessions (`GET /sync/playback/anime`), latest first. The caller
  /// decides when to ask; the answer is saved with the `playback` stamp of the activities (the
  /// check the lists share) and read again only when that stamp moved.
  Future<List<SimklPlayback>> playback() async {
    final who = _owner();
    String? stamp;
    if (who != null) {
      try {
        // Simkl's activities carry no `playback` stamp per kind today: the kind's `all` stamp
        // stands in (a scrobbler's pause comes with a watch activity that moves it).
        final activities = await _activities(who);
        stamp = _kindStamp(activities, 'playback') ?? _kindStamp(activities, 'all');
      } catch (_) {
        // the request below says what is wrong
      }
    }
    final key = who == null ? null : '${SimklStore.userPrefix(who)}playback:${kind.name}';
    if (key != null && stamp != null) {
      final saved = await SimklStore.readJson(key, maxAge: savedFor, now: _clock());
      if (saved is Map && saved['s'] == stamp) return SimklPlayback.parseAll(saved['data']);
    }
    Object? data;
    try {
      data = await _client.getAuth('/sync/playback/${kind.syncKey}');
    } on SimklHttpError catch (e) {
      // Simkl answers 404 when the user has no paused session: an empty answer, kept like one.
      if (e.statusCode != 404) rethrow;
      data = const <Object>[];
    }
    if (key != null && stamp != null && _owner() == who) {
      unawaited(SimklStore.writeJson(key, {'s': stamp, 'data': data}, maxAge: savedFor, now: _clock()));
    }
    return SimklPlayback.parseAll(data);
  }

  /// Entries per status of the (kept) list.
  Future<Map<ListEntryStatus, int>> counts() async {
    final stats = SimklListStats.from(await anime());
    return stats.byStatus;
  }

  /// Sets the status and/or the score (1-10, 0 = remove the score) of a title, creating the
  /// entry when it is not on the list. Returns the list entry as it is now.
  Future<ListEntryView> save(ListEntryView entry, {ListEntryStatus? status, int? score}) async {
    final nextStatus = _statusFor(entry, status);
    await _client.postAuth('/sync/add-to-list', {
      kind.syncKey: [_listItem(entry, nextStatus, score)],
    });
    if (score == 0 && entry.score > 0) {
      await _client.postAuth('/sync/ratings/remove', {
        _ratingsKey: [_idItem(entry)],
      });
    }
    _wrote();
    return _savedEntry(entry, nextStatus, score);
  }

  /// The status [entry] gets from [status] (its own when null, planned when it has none); a
  /// movie is planned, completed or dropped.
  ListEntryStatus _statusFor(ListEntryView entry, ListEntryStatus? status) {
    final next = status ?? entry.status ?? ListEntryStatus.planned;
    return !kind.hasEpisodes && !simklMovieStatuses.contains(next) ? ListEntryStatus.completed : next;
  }

  /// One item of `POST /sync/add-to-list`: same body as the cross-tracker sync, the rating
  /// travels with the status.
  Map<String, dynamic> _listItem(ListEntryView entry, ListEntryStatus status, int? score) => {
        'ids': _ids(entry),
        'to': SimklStatus.api(status),
        if (score != null && score > 0) 'rating': score,
      };

  Map<String, dynamic> _idItem(ListEntryView entry) => {'ids': _ids(entry)};

  /// Ratings are filed under `shows` for anime and shows, `movies` for movies.
  String get _ratingsKey => kind == SimklKind.movie ? 'movies' : 'shows';

  /// [entry] as a write of [status] and [score] left it.
  ListEntryView _savedEntry(ListEntryView entry, ListEntryStatus status, int? score) => _scored(entry.copyWith(
        status: status,
        score: score ?? entry.score,
        progress: !kind.hasEpisodes ? (status == ListEntryStatus.completed ? 1 : 0) : null,
        updatedAt: _clock().toUtc(),
      ));

  /// [save] for many titles of this list at once: one `POST /sync/add-to-list` with every item
  /// (the status, [entries]' own when [status] is null, and the score), then, to clear the score
  /// ([score] 0), one `POST /sync/ratings/remove` with the rated ones. [score] null keeps each
  /// score; both null change nothing.
  ///
  /// A title Simkl did not find is in [SimklBatchResult.failed], and so are the scores to clear
  /// when that second request fails; [SimklBatchResult.saved] has every changed title as Simkl
  /// now has it (a title whose status was saved but whose score stayed is in both). A request
  /// that fails before anything was written is thrown. The write counts as one of ours for the
  /// next read, like [save].
  Future<SimklBatchResult> saveMany(List<ListEntryView> entries, {ListEntryStatus? status, int? score}) async {
    if (entries.isEmpty || (status == null && score == null)) return const SimklBatchResult();
    final saved = <int, ListEntryView>{};
    final failed = <int>{};
    var wrote = false;
    try {
      // Only clearing the scores leaves the statuses as they are: no list write then.
      if (status != null || (score != null && score > 0)) {
        final next = {for (final e in entries) e.id: _statusFor(e, status)};
        final answer = await _client.postAuth('/sync/add-to-list', {
          kind.syncKey: [for (final e in entries) _listItem(e, next[e.id]!, score)],
        });
        wrote = true;
        final missing = _notFound(answer);
        for (final e in entries) {
          if (missing(e)) {
            failed.add(e.id);
          } else {
            // A score to clear is set below, once Simkl has taken it off.
            saved[e.id] = _savedEntry(e, next[e.id]!, score == 0 ? null : score);
          }
        }
      }
      if (score == 0) {
        final rated = [
          for (final e in entries)
            if (!failed.contains(e.id) && e.score > 0) e,
        ];
        if (rated.isNotEmpty) {
          try {
            final answer = await _client.postAuth('/sync/ratings/remove', {
              _ratingsKey: [for (final e in rated) _idItem(e)],
            });
            wrote = true;
            final missing = _notFound(answer);
            for (final e in rated) {
              if (missing(e)) {
                failed.add(e.id);
              } else {
                saved[e.id] = _scored((saved[e.id] ?? e).copyWith(score: 0, updatedAt: _clock().toUtc()));
              }
            }
          } catch (_) {
            // Nothing written yet: the caller hears why; else the statuses stay saved.
            if (!wrote) rethrow;
            failed.addAll([for (final e in rated) e.id]);
          }
        }
      }
    } finally {
      if (wrote) _wrote();
    }
    return SimklBatchResult(
      saved: [
        for (final e in entries)
          if (saved[e.id] case final s?) s,
      ],
      failed: [
        for (final e in entries)
          if (failed.contains(e.id)) e,
      ],
    );
  }

  /// Takes the title off the list.
  Future<void> remove(ListEntryView entry) async {
    await _client.postAuth('/sync/remove-from-list', {
      kind.syncKey: [_idItem(entry)],
    });
    _wrote(removal: true);
  }

  /// [remove] for many titles of this list: one `POST /sync/remove-from-list` with every item.
  /// A title Simkl did not find is in [SimklBatchResult.failed], the others in
  /// [SimklBatchResult.saved]; a failed request throws (nothing was removed).
  Future<SimklBatchResult> removeMany(List<ListEntryView> entries) async {
    if (entries.isEmpty) return const SimklBatchResult();
    final answer = await _client.postAuth('/sync/remove-from-list', {
      kind.syncKey: [for (final e in entries) _idItem(e)],
    });
    _wrote(removal: true);
    final missing = _notFound(answer);
    return SimklBatchResult(
      saved: [for (final e in entries) if (!missing(e)) e],
      failed: [for (final e in entries) if (missing(e)) e],
    );
  }

  /// Whether an entry is in the `not_found` part of a sync write's answer (Simkl echoes the
  /// items it could not match, under any catalogue key).
  static bool Function(ListEntryView e) _notFound(Object? answer) {
    final block = answer is Map ? answer['not_found'] : null;
    if (block is! Map) return (_) => false;
    final simkl = <int>{};
    final mal = <int>{};
    for (final list in block.values) {
      if (list is! List) continue;
      for (final raw in list) {
        final ids = raw is Map && raw['ids'] is Map ? raw['ids'] as Map : null;
        if (ids == null) continue;
        final s = SimklPlayback._int(ids['simkl']);
        final m = SimklPlayback._int(ids['mal']);
        if (s != null) simkl.add(s);
        if (m != null) mal.add(m);
      }
    }
    if (simkl.isEmpty && mal.isEmpty) return (_) => false;
    return (e) => simkl.contains(e.id) || (e.malId != null && mal.contains(e.malId));
  }

  static const Duration checkInLock = Duration(seconds: 20);

  /// Last check-in by client: Simkl's lock is per user, so it is shared by the lists of every kind.
  static final Expando<DateTime> _checkIns = Expando('simkl check-in');

  DateTime? get _checkedInAt => _checkIns[_client];
  set _checkedInAt(DateTime? at) => _checkIns[_client] = at;

  /// "Watching now" (`POST /scrobble/checkin`): Simkl shows the episode on the viewer's dashboard
  /// and marks it watched itself when its runtime has elapsed (no pause or stop call follows).
  /// The list is read again afterwards through the activities check, not by this call.
  ///
  /// [ids] are the external ids of the title (`SimklTitle.externalIds`), sent next to the Simkl
  /// id because Simkl resolves the first one it knows. Throws [SimklCheckInTooSoon] inside the
  /// 20 second lock.
  Future<void> checkIn({
    required int simklId,
    required String title,
    required int episode,
    int? season,
    int? year,
    int? malId,
    Map<String, String> ids = const {},
  }) async {
    final at = _checkedInAt;
    final now = _clock();
    if (at != null && now.difference(at) < checkInLock) {
      throw SimklCheckInTooSoon(checkInLock - now.difference(at));
    }
    _checkedInAt = now;
    try {
      final item = {
        'title': title,
        if (year != null) 'year': year,
        'ids': {
          ...ids,
          'simkl': simklId,
          if (malId != null) 'mal': malId,
        },
      };
      // Not replayed: a lost answer of a recorded check-in would hit Simkl's lock.
      await _client.postAuth('/scrobble/checkin', idempotent: false, switch (kind) {
        SimklKind.movie => {'movie': item},
        SimklKind.tv => {
            'show': item,
            'episode': {'season': season ?? 1, 'number': episode},
          },
        // AniDB numbering is single-season: season 1 and the absolute episode number.
        SimklKind.anime => {
            'anime': item,
            'episode': {'season': 1, 'number': episode},
          },
      });
    } on SimklHttpError catch (e) {
      if (e.statusCode == 400 && (e.body ?? '').contains('RATE_LIMIT')) {
        // Simkl's lock is on: a check-in was recorded moments ago.
        throw const SimklCheckInTooSoon(checkInLock);
      }
      _checkedInAt = null; // nothing was recorded: the viewer may try again
      rethrow;
    } catch (_) {
      _checkedInAt = null;
      rethrow;
    }
  }

  /// Marks one more (or one fewer) episode watched; see [setProgress].
  Future<ListEntryView> step(ListEntryView entry, int delta) =>
      setProgress(entry, entry.progress + delta);

  /// Sets the watched episodes to [target] (clamped to the known total): the episodes in between
  /// are added to or taken off the watch history. Reaching the known total completes a finished
  /// title; a planned entry starts watching, as Simkl does.
  Future<ListEntryView> setProgress(ListEntryView entry, int target) async {
    final total = kind.hasEpisodes ? entry.total : 1;
    final next = target.clamp(0, total > 0 ? total : 100000);
    if (next == entry.progress) return entry;
    final adding = next > entry.progress;
    final from = adding ? entry.progress + 1 : next + 1;
    final to = adding ? next : entry.progress;
    final Map<String, dynamic> body;
    switch (kind) {
      case SimklKind.movie:
        body = {
          'movies': [
            {'ids': _ids(entry)},
          ],
        };
      case SimklKind.tv:
        // Shows count episodes per season: the n-th regular episode in Simkl's order is the
        // n-th one watched (Simkl's own count skips the specials too).
        final episodes = regularEpisodes(await _episodesOf(entry.id));
        if (to > episodes.length) throw SimklEpisodesMissing(entry.id);
        final picked = [
          for (var n = from; n <= to; n++) episodes[n - 1],
        ];
        final bySeason = <int, List<int>>{};
        for (final e in picked) {
          bySeason.putIfAbsent(e.season ?? 1, () => []).add(e.number!);
        }
        body = {
          'shows': [
            {
              'ids': _ids(entry),
              'seasons': [
                for (final s in bySeason.entries)
                  {
                    'number': s.key,
                    'episodes': [
                      for (final n in s.value) {'number': n},
                    ],
                  },
              ],
            },
          ],
        };
      case SimklKind.anime:
        body = {
          'shows': [
            {
              'ids': _ids(entry),
              'episodes': [
                for (var n = from; n <= to; n++) {'number': n},
              ],
            },
          ],
        };
    }
    await _client.postAuth(adding ? '/sync/history' : '/sync/history/remove', body);
    _wrote();
    var status = entry.status;
    if (adding && status == ListEntryStatus.planned) {
      status = kind.hasEpisodes ? ListEntryStatus.current : ListEntryStatus.completed;
    }
    if (adding && total > 0 && next >= total && entry.releaseState != ReleaseState.releasing) {
      status = ListEntryStatus.completed;
    }
    if (!adding && !kind.hasEpisodes) status = ListEntryStatus.planned;
    return _scored(entry.copyWith(progress: next, status: status, updatedAt: _clock().toUtc()));
  }

  /// Shows: where episode [number] of [season] sits in the watch order (1 = the first one
  /// watched), the number of watched episodes it takes; null when the show does not list it.
  Future<int?> watchOrderOf(ListEntryView entry, int season, int number) async {
    final episodes = regularEpisodes(await _episodesOf(entry.id));
    final i = episodes.indexWhere((e) => (e.season ?? 1) == season && e.number == number);
    return i < 0 ? null : i + 1;
  }

  /// The episodes of a show, by default from the shared title service (`/tv/episodes/{id}`).
  Future<List<SimklEpisode>> _episodesOf(int id) =>
      (_episodes ?? (int id) => SimklDetailService.instance.episodes(id, kind: kind))(id);

  Map<String, dynamic> _ids(ListEntryView e) => {
        'simkl': e.id,
        if (e.malId != null) 'mal': e.malId,
      };

  /// Watching and Plan to watch titles that can still air, keyed by MyAnimeList id, in the shape
  /// of `NotificationPlanner` (entries without a MAL id are skipped: the schedule is keyed by it).
  Future<List<AiringCandidate>> airingCandidates() async {
    final list = await anime();
    return [
      for (final e in list)
        if (e.malId != null &&
            e.releaseState != ReleaseState.finished &&
            (e.status == ListEntryStatus.current || e.status == ListEntryStatus.planned))
          AiringCandidate(
            malId: e.malId!,
            title: e.title,
            status: e.status == ListEntryStatus.current ? 'watching' : 'plan_to_watch',
            imageUrl: e.imageUrl,
            numEpisodes: e.total > 0 ? e.total : null,
            airingStatus: e.releaseState == ReleaseState.releasing ? 'currently_airing' : null,
          ),
    ];
  }
}

/// What a write for many titles did: the titles as Simkl now has them, and the ones it did not
/// take.
class SimklBatchResult {
  final List<ListEntryView> saved;
  final List<ListEntryView> failed;

  const SimklBatchResult({this.saved = const [], this.failed = const []});
}

/// The statuses a movie can have on Simkl.
const Set<ListEntryStatus> simklMovieStatuses = {
  ListEntryStatus.planned,
  ListEntryStatus.completed,
  ListEntryStatus.dropped,
};

/// The regular episodes in watch order: by season (shows), then number; no specials, no
/// unnumbered rows. The n-th one is the n-th watched.
List<SimklEpisode> regularEpisodes(List<SimklEpisode> episodes) => [
      for (final e in episodes)
        if (!e.isSpecial && e.number != null) e,
    ]..sort((a, b) {
        final s = (a.season ?? 0).compareTo(b.season ?? 0);
        return s != 0 ? s : a.number!.compareTo(b.number!);
      });

/// A saved list, parsed: its entries, their next episodes and the stamps it was read at.
typedef _SavedList = ({List<ListEntryView> items, Map<int, SimklNextToWatch> next, String? stamp, String? removed});

/// Parses the saved items of [kind] (off the UI isolate for a large list); null when the copy is
/// not one of ours.
Future<_SavedList?> _decodeSaved(String text, SimklKind kind) =>
    text.length > 32 * 1024 ? compute(_parseSaved, (text: text, kind: kind)) : Future.value(_parseSaved((text: text, kind: kind)));

_SavedList? _parseSaved(({String text, SimklKind kind}) input) {
  final data = jsonDecode(input.text);
  if (data is! Map || data['v'] != 1 || data['items'] is! List) return null;
  final answer = {input.kind.syncKey: data['items']};
  final s = data['s'];
  final r = data['r'];
  return (
    items: parseSimklList(answer, input.kind),
    next: SimklNextToWatch.parseAll(answer, input.kind),
    stamp: s is String ? s : null,
    removed: r is String ? r : null,
  );
}

/// The saved items with the [changed] ones (a JSON array) merged in, as [SimklListService] merges
/// the entries: a changed item replaces the saved one, new ones come first. Null when the saved
/// copy is unreadable.
Future<String?> _mergeSaved(String saved, String changed, SimklKind kind) {
  final input = (saved: saved, changed: changed, kind: kind);
  return saved.length > 32 * 1024 ? compute(_mergeRaw, input) : Future.value(_mergeRaw(input));
}

String? _mergeRaw(({String saved, String changed, SimklKind kind}) input) {
  final data = jsonDecode(input.saved);
  final fresh = jsonDecode(input.changed);
  if (data is! Map || data['items'] is! List || fresh is! List) return null;
  final kept = data['items'] as List;
  int? idOf(Object? raw) {
    if (raw is! Map) return null;
    final show = raw[input.kind.itemKey] ?? raw['show'];
    final ids = show is Map && show['ids'] is Map ? show['ids'] as Map : null;
    final id = ids == null ? null : ids['simkl'] ?? ids['simkl_id'];
    return id is num ? id.toInt() : int.tryParse('${id ?? ''}');
  }

  final byId = <int, Object?>{
    for (final raw in fresh)
      if (idOf(raw) case final id?) id: raw,
  };
  final keptIds = {for (final raw in kept) idOf(raw)};
  return jsonEncode([
    for (final raw in fresh)
      if (!keptIds.contains(idOf(raw))) raw,
    for (final raw in kept) byId[idOf(raw)] ?? raw,
  ]);
}
