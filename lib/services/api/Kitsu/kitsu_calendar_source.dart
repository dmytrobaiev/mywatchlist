import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/services/api/Kitsu/kitsu_cached.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_http.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_library.dart' show KitsuLibrary, listStatusOfKitsu;
import 'package:mywatchlist/services/api/Kitsu/kitsu_media.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_viewer.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/user/session_scoped_caches.dart';
import 'package:mywatchlist/user/user_manager.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart' show ListEntryStatus, ReleaseState;

/// A title of the Kitsu calendar (what its rows and posters show).
@immutable
class KitsuCalendarTitle {
  final int id;
  final String? slug;
  final String title;
  final String? posterUrl;

  /// Episodes of the title, 0 when Kitsu does not know.
  final int episodes;
  final ReleaseState state;

  const KitsuCalendarTitle({
    required this.id,
    required this.title,
    this.slug,
    this.posterUrl,
    this.episodes = 0,
    this.state = ReleaseState.unknown,
  });
}

/// The signed-in user's library entry of a calendar title (what the long press needs).
@immutable
class KitsuCalendarEntry {
  /// The library-entry id (not the media id).
  final String id;
  final ListEntryStatus status;
  final int progress;
  final bool repeating;

  /// 0-10, 0 without a rating.
  final int score;

  const KitsuCalendarEntry({
    required this.id,
    required this.status,
    this.progress = 0,
    this.repeating = false,
    this.score = 0,
  });

  /// Watching, planned, on hold or rewatching: the titles "My titles" follows.
  bool get followed =>
      repeating ||
      status == ListEntryStatus.current ||
      status == ListEntryStatus.planned ||
      status == ListEntryStatus.onHold;

  KitsuCalendarEntry copyWith({ListEntryStatus? status, int? progress}) => KitsuCalendarEntry(
        id: id,
        status: status ?? this.status,
        progress: progress ?? this.progress,
        repeating: repeating,
        score: score,
      );
}

/// One episode on the calendar: its date and, when the title is in the library, the entry.
///
/// Kitsu has no schedule: [exact] episodes come from `nextRelease` (a time), the others from an
/// episode's `releasedAt` (a date Kitsu gives as a day, without a time; [at] is then midnight
/// UTC of that day and only its date counts).
@immutable
class KitsuCalendarEpisode {
  final KitsuCalendarTitle media;

  /// Null when Kitsu gives the date of the next episode without its number.
  final int? episode;

  /// UTC.
  final DateTime at;
  final bool exact;
  final KitsuCalendarEntry? entry;

  const KitsuCalendarEpisode({
    required this.media,
    required this.at,
    this.episode,
    this.exact = true,
    this.entry,
  });

  KitsuCalendarEpisode withEntry(KitsuCalendarEntry? e) =>
      KitsuCalendarEpisode(media: media, at: at, episode: episode, exact: exact, entry: e);

  /// Episode 1: the title premieres.
  bool get premiere => episode == 1;

  /// The last episode Kitsu knows of (a title of more than one episode).
  bool get finale => media.episodes > 1 && episode == media.episodes;
}

/// A followed title that is airing or coming but for which Kitsu gives no date at all.
@immutable
class KitsuUndatedTitle {
  final KitsuCalendarTitle media;
  final KitsuCalendarEntry? entry;
  const KitsuUndatedTitle(this.media, this.entry);
}

/// What the calendar shows: the dated episodes (by time) and the titles without a date.
@immutable
class KitsuCalendarData {
  final List<KitsuCalendarEpisode> episodes;
  final List<KitsuUndatedTitle> undated;
  const KitsuCalendarData(this.episodes, [this.undated = const []]);

  static const KitsuCalendarData empty = KitsuCalendarData([]);
}

/// The Kitsu calendar's data. Kitsu has no airing schedule, so it is built from what it has:
///
/// - "My titles" (signed in): ONE `/library-entries` read of the Watching and Plan to watch
///   anime (sparse fields, up to 500 entries a page), giving each title's `nextRelease`, then
///   ONE GraphQL batch of the last episodes of the airing ones (number and `releasedAt`), which
///   places the aired and the announced episodes on their day.
/// - "All anime": the most followed airing anime (`/anime?filter[status]=current`, [allPages]
///   pages read at once) with their `nextRelease`, plus the library's titles when signed in.
///
/// Every answer is kept in memory and on the device ([kitsuCached], [maxAge]); [peek] gives the
/// last data at once, so a reopen shows it with no spinner and no request. Nothing is polled.
class KitsuCalendarSource {
  KitsuCalendarSource({
    KitsuHttp? http,
    KitsuGraphql? graphql,
    KitsuViewer? viewer,
    KitsuMemoryCache? cache,
    bool Function()? signedIn,
    String Function()? titleLang,
    DateTime Function()? clock,
  })  : _http = http,
        _graphql = graphql,
        _viewer = viewer,
        _cache = cache,
        _signedIn = signedIn ?? (() => UserManager.instance.isAuthenticated(AccountType.kitsu)),
        _titleLang = titleLang ?? (() => Preferences.general.preferredTitle.name),
        _clock = clock ?? DateTime.now {
    SessionScopedCaches.register(AccountType.kitsu, clear);
  }

  static KitsuCalendarSource instance = KitsuCalendarSource();

  static const Duration maxAge = Duration(hours: 1);

  /// Pages of 20 of "All anime" (the most followed airing titles), read in parallel.
  static const int allPages = 5;

  /// Library entries of one page (Kitsu accepts up to 500).
  static const int libraryPage = 500;

  /// Titles of one GraphQL request of the episode batch.
  static const int titlesPerBatch = 40;

  /// Last episodes read per title (by number, newest first).
  static const int episodesPerTitle = 20;

  /// Episodes kept around today: older or later ones are not on the calendar.
  static const Duration pastWindow = Duration(days: 100);
  static const Duration futureWindow = Duration(days: 200);

  static const String _animeFields = 'canonicalTitle,titles,posterImage,episodeCount,status,nextRelease,slug';

  final KitsuHttp? _http;
  final KitsuGraphql? _graphql;
  final KitsuViewer? _viewer;
  final KitsuMemoryCache? _cache;
  final bool Function() _signedIn;
  final String Function() _titleLang;
  final DateTime Function() _clock;

  KitsuHttp get _rest => _http ?? KitsuHttp.instance;
  KitsuGraphql get _gql => _graphql ?? KitsuGraphql.instance;
  KitsuViewer get _me => _viewer ?? KitsuViewer.instance;

  bool get signedIn => _signedIn();

  final Map<bool, ({KitsuCalendarData data, DateTime at})> _kept = {};
  final Map<bool, Future<KitsuCalendarData>> _loading = {};
  int _epoch = 0;

  /// The data of the [mine] view read less than [maxAge] ago, null otherwise; sends nothing.
  KitsuCalendarData? peek({required bool mine}) {
    final kept = _kept[mine && signedIn];
    if (kept == null || _clock().difference(kept.at) >= maxAge) return null;
    return kept.data;
  }

  /// The [mine] view ("My titles") or "All anime"; [force] (pull to refresh) reads Kitsu again.
  Future<KitsuCalendarData> load({required bool mine, bool force = false}) {
    final view = mine && signedIn;
    if (!force) {
      final kept = peek(mine: view);
      if (kept != null) return SynchronousFuture(kept);
      final running = _loading[view];
      if (running != null) return running;
    }
    final epoch = _epoch;
    final future = _build(view, force: force).then((data) {
      if (epoch == _epoch) _kept[view] = (data: data, at: _clock());
      return data;
    });
    _loading[view] = future;
    future.whenComplete(() {
      if (identical(_loading[view], future)) _loading.remove(view);
    }).ignore();
    return future;
  }

  Future<KitsuCalendarData> _build(bool mine, {required bool force}) async {
    final lang = _titleLang();
    if (mine) return _library(lang, force: force);
    // "All anime" still shows when the library cannot be read (an expired session).
    final library = signedIn ? _library(lang, force: force).then<KitsuCalendarData?>((d) => d, onError: (_) => null) : null;
    final all = await _all(lang, force: force);
    return merge(all, await library);
  }

  /// A title's entry changed (the long press saved a progress): both views show it at once,
  /// and the library is read again next time (memory and device copies are dropped).
  Future<void> updateEntry(int mediaId, KitsuCalendarEntry entry) async {
    for (final view in _kept.keys.toList()) {
      final kept = _kept[view]!;
      _kept[view] = (
        data: KitsuCalendarData(
          [for (final e in kept.data.episodes) e.media.id == mediaId ? e.withEntry(entry) : e],
          [for (final u in kept.data.undated) u.media.id == mediaId ? KitsuUndatedTitle(u.media, entry) : u],
        ),
        at: kept.at,
      );
    }
    final id = await _me.id();
    await (_cache ?? KitsuMemoryCache.instance).forgetPrefix('cal:lib:$id:');
  }

  /// Forgets the data kept in memory (account switch, sign-out).
  void clear() {
    _epoch++;
    _kept.clear();
    _loading.clear();
  }

  // -- the library part ---------------------------------------------------------------------

  Future<KitsuCalendarData> _library(String lang, {required bool force}) async {
    final userId = await _me.id();
    final entries = await kitsuCached<List<KitsuCalendarSeed>>(
      'cal:lib:$userId:$lang',
      maxAge: maxAge,
      force: force,
      large: true,
      cache: _cache,
      load: () async {
        final pages = <Object?>[];
        var offset = 0;
        // One page holds 500 entries: a second one is for very long plans.
        for (var i = 0; i < 3; i++) {
          final json = await _rest.getJson('/library-entries', auth: true, query: {
            'filter[userId]': userId,
            'filter[kind]': 'anime',
            'filter[status]': 'current,planned',
            'include': 'anime',
            'fields[libraryEntries]': 'status,progress,reconsuming,ratingTwenty,anime',
            'fields[anime]': _animeFields,
            'page[limit]': '$libraryPage',
            'page[offset]': '$offset',
          });
          pages.add(json);
          final doc = KitsuDocument.from(json);
          if (!doc.hasNext || doc.data.isEmpty) break;
          offset += doc.data.length;
        }
        return {'pages': pages};
      },
      parse: (json) => parseLibrary(json, titleLang: lang),
    );
    final airing = [
      for (final t in entries)
        if (t.media.state == ReleaseState.releasing || t.nextRelease != null) t.media.id,
    ];
    final episodes = airing.isEmpty ? const <int, List<KitsuCalendarUnit>>{} : await _episodes(userId, airing, force: force);
    return build(entries, episodes, now: _clock());
  }

  /// The last episodes of [ids], one GraphQL request per [titlesPerBatch] titles.
  Future<Map<int, List<KitsuCalendarUnit>>> _episodes(String userId, List<int> ids, {required bool force}) async {
    final sorted = [...ids]..sort();
    try {
      return await kitsuCached<Map<int, List<KitsuCalendarUnit>>>(
        'cal:eps:$userId:${_stableIds(sorted)}',
        maxAge: maxAge,
        force: force,
        large: true,
        cache: _cache,
        load: () async {
          final out = <String, Object?>{};
          final batches = <Future<void>>[];
          for (var i = 0; i < sorted.length; i += titlesPerBatch) {
            final chunk = sorted.sublist(i, i + titlesPerBatch > sorted.length ? sorted.length : i + titlesPerBatch);
            batches.add(_gql.batch({
              for (final id in chunk)
                't$id': 'findAnimeById(id: "$id") { episodes(first: $episodesPerTitle, '
                    'sort: [{ on: NUMBER, direction: DESCENDING }]) { nodes { number releasedAt } } }',
            }).then((b) => out.addAll(b.data)));
          }
          await Future.wait(batches);
          return out;
        },
        parse: parseEpisodes,
      );
    } catch (_) {
      // The dates of nextRelease still show without the episodes.
      return const {};
    }
  }

  static String _stableIds(List<int> ids) {
    var h = 0x811c9dc5;
    for (final id in ids) {
      for (final c in '$id,'.codeUnits) {
        h ^= c;
        h = (h * 0x01000193) & 0xffffffff;
      }
    }
    return h.toRadixString(16).padLeft(8, '0');
  }

  // -- the "All anime" part -----------------------------------------------------------------

  Future<List<KitsuCalendarSeed>> _all(String lang, {required bool force}) => kitsuCached<List<KitsuCalendarSeed>>(
        'cal:all:$lang',
        maxAge: maxAge,
        force: force,
        large: true,
        cache: _cache,
        load: () async {
          final pages = await Future.wait([
            for (var i = 0; i < allPages; i++)
              _rest.getJson('/anime', query: {
                'filter[status]': 'current',
                'sort': '-userCount',
                'fields[anime]': _animeFields,
                'page[limit]': '20',
                'page[offset]': '${i * 20}',
              }),
          ]);
          return {'pages': pages};
        },
        parse: (json) => parseAll(json, titleLang: lang),
      );

  // -- parsing ------------------------------------------------------------------------------

  static KitsuCalendarTitle _title(Map<String, dynamic> resource, KitsuDocument doc, String lang) {
    final m = KitsuMedia.fromResource(resource, doc, titleLang: lang, isAnime: true);
    final slug = kitsuAttrs(resource)['slug'];
    return KitsuCalendarTitle(
      id: m.id,
      slug: slug is String && slug.isNotEmpty ? slug : null,
      title: m.title,
      posterUrl: m.largePosterUrl ?? m.posterUrl,
      episodes: m.total,
      state: m.releaseState,
    );
  }

  static DateTime? _date(Object? v) => v is String ? DateTime.tryParse(v)?.toUtc() : null;

  static List<Map<String, dynamic>> _pages(Object? json) {
    final pages = json is Map ? json['pages'] : null;
    return [
      if (pages is List)
        for (final p in pages)
          if (p is Map<String, dynamic>) p,
    ];
  }

  /// The library titles of a `/library-entries` read (`{pages: [...]}`).
  @visibleForTesting
  static List<KitsuCalendarSeed> parseLibrary(Object? json, {required String titleLang}) {
    final out = <KitsuCalendarSeed>[];
    final seen = <int>{};
    for (final page in _pages(json)) {
      final doc = KitsuDocument.from(page);
      for (final r in doc.data) {
        final res = doc.related(r, 'anime');
        final a = kitsuAttrs(r);
        final status = listStatusOfKitsu(a['status']);
        if (res == null || status == null) continue;
        final media = _title(res, doc, titleLang);
        if (media.id == 0 || !seen.add(media.id)) continue;
        final rating = a['ratingTwenty'];
        out.add(KitsuCalendarSeed(
          media,
          _date(kitsuAttrs(res)['nextRelease']),
          KitsuCalendarEntry(
            id: '${r['id']}',
            status: status,
            progress: (a['progress'] as num?)?.toInt() ?? 0,
            repeating: a['reconsuming'] == true,
            score: rating is num ? KitsuLibrary.scoreOfTwenty(rating.toInt()) : 0,
          ),
        ));
      }
    }
    return out;
  }

  /// The airing titles of the "All anime" pages (`{pages: [...]}`).
  @visibleForTesting
  static List<KitsuCalendarSeed> parseAll(Object? json, {required String titleLang}) {
    final out = <KitsuCalendarSeed>[];
    final seen = <int>{};
    for (final page in _pages(json)) {
      final doc = KitsuDocument.from(page);
      for (final r in doc.data) {
        final media = _title(r, doc, titleLang);
        if (media.id == 0 || !seen.add(media.id)) continue;
        out.add(KitsuCalendarSeed(media, _date(kitsuAttrs(r)['nextRelease'])));
      }
    }
    return out;
  }

  /// The episodes of the GraphQL batch (`t<id>` aliases), by media id.
  @visibleForTesting
  static Map<int, List<KitsuCalendarUnit>> parseEpisodes(Object? json) {
    final out = <int, List<KitsuCalendarUnit>>{};
    if (json is! Map) return out;
    json.forEach((alias, value) {
      final id = int.tryParse('$alias'.substring(1));
      final episodes = value is Map ? value['episodes'] : null;
      final nodes = episodes is Map ? episodes['nodes'] : null;
      if (id == null || nodes is! List) return;
      out[id] = [
        for (final n in nodes)
          if (n is Map && n['number'] is num) KitsuCalendarUnit((n['number'] as num).toInt(), _date(n['releasedAt'])),
      ];
    });
    return out;
  }

  /// The calendar of [titles]: each title's announced and aired episodes near [now], its
  /// `nextRelease` as the exact time of its next episode, and the followed airing titles with
  /// no date at all in [KitsuCalendarData.undated].
  @visibleForTesting
  static KitsuCalendarData build(List<KitsuCalendarSeed> titles, Map<int, List<KitsuCalendarUnit>> episodes,
      {required DateTime now}) {
    final from = now.toUtc().subtract(pastWindow);
    final to = now.toUtc().add(futureWindow);
    final out = <KitsuCalendarEpisode>[];
    final undated = <KitsuUndatedTitle>[];
    for (final t in titles) {
      final units = [
        for (final u in episodes[t.media.id] ?? const <KitsuCalendarUnit>[])
          if (u.at != null) u,
      ]..sort((a, b) => a.number.compareTo(b.number));
      final next = t.nextRelease;
      // The episode nextRelease is about: the first one not out yet, else the one after the
      // last out (Kitsu lists episodes once they are announced, often after they air).
      int? nextNumber;
      if (next != null && units.isNotEmpty) {
        final coming = units.where((u) => !u.at!.isBefore(_day(now.toUtc())));
        nextNumber = coming.isNotEmpty ? coming.first.number : units.last.number + 1;
        if (t.media.episodes > 0 && nextNumber > t.media.episodes) nextNumber = null;
      }
      var dated = false;
      for (final u in units) {
        if (u.number == nextNumber) continue;
        if (u.at!.isBefore(from) || u.at!.isAfter(to)) continue;
        out.add(KitsuCalendarEpisode(media: t.media, episode: u.number, at: u.at!, exact: false, entry: t.entry));
        if (!u.at!.isBefore(_day(now.toUtc()))) dated = true;
      }
      if (next != null && !next.isBefore(from) && !next.isAfter(to)) {
        out.add(KitsuCalendarEpisode(media: t.media, episode: nextNumber, at: next, entry: t.entry));
        dated = true;
      }
      final airing = t.media.state == ReleaseState.releasing || t.media.state == ReleaseState.notYetReleased;
      if (!dated && airing && (t.entry?.followed ?? false)) undated.add(KitsuUndatedTitle(t.media, t.entry));
    }
    out.sort((a, b) => a.at.compareTo(b.at));
    return KitsuCalendarData(out, undated);
  }

  static DateTime _day(DateTime utc) => DateTime.utc(utc.year, utc.month, utc.day);

  /// "All anime": the airing titles with a date, the library's titles (and their entries) on top.
  @visibleForTesting
  static KitsuCalendarData merge(List<KitsuCalendarSeed> all, KitsuCalendarData? library) {
    final entries = <int, KitsuCalendarEntry?>{
      for (final e in library?.episodes ?? const <KitsuCalendarEpisode>[]) e.media.id: e.entry,
    };
    final fromLibrary = {for (final e in library?.episodes ?? const <KitsuCalendarEpisode>[]) e.media.id};
    final out = <KitsuCalendarEpisode>[...?library?.episodes];
    for (final t in all) {
      final next = t.nextRelease;
      if (next == null || fromLibrary.contains(t.media.id)) continue;
      out.add(KitsuCalendarEpisode(media: t.media, at: next, entry: entries[t.media.id]));
    }
    out.sort((a, b) => a.at.compareTo(b.at));
    return KitsuCalendarData(out, library?.undated ?? const []);
  }
}

/// A title as read from the library or the catalogue, before its episodes are placed.
@immutable
class KitsuCalendarSeed {
  final KitsuCalendarTitle media;
  final DateTime? nextRelease;
  final KitsuCalendarEntry? entry;
  const KitsuCalendarSeed(this.media, this.nextRelease, [this.entry]);
}

/// An episode number and its date (`releasedAt`), from the batch.
@immutable
class KitsuCalendarUnit {
  final int number;
  final DateTime? at;
  const KitsuCalendarUnit(this.number, this.at);
}
