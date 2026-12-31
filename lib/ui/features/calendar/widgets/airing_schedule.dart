import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mwl_commons/mwl_commons.dart' show LiveChartEpisode;
import 'package:mywatchlist/data/services/api/Anilist/anilist_airing_batch.dart';
import 'package:mywatchlist/data/services/api/mwl_api.dart';

/// One upcoming episode of an airing anime, as listed by LiveChart.me.
@immutable
class AiringEpisode {
  /// MyAnimeList id of the anime.
  final int malId;

  /// Number of the episode that airs at [airingAt].
  final int episode;

  /// Air time (UTC).
  final DateTime airingAt;

  /// LiveChart's title of the anime (can differ from MAL's).
  final String? title;

  /// Link kind (`mal`, `anilist`, `website`, `twitter`...) to URL.
  final Map<String, String> relatedLinks;

  const AiringEpisode({
    required this.malId,
    required this.episode,
    required this.airingAt,
    this.title,
    this.relatedLinks = const {},
  });

  factory AiringEpisode.fromLiveChart(LiveChartEpisode e) => AiringEpisode(
        malId: e.malId!,
        episode: e.episode,
        airingAt: e.airingAt,
        title: e.title,
        relatedLinks: e.relatedLinks,
      );
}

/// Loads a LiveChart page of episodes; `fromCache: false` forces a refresh.
typedef AiringScheduleFetcher = Future<List<LiveChartEpisode>> Function({required bool fromCache});

/// Loads the next real episode of the given MAL ids from the fallback source.
typedef AiringNextFetcher = Future<List<LiveChartEpisode>> Function(List<int> malIds);

/// The real airing schedule of the current season (LiveChart, through the
/// backend's `schedules` route), shared by the calendar, the list cards and the
/// notifications.
///
/// Read it synchronously once loaded:
///
/// ```dart
/// await AiringSchedule.instance.ensureLoaded();
/// final next = AiringSchedule.instance.nextEpisode(malId); // episode + time, or null
/// ```
///
/// Titles the LiveChart season does not list (long series, a missed season) are asked to
/// the fallback source (AniList's real next episode, through the backend's
/// `schedules?source=anilist` route) with [cover], or [request] for a list card.
///
/// [nextEpisode] returns null while nothing is known, or when the anime has no upcoming
/// episode (finished, on hiatus): callers then show nothing rather than guess an episode
/// from a weekly slot. Listen to the instance to rebuild when new times arrive.
class AiringSchedule extends ChangeNotifier {
  AiringSchedule({
    AiringScheduleFetcher? fetcher,
    AiringNextFetcher? nextFetcher,
    AiringScheduleFetcher? backupFetcher,
    this.ttl = const Duration(minutes: 30),
  })  : _fetch = fetcher ?? _defaultFetch,
        _fetchNext = nextFetcher ?? _defaultFetchNext,
        _fetchBackup = backupFetcher ?? _defaultFetchBackup;

  static AiringSchedule instance = AiringSchedule();

  final AiringScheduleFetcher _fetch;
  final AiringNextFetcher _fetchNext;
  final AiringScheduleFetcher _fetchBackup;

  /// Fallback answers per MAL id (an empty list: asked, no upcoming episode).
  final Map<int, List<AiringEpisode>> _fallback = {};
  final Map<int, DateTime> _fallbackAt = {};
  final Set<int> _asking = {};
  final Set<int> _queue = {};
  Timer? _queueTimer;
  DateTime? _fallbackFailedAt;

  /// How long a loaded schedule is considered fresh.
  final Duration ttl;

  /// Next episode per MAL id, the earliest first.
  final Map<int, List<AiringEpisode>> _byMalId = {};
  List<AiringEpisode> _all = const [];
  List<LiveChartEpisode> _raw = const [];
  DateTime? _loadedAt;
  Future<void>? _loading;
  Object? _error;

  static Future<List<LiveChartEpisode>> _defaultFetch({required bool fromCache}) async {
    Object? liveChartError;
    Object? anilistError;
    List<LiveChartEpisode> liveChart = const [];
    List<LiveChartEpisode> anilist = const [];

    await Future.wait([
      MwlApi.i.getLiveChartSchedule(fromCache: fromCache).then<void>(
        (v) => liveChart = v,
        onError: (Object e) {
          liveChartError = e;
        },
      ),
      AnilistAiringBatch.instance.fetchWeeklyAiringSchedule().then<void>(
        (v) => anilist = v,
        onError: (Object e) {
          anilistError = e;
        },
      ),
    ]);

    if (liveChart.isEmpty && anilist.isEmpty) {
      if (anilistError != null || liveChartError != null) {
        throw liveChartError ?? anilistError!;
      }
      return const [];
    }
    return _mergeSchedules(liveChart: liveChart, anilist: anilist);
  }

  /// Merges LiveChart's seasonal feed (keeping its streaming/social
  /// `relatedLinks`) with AniList GraphQL's broader weekly airing schedule
  /// (which covers long-running, split-cour, and non-LiveChart titles).
  static List<LiveChartEpisode> _mergeSchedules({
    required List<LiveChartEpisode> liveChart,
    required List<LiveChartEpisode> anilist,
  }) {
    if (anilist.isEmpty) return liveChart;
    if (liveChart.isEmpty) return anilist;

    final linksByMalId = <int, Map<String, String>>{};
    final seenKeys = <(int, int)>{};
    final merged = <LiveChartEpisode>[];

    for (final e in liveChart) {
      merged.add(e);
      final id = e.malId;
      if (id != null) {
        if (e.relatedLinks.isNotEmpty) {
          linksByMalId.putIfAbsent(id, () => e.relatedLinks);
        }
        seenKeys.add((id, e.episode));
      }
    }

    for (final e in anilist) {
      final id = e.malId;
      if (id != null && seenKeys.contains((id, e.episode))) continue;
      final extraLinks = id != null ? linksByMalId[id] : null;
      merged.add(
        extraLinks == null || extraLinks.isEmpty
            ? e
            : LiveChartEpisode(
                timestamp: e.timestamp,
                episode: e.episode,
                title: e.title,
                malId: e.malId,
                relatedLinks: {...e.relatedLinks, ...extraLinks},
              ),
      );
      if (id != null) seenKeys.add((id, e.episode));
    }

    return merged;
  }

  static Future<List<LiveChartEpisode>> _defaultFetchNext(List<int> malIds) async {
    try {
      final fetched = await AnilistAiringBatch.instance.forMalIds(malIds);
      return [for (final e in fetched.values) e.toLiveChartEpisode()];
    } catch (_) {
      return MwlApi.i.getNextEpisodes(malIds);
    }
  }

  static Future<List<LiveChartEpisode>> _defaultFetchBackup({required bool fromCache}) =>
      MwlApi.i.getAnimeSchedule(fromCache: fromCache);

  /// True once a schedule has been loaded at least once.
  bool get isLoaded => _loadedAt != null;

  /// The last load error (null after a success).
  Object? get error => _error;

  /// When the schedule was last loaded.
  DateTime? get loadedAt => _loadedAt;

  /// Every upcoming episode of the LiveChart season, sorted by air time.
  List<AiringEpisode> get episodes => _all;

  /// [episodes] plus the fallback source's next episodes, sorted by air time: what the
  /// notifications plan from once [cover] has run for the user's titles.
  List<AiringEpisode> get allEpisodes {
    if (_fallback.isEmpty) return _all;
    final list = [
      ..._all,
      for (final e in _fallback.entries)
        if (!_byMalId.containsKey(e.key)) ...e.value,
    ]..sort((a, b) => a.airingAt.compareTo(b.airingAt));
    return list;
  }

  static bool _hasUpcoming(List<AiringEpisode>? list, DateTime atUtc) {
    if (list == null) return false;
    for (final e in list) {
      if (e.airingAt.isAfter(atUtc)) return true;
    }
    return false;
  }

  /// Asks the fallback source (AniList GraphQL `idMal_in` batch) for the titles
  /// of [malIds] that have no upcoming episode in the seasonal feed and were
  /// not asked within [ttl]. Never throws; loads the season first.
  Future<void> cover(Iterable<int> malIds, {DateTime? now}) async {
    await ensureLoaded(now: now);
    final at = now ?? DateTime.now();
    final atUtc = at.toUtc();
    final missing = <int>{
      for (final id in malIds)
        if (id > 0 &&
            !_hasUpcoming(_byMalId[id], atUtc) &&
            !_asking.contains(id) &&
            !_fresh(_fallbackAt[id], at))
          id,
    }.toList()
      ..sort();
    if (missing.isEmpty) return;
    _asking.addAll(missing);
    try {
      final raw = await _fetchNext(missing);
      final got = <int, List<AiringEpisode>>{};
      for (final e in raw) {
        if (e.malId == null || e.timestamp <= 0) continue;
        (got[e.malId!] ??= []).add(AiringEpisode.fromLiveChart(e));
      }
      for (final id in missing) {
        _fallback[id] = (got[id] ?? [])..sort((a, b) => a.airingAt.compareTo(b.airingAt));
        _fallbackAt[id] = at;
      }
      _fallbackFailedAt = null;
      notifyListeners();
    } catch (e) {
      // Asked again on the next call; nothing is guessed meanwhile.
      _fallbackFailedAt = at;
    } finally {
      _asking.removeAll(missing);
    }
  }

  /// Queues [malId] for one batched [cover] shortly after (list cards ask one by one).
  /// After a failure of the fallback source, waits 5 minutes before asking again.
  void request(int? malId) {
    if (malId == null || malId <= 0 || _hasUpcoming(_byMalId[malId], DateTime.now().toUtc())) {
      return;
    }
    final failed = _fallbackFailedAt;
    if (failed != null && DateTime.now().difference(failed) < const Duration(minutes: 5)) return;
    _queue.add(malId);
    _queueTimer ??= Timer(const Duration(milliseconds: 300), () {
      _queueTimer = null;
      final ids = _queue.toList();
      _queue.clear();
      cover(ids);
    });
  }

  bool _fresh(DateTime? at, DateTime now) => at != null && now.difference(at) <= ttl;

  /// The LiveChart season as loaded (links and past episodes included), for the detail
  /// page's next episode and related links: one request for the whole app. Throws when
  /// nothing could be loaded, so a caller can ask again later.
  Future<List<LiveChartEpisode>> season() async {
    await ensureLoaded();
    if (!isLoaded) throw _error ?? StateError('LiveChart schedule not loaded');
    return _raw;
  }

  bool _isStale(DateTime now) => _loadedAt == null || now.difference(_loadedAt!) > ttl;

  /// Loads the schedule when nothing is loaded yet, when it is older than [ttl]
  /// or when [refresh] is true. Concurrent calls share one request. Never
  /// throws: a failure is kept in [error] and the previous schedule stays.
  Future<void> ensureLoaded({bool refresh = false, DateTime? now}) {
    if (!refresh && !_isStale(now ?? DateTime.now())) return Future.value();
    return _loading ??= _load(fromCache: !refresh).whenComplete(() => _loading = null);
  }

  Future<void> _load({required bool fromCache}) async {
    try {
      var raw = await _fetch(fromCache: fromCache);
      if (raw.isEmpty) {
        try {
          raw = await _fetchBackup(fromCache: fromCache);
        } catch (_) {}
      }
      replace(raw);
      _error = null;
    } catch (e) {
      try {
        final backup = await _fetchBackup(fromCache: fromCache);
        if (backup.isNotEmpty) {
          replace(backup);
          _error = null;
          notifyListeners();
          return;
        }
      } catch (_) {}
      _error = e;
    }
    notifyListeners();
  }

  /// Installs [raw] (episodes without a MAL id are ignored).
  @visibleForTesting
  void replace(List<LiveChartEpisode> raw, {DateTime? now}) {
    _raw = List.unmodifiable(raw);
    final parsed = raw
        .where((e) => e.malId != null && e.timestamp > 0)
        .map(AiringEpisode.fromLiveChart)
        .toList()
      ..sort((a, b) => a.airingAt.compareTo(b.airingAt));
    _all = List.unmodifiable(parsed);
    _byMalId
      ..clear()
      ..addEntries(_group(parsed));
    _loadedAt = now ?? DateTime.now();
  }

  static Iterable<MapEntry<int, List<AiringEpisode>>> _group(List<AiringEpisode> sorted) {
    final map = <int, List<AiringEpisode>>{};
    for (final e in sorted) {
      (map[e.malId] ??= []).add(e);
    }
    return map.entries;
  }

  /// The next episode of the anime with MAL id [malId] that has not aired yet
  /// at [now] (seasonal schedule first, then per-title AniList lookup), or null
  /// when none is known.
  AiringEpisode? nextEpisode(int? malId, {DateTime? now}) {
    if (malId == null) return null;
    final at = (now ?? DateTime.now()).toUtc();
    final primary = _byMalId[malId];
    if (primary != null) {
      for (final e in primary) {
        if (e.airingAt.isAfter(at)) return e;
      }
    }
    final fallback = _fallback[malId];
    if (fallback != null) {
      for (final e in fallback) {
        if (e.airingAt.isAfter(at)) return e;
      }
    }
    return null;
  }

  /// Forgets everything (NavigationMemory idle/sign-out, tests).
  void reset() {
    _byMalId.clear();
    _fallback.clear();
    _fallbackAt.clear();
    _asking.clear();
    _queue.clear();
    _queueTimer?.cancel();
    _queueTimer = null;
    _fallbackFailedAt = null;
    _all = const [];
    _raw = const [];
    _loadedAt = null;
    _error = null;
  }
}
