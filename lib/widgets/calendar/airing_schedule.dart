import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mwl_commons/mwl_commons.dart' show LiveChartEpisode;
import 'package:mywatchlist/services/api/Anilist/anilist_airing_batch.dart';
import 'package:mywatchlist/services/api/mwl_api.dart';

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
/// [nextEpisode] returns null while nothing is loaded or when the anime does
/// not air in the current season: callers then fall back to their own estimate.
/// Listen to the instance to rebuild when a refresh brings new times.
class AiringSchedule extends ChangeNotifier {
  AiringSchedule({AiringScheduleFetcher? fetcher, this.ttl = const Duration(minutes: 30)})
      : _fetch = fetcher ?? _defaultFetch;

  static AiringSchedule instance = AiringSchedule();

  final AiringScheduleFetcher _fetch;

  /// How long a loaded schedule is considered fresh.
  final Duration ttl;

  /// Next episode per MAL id from the weekly schedule, earliest first.
  final Map<int, List<AiringEpisode>> _byMalId = {};

  /// Per-title next episodes resolved in batches via AniList `idMal_in`.
  final Map<int, AiringEpisode> _anilistByMalId = {};
  final Set<int> _pendingMalIds = {};
  bool _batchScheduled = false;

  List<AiringEpisode> _all = const [];
  DateTime? _loadedAt;
  Future<void>? _loading;
  Object? _error;

  static Future<List<LiveChartEpisode>> _defaultFetch({required bool fromCache}) async {
    try {
      final result = await MwlApi.i.getLiveChartSchedule(fromCache: fromCache);
      if (result.isNotEmpty) return result;
    } catch (_) {
      // Fall back to AniList GraphQL weekly airing schedules.
    }
    return AnilistAiringBatch.instance.fetchWeeklyAiringSchedule();
  }

  /// True once a schedule has been loaded at least once.
  bool get isLoaded => _loadedAt != null;

  /// The last load error (null after a success).
  Object? get error => _error;

  /// When the schedule was last loaded.
  DateTime? get loadedAt => _loadedAt;

  /// Every known upcoming episode, sorted by air time.
  List<AiringEpisode> get episodes => _all;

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
      final raw = await _fetch(fromCache: fromCache);
      replace(raw);
      _error = null;
    } catch (e) {
      _error = e;
    }
    notifyListeners();
  }

  /// Installs [raw] (episodes without a MAL id are ignored).
  @visibleForTesting
  void replace(List<LiveChartEpisode> raw, {DateTime? now}) {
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

  /// Queues [malId] to be resolved via batched AniList `idMal_in` lookup.
  ///
  /// Multiple calls within the same event turn are coalesced into a single
  /// chunked GraphQL request (up to 50 IDs per call).
  void requestMalId(int? malId) {
    if (malId == null || malId <= 0) return;
    if (_anilistByMalId.containsKey(malId)) return;
    if (!_pendingMalIds.add(malId)) return;
    if (!_batchScheduled) {
      _batchScheduled = true;
      scheduleMicrotask(_flushMalIdBatch);
    }
  }

  Future<void> _flushMalIdBatch() async {
    _batchScheduled = false;
    if (_pendingMalIds.isEmpty) return;
    final ids = List<int>.of(_pendingMalIds);
    _pendingMalIds.clear();
    await ensureForMalIds(ids);
  }

  /// Resolves next episodes for [malIds] in batches of 50 via AniList GraphQL.
  Future<void> ensureForMalIds(Iterable<int> malIds, {bool force = false}) async {
    try {
      final fetched = await AnilistAiringBatch.instance.forMalIds(malIds, force: force);
      if (fetched.isEmpty) return;
      var changed = false;
      for (final entry in fetched.entries) {
        final next = AiringEpisode(
          malId: entry.key,
          episode: entry.value.episode,
          airingAt: entry.value.airingAt,
          title: entry.value.title,
          relatedLinks: {
            'mal': 'https://myanimelist.net/anime/${entry.key}',
            if (entry.value.anilistId != null && entry.value.anilistId! > 0)
              'anilist': 'https://anilist.co/anime/${entry.value.anilistId}',
          },
        );
        final prev = _anilistByMalId[entry.key];
        if (prev == null ||
            prev.episode != next.episode ||
            prev.airingAt != next.airingAt) {
          _anilistByMalId[entry.key] = next;
          changed = true;
        }
      }
      if (changed) notifyListeners();
    } catch (_) {
      // Non-fatal: callers keep weekly schedule or broadcast estimate.
    }
  }

  /// The next episode of the anime with MAL id [malId] that has not aired yet
  /// at [now], or null when neither AniList nor the weekly schedule has one.
  AiringEpisode? nextEpisode(int? malId, {DateTime? now}) {
    if (malId == null) return null;
    final at = (now ?? DateTime.now()).toUtc();
    final ani = _anilistByMalId[malId];
    if (ani != null && ani.airingAt.isAfter(at)) return ani;
    final list = _byMalId[malId];
    if (list == null) return null;
    for (final e in list) {
      if (e.airingAt.isAfter(at)) return e;
    }
    return null;
  }

  /// Forgets everything (tests, sign-out).
  @visibleForTesting
  void reset() {
    _byMalId.clear();
    _anilistByMalId.clear();
    _pendingMalIds.clear();
    _batchScheduled = false;
    _all = const [];
    _loadedAt = null;
    _error = null;
  }
}
