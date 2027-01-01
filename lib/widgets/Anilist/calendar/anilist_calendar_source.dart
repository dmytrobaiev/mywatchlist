import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/services/api/Anilist/anilist_discover_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_disk_cache.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_graphql.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_media.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/user/session_scoped_caches.dart';
import 'package:mywatchlist/user/user_anilist_v2.dart';

/// The signed-in user's list entry of a calendar title (what the long press needs).
@immutable
class AnilistCalendarEntry {
  /// The list entry id (not the media id).
  final int id;

  /// AniList `MediaListStatus` (`CURRENT`, `PLANNING`…).
  final String status;
  final int progress;

  /// 0-10, 0 without a score.
  final double score;

  const AnilistCalendarEntry({required this.id, required this.status, this.progress = 0, this.score = 0});

  static AnilistCalendarEntry? fromJson(Object? json) {
    if (json is! Map || json['id'] is! num || json['status'] is! String) return null;
    return AnilistCalendarEntry(
      id: (json['id'] as num).toInt(),
      status: json['status'] as String,
      progress: (json['progress'] as num?)?.toInt() ?? 0,
      score: (json['score'] as num?)?.toDouble() ?? 0,
    );
  }

  /// Watching, planning, paused or rewatching: the titles "My titles" follows.
  bool get followed => status == 'CURRENT' || status == 'PLANNING' || status == 'PAUSED' || status == 'REPEATING';
}

/// One episode of AniList's `airingSchedules`, with the viewer's entry of its title.
@immutable
class AnilistCalendarEpisode {
  final AnilistMedia media;
  final int episode;

  /// UTC.
  final DateTime at;
  final AnilistCalendarEntry? entry;

  const AnilistCalendarEpisode({required this.media, required this.episode, required this.at, this.entry});

  AnilistCalendarEpisode withEntry(AnilistCalendarEntry? e) =>
      AnilistCalendarEpisode(media: media, episode: episode, at: at, entry: e);

  /// Episode 1: the title premieres.
  bool get premiere => episode == 1;

  /// The last episode AniList knows of (a title of more than one episode).
  bool get finale {
    final total = media.episodes;
    return total != null && total > 1 && episode == total;
  }
}

/// A calendar week: seven days from [start] (a calendar date in the time zone setting).
typedef _WeekKey = ({bool mine, int start, bool auth, bool adult, String zone, String lang});

class _Kept {
  final DateTime at;
  final List<AnilistCalendarEpisode> items;
  const _Kept(this.at, this.items);
}

/// AniList's airing schedule by week, for the calendar.
///
/// - "All anime" reads `Page.airingSchedules` over the week's time window; signed in, each
///   title carries the viewer's entry.
/// - "My titles" first reads the viewer's releasing and upcoming list titles
///   (`Page.media(onList: true)`), then only their episodes (`mediaId_in`): a page or two a
///   month instead of hundreds of episodes.
/// - Pages go out in batches ([AnilistGraphql.batch], [pagesPerRequest] aliases per request,
///   several weeks at once), weeks are kept [ttl] (30 minutes) and a week asked twice shares
///   one load; [peekWeeks] gives kept weeks without waiting (the page reopens with no
///   spinner and no request). Nothing is polled.
class AnilistCalendarSource {
  AnilistCalendarSource({
    AnilistGraphql? client,
    AnilistDiscoverService? discover,
    String Function()? titleLang,
    DateTime Function()? clock,
    AnilistDiskCache? disk,
    String? Function()? user,
    this.ttl = const Duration(minutes: 30),
  })  : _client = client,
        _disk = disk,
        _user = user ?? (() => UserAnilistV2.instance.username),
        _discover = discover,
        _titleLang = titleLang ?? (() => Preferences.general.preferredTitle.name),
        _clock = clock ?? DateTime.now {
    SessionScopedCaches.register(AccountType.anilist, clear);
  }

  static AnilistCalendarSource instance = AnilistCalendarSource();

  /// Aliases of one request (AniList counts requests; a few pages stay under its complexity cap).
  static const int pagesPerRequest = 3;
  static const int perPage = 50;

  /// Pages read at most for one week ("All anime" holds a few hundred episodes a week).
  static const int maxPagesPerWeek = 12;

  final AnilistGraphql? _client;
  final AnilistDiscoverService? _discover;
  final String Function() _titleLang;
  final DateTime Function() _clock;
  final Duration ttl;

  AnilistGraphql get _gql => _client ?? AnilistGraphql.instance;
  AnilistDiscoverService get _disc => _discover ?? AnilistDiscoverService.instance;

  final AnilistDiskCache? _disk;
  AnilistDiskCache get _store => _disk ?? AnilistDiskCache.instance;
  final String? Function() _user;

  /// Set by [clear]: a week saved before it is not read back (a pull to refresh asks AniList).
  DateTime? _clearedAt;

  /// Where the week [key] is saved on the device: the memory key and the account.
  String _diskKey(_WeekKey key) => 'cal:${key.mine ? 'mine' : 'all'}|${key.start}|'
      '${key.auth ? 'u:${(_user() ?? '').toLowerCase()}' : 'anon'}|${key.adult ? 1 : 0}|${key.zone}|${key.lang}';

  /// The week [key] as saved on the device (AniList's raw episodes, and for "My titles" the
  /// entries of the followed titles) while younger than [ttl].
  Future<_Kept?> _readWeek(_WeekKey key) async {
    final hit = await _store.read(_diskKey(key), maxAge: ttl);
    final json = hit?.json;
    final cleared = _clearedAt;
    if (hit == null || json is! Map || json['rows'] is! List) return null;
    if (cleared != null && !hit.at.isAfter(cleared)) return null;
    final raw = json['entries'];
    final entries = key.mine && raw is Map
        ? {
            for (final e in raw.entries)
              if (int.tryParse('${e.key}') case final id?)
                if (AnilistCalendarEntry.fromJson(e.value) case final entry?) id: entry,
          }
        : null;
    final items = parsePage({'airingSchedules': json['rows']},
            titleLang: key.lang, adult: key.adult, entries: entries)
        .items;
    return _Kept(hit.at, items);
  }

  bool get signedIn => _disc.signedIn;

  final Map<_WeekKey, _Kept> _weeks = {};

  /// The adult setting of the last read (what [peekWeeks] keys on).
  bool? _lastAdult;

  /// Requests this source sent (tests, diagnostics).
  int requests = 0;
  final Map<_WeekKey, Future<List<AnilistCalendarEpisode>>> _loading = {};
  ({DateTime at, Map<int, AnilistCalendarEntry> entries, Map<int, AnilistMedia> media})? _list;
  Future<({Map<int, AnilistCalendarEntry> entries, Map<int, AnilistMedia> media})>? _listLoading;

  /// The kept episodes of the weeks starting on [weekStarts] when all are kept and fresh,
  /// soonest first; null otherwise (then [weeks] reads them).
  List<AnilistCalendarEpisode>? peekWeeks(
    Iterable<DateTime> weekStarts, {
    required bool mine,
    required TimezonePref zone,
  }) {
    final adult = _lastAdult;
    if (adult == null) return null;
    final auth = signedIn;
    final lang = _titleLang();
    final now = _clock();
    final out = <AnilistCalendarEpisode>[];
    for (final d in weekStarts) {
      final kept = _weeks[(
        mine: mine && auth,
        start: DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch,
        auth: auth,
        adult: adult,
        zone: zone.name,
        lang: lang,
      )];
      if (kept == null || now.difference(kept.at) >= ttl) return null;
      out.addAll(kept.items);
    }
    out.sort((a, b) => a.at.compareTo(b.at));
    return out;
  }

  /// Forgets every week and the list (account change, pull to refresh).
  void clear() {
    _weeks.clear();
    _loading.clear();
    _list = null;
    _listLoading = null;
    _clearedAt = _clock();
  }

  /// The UTC start of the calendar date [day] in [zone].
  static DateTime dayStart(DateTime day, TimezonePref zone) => switch (zone) {
        TimezonePref.utc => DateTime.utc(day.year, day.month, day.day),
        TimezonePref.jst => DateTime.utc(day.year, day.month, day.day).subtract(const Duration(hours: 9)),
        TimezonePref.local => DateTime(day.year, day.month, day.day).toUtc(),
      };

  /// The episodes of the weeks starting on [weekStarts] (calendar dates in [zone]), soonest
  /// first. [mine] keeps the viewer's followed titles (signed in only).
  Future<List<AnilistCalendarEpisode>> weeks(
    Iterable<DateTime> weekStarts, {
    required bool mine,
    required TimezonePref zone,
  }) async {
    final auth = signedIn;
    final mineNow = mine && auth;
    final adult = await _disc.adultAllowed();
    _lastAdult = adult;
    final lang = _titleLang();
    final now = _clock();
    _WeekKey keyOf(DateTime d) => (
          mine: mineNow,
          start: DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch,
          auth: auth,
          adult: adult,
          zone: zone.name,
          lang: lang,
        );
    final starts = [for (final d in weekStarts) DateTime(d.year, d.month, d.day)];
    final missing = <DateTime>[];
    for (final d in starts) {
      final key = keyOf(d);
      final kept = _weeks[key];
      if (kept != null && now.difference(kept.at) < ttl) continue;
      if (_loading.containsKey(key)) continue;
      missing.add(d);
    }
    if (missing.isNotEmpty) {
      final since = AnilistDiskCache.epoch;
      // The weeks saved on the device within [ttl] first (a restart shows them without a
      // request), then one load for the others. Registered at once: a week asked again
      // meanwhile shares it.
      final group = () async {
        final saved = await Future.wait([for (final d in missing) _readWeek(keyOf(d))]);
        final absent = [
          for (var i = 0; i < missing.length; i++)
            if (saved[i] == null) missing[i],
        ];
        final loaded = absent.isEmpty
            ? const <({List<AnilistCalendarEpisode> items, Map<String, dynamic> raw})>[]
            : await _load(absent, mine: mineNow, auth: auth, adult: adult, zone: zone, lang: lang);
        var next = 0;
        return [
          for (var i = 0; i < missing.length; i++)
            saved[i] != null ? (kept: saved[i]!, raw: null) : (kept: _Kept(_clock(), loaded[next].items), raw: loaded[next++].raw),
        ];
      }();
      for (var i = 0; i < missing.length; i++) {
        final key = keyOf(missing[i]);
        // Kept before the caller sees it: a clear right after the answer stays a clear.
        final one = group.then((all) {
          final week = all[i];
          _weeks[key] = week.kept;
          final raw = week.raw;
          if (raw != null) {
            unawaited(_store.write(_diskKey(key), raw,
                maxAge: ttl, at: week.kept.at, since: since, large: week.kept.items.length > 100));
          }
          return week.kept.items;
        });
        _loading[key] = one;
        one.then<void>((_) {}, onError: (Object _) {}).whenComplete(() {
          if (identical(_loading[key], one)) _loading.remove(key);
        });
      }
    }
    final out = <AnilistCalendarEpisode>[];
    for (final d in starts) {
      final key = keyOf(d);
      final pending = _loading[key];
      out.addAll(pending != null ? await pending : _weeks[key]?.items ?? const []);
    }
    out.sort((a, b) => a.at.compareTo(b.at));
    return out;
  }

  /// Puts [entry] on every kept episode of [mediaId] (after a write from the calendar).
  void updateEntry(int mediaId, AnilistCalendarEntry entry) {
    for (final k in _weeks.keys.toList()) {
      final kept = _weeks[k]!;
      if (!kept.items.any((e) => e.media.id == mediaId)) continue;
      _weeks[k] = _Kept(kept.at, [
        for (final e in kept.items) e.media.id == mediaId ? e.withEntry(entry) : e,
      ]);
    }
    final list = _list;
    if (list != null && list.entries.containsKey(mediaId)) {
      list.entries[mediaId] = entry;
    }
    // The saved weeks hold the old entry: read again after a restart.
    unawaited(_store.forgetPrefix('cal:'));
  }

  /// The episodes of each week of [starts], with AniList's raw rows to save.
  Future<List<({List<AnilistCalendarEpisode> items, Map<String, dynamic> raw})>> _load(
    List<DateTime> starts, {
    required bool mine,
    required bool auth,
    required bool adult,
    required TimezonePref zone,
    required String lang,
  }) async {
    List<int>? ids;
    Map<int, AnilistCalendarEntry> entries = const {};
    if (mine) {
      final list = await _followed(lang);
      entries = list.entries;
      ids = entries.keys.toList();
      if (ids.isEmpty) {
        return [
          for (final _ in starts) (items: const <AnilistCalendarEpisode>[], raw: <String, dynamic>{'rows': []}),
        ];
      }
    }
    final rawEntries = {
      for (final e in entries.entries)
        '${e.key}': {'id': e.value.id, 'status': e.value.status, 'progress': e.value.progress, 'score': e.value.score},
    };
    final rawRows = [for (final _ in starts) <Object?>[]];
    final windows = [
      for (final d in starts)
        (
          from: dayStart(d, zone).millisecondsSinceEpoch ~/ 1000 - 1,
          to: dayStart(DateTime(d.year, d.month, d.day + 7), zone).millisecondsSinceEpoch ~/ 1000,
        ),
    ];
    final results = [for (final _ in starts) <AnilistCalendarEpisode>[]];
    final next = [for (final _ in starts) 1];
    final media = auth && !mine ? 'mediaListEntry { id status progress score(format: POINT_10_DECIMAL) }' : '';
    while (true) {
      final todo = <(int week, int page)>[
        for (var w = 0; w < starts.length; w++)
          if (next[w] > 0 && next[w] <= maxPagesPerWeek) (w, next[w]),
      ];
      if (todo.isEmpty) break;
      for (var i = 0; i < todo.length; i += pagesPerRequest) {
        final chunk = todo.sublist(i, (i + pagesPerRequest).clamp(0, todo.length));
        final parts = <String, String>{
          for (final (w, p) in chunk)
            'w${w}p$p': '''
              Page(page: $p, perPage: $perPage) {
                pageInfo { hasNextPage }
                airingSchedules(airingAt_greater: ${windows[w].from}, airingAt_lesser: ${windows[w].to},
                    ${ids != null ? r'mediaId_in: $ids, ' : ''}sort: TIME) {
                  episode airingAt
                  media {
                    id type format status episodes isAdult
                    title { romaji english native } coverImage { large }
                    $media
                  }
                }
              }''',
        };
        requests++;
        final batch = await _gql.batch(
          parts,
          variables: {if (ids != null) 'ids': GqlVar('[Int]', ids)},
          auth: auth,
        );
        for (final (w, p) in chunk) {
          final page = batch.require('w${w}p$p');
          final parsed = parsePage(page, titleLang: lang, adult: adult, entries: mine ? entries : null);
          results[w].addAll(parsed.items);
          final rows = page['airingSchedules'];
          if (rows is List) rawRows[w].addAll(rows);
          next[w] = parsed.hasNext && parsed.items.isNotEmpty ? p + 1 : 0;
        }
      }
    }
    return [
      for (var w = 0; w < starts.length; w++)
        (items: results[w], raw: <String, dynamic>{'rows': rawRows[w], if (mine) 'entries': rawEntries}),
    ];
  }

  /// The viewer's releasing and upcoming anime on their list, followed ones only, by media id.
  Future<({Map<int, AnilistCalendarEntry> entries, Map<int, AnilistMedia> media})> _followed(String lang) {
    final kept = _list;
    if (kept != null && _clock().difference(kept.at) < ttl) {
      return Future.value((entries: kept.entries, media: kept.media));
    }
    return _listLoading ??= () async {
      try {
        final entries = <int, AnilistCalendarEntry>{};
        final media = <int, AnilistMedia>{};
        for (var page = 1; page <= 10; page++) {
          requests++;
          final data = await _gql.query('''
            query (\$page: Int) {
              Page(page: \$page, perPage: 50) {
                pageInfo { hasNextPage }
                media(onList: true, type: ANIME, status_in: [RELEASING, NOT_YET_RELEASED]) {
                  id type episodes title { romaji english native } coverImage { large }
                  mediaListEntry { id status progress score(format: POINT_10_DECIMAL) }
                }
              }
            }
          ''', variables: {'page': page}, auth: true);
          final p = data['Page'];
          final rows = p is Map ? p['media'] : null;
          if (rows is List) {
            for (final m in rows) {
              if (m is! Map<String, dynamic> || m['id'] is! num) continue;
              final entry = AnilistCalendarEntry.fromJson(m['mediaListEntry']);
              if (entry == null || !entry.followed) continue;
              final id = (m['id'] as num).toInt();
              entries[id] = entry;
              media[id] = AnilistMedia.fromJson(m, titleLang: lang);
            }
          }
          final info = p is Map ? p['pageInfo'] : null;
          if (!(info is Map && info['hasNextPage'] == true)) break;
        }
        _list = (at: _clock(), entries: entries, media: media);
        return (entries: entries, media: media);
      } finally {
        _listLoading = null;
      }
    }();
  }

  /// One `Page` of `airingSchedules`. [entries] (My titles) gives each title its entry;
  /// otherwise the entry is read from `mediaListEntry`. Adult titles stay out unless [adult].
  @visibleForTesting
  static ({List<AnilistCalendarEpisode> items, bool hasNext}) parsePage(
    Map<String, dynamic> page, {
    String titleLang = 'ro',
    bool adult = false,
    Map<int, AnilistCalendarEntry>? entries,
  }) {
    final rows = page['airingSchedules'];
    final info = page['pageInfo'];
    return (
      items: [
        if (rows is List)
          for (final r in rows)
            if (r is Map && r['media'] is Map<String, dynamic> && r['airingAt'] is num)
              if (adult || (r['media'] as Map)['isAdult'] != true)
                () {
                  final m = r['media'] as Map<String, dynamic>;
                  final media = AnilistMedia.fromJson(m, titleLang: titleLang);
                  return AnilistCalendarEpisode(
                    media: media,
                    episode: (r['episode'] as num?)?.toInt() ?? 0,
                    at: DateTime.fromMillisecondsSinceEpoch((r['airingAt'] as num).toInt() * 1000, isUtc: true),
                    entry: entries != null ? entries[media.id] : AnilistCalendarEntry.fromJson(m['mediaListEntry']),
                  );
                }(),
      ],
      hasNext: info is Map && info['hasNextPage'] == true,
    );
  }
}
