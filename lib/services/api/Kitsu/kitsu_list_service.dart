import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/services/api/Kitsu/kitsu_catalog.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_disk_cache.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_http.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_library.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_media.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_viewer.dart';
import 'package:mywatchlist/user/Kitsu/kitsu_list_statuses.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/user/session_scoped_caches.dart';
import 'package:mywatchlist/user/user_kitsu_v2.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

/// Kitsu's own fields of one library row, as the list keeps them: what the shared card model
/// does not carry (the exact rating, the rewatch count, notes, private, volumes owned, the
/// reaction) and the library-entry id every write needs.
@immutable
class KitsuListEntry {
  final String entryId;
  final int mediaId;
  final String category;
  final ListEntryStatus status;
  final int progress;
  final int volumesOwned;

  /// `ratingTwenty`, 2 to 20; null when not rated.
  final int? ratingTwenty;
  final bool reconsuming;
  final int reconsumeCount;
  final bool private;
  final String? notes;
  final DateTime? startedAt;
  final DateTime? finishedAt;
  final DateTime? updatedAt;

  /// The user's reaction to the title (140 characters), null when none.
  final String? reaction;

  const KitsuListEntry({
    required this.entryId,
    required this.mediaId,
    required this.category,
    required this.status,
    this.progress = 0,
    this.volumesOwned = 0,
    this.ratingTwenty,
    this.reconsuming = false,
    this.reconsumeCount = 0,
    this.private = false,
    this.notes,
    this.startedAt,
    this.finishedAt,
    this.updatedAt,
    this.reaction,
  });

  bool get isAnime => category != 'manga';

  /// Parses a `libraryEntries` resource (its id and attributes); null when it has no status.
  static KitsuListEntry? fromResource(Map<String, dynamic> r,
      {required int mediaId, required String category, String? reaction}) {
    final a = kitsuAttrs(r);
    final status = listStatusOfKitsu(a['status']);
    if (status == null || r['id'] == null) return null;
    int n(Object? v) => v is num ? v.toInt() : 0;
    final rating = a['ratingTwenty'];
    final notes = a['notes'];
    return KitsuListEntry(
      entryId: '${r['id']}',
      mediaId: mediaId,
      category: category,
      status: status,
      progress: n(a['progress']),
      volumesOwned: n(a['volumesOwned']),
      ratingTwenty: rating is num && rating > 0 ? rating.toInt() : null,
      reconsuming: a['reconsuming'] == true,
      reconsumeCount: n(a['reconsumeCount']),
      private: a['private'] == true,
      notes: notes is String && notes.trim().isNotEmpty ? notes : null,
      startedAt: DateTime.tryParse('${a['startedAt'] ?? ''}'),
      finishedAt: DateTime.tryParse('${a['finishedAt'] ?? ''}'),
      updatedAt: DateTime.tryParse('${a['updatedAt'] ?? ''}'),
      reaction: reaction,
    );
  }
}

/// One parsed library row: the card model and Kitsu's own fields.
typedef KitsuListRow = ({ListEntryView view, KitsuListEntry detail});

/// The signed-in user's whole Kitsu library of one category, as the "My list" tab shows it.
///
/// A whole read asks `/library-entries` in pages of [pageSize] (Kitsu's largest for the
/// library) with only the fields a list row shows (sparse fieldsets, `include=anime|manga` and
/// the reaction), the pages after the first at once (the first gives the count). The status
/// tabs, the counts and the pages of the list are cut from it in memory.
///
/// Each list is saved on the device ([KitsuDiskCache], Kitsu's raw rows) in rows of at most
/// [chunkEntries] entries and [chunkBytes] bytes, behind a header row. A cold start shows the
/// saved list at once; when it is older than [keepFor] it is brought up to date in the
/// background ([revision] then moves) with a small delta: the entries changed since the newest
/// saved change (`filter[since]`), the counts per status (`meta.statusCounts`, they tell
/// removals) and, for the airing anime whose next episode date has passed, their next date.
/// The whole list is read again only on a pull to refresh, when the delta has more than one
/// page, when the counts do not match (entries removed elsewhere), or after [fullEvery].
class KitsuListService {
  KitsuListService({
    KitsuHttp? http,
    KitsuViewer? viewer,
    KitsuDiskCache? disk,
    ListStatusCache? statuses,
    String? Function()? owner,
    DateTime Function()? clock,
    String Function()? titleLang,
    this.keepFor = const Duration(minutes: 5),
    this.fullEvery = const Duration(hours: 24),
  })  : _http = http,
        _viewer = viewer,
        _disk = disk,
        _statuses = statuses,
        _owner = owner ?? (() => UserKitsuV2.instance.username),
        _clock = clock ?? DateTime.now,
        _titleLang = titleLang;

  static KitsuListService instance = KitsuListService();

  final KitsuHttp? _http;
  final KitsuViewer? _viewer;
  final KitsuDiskCache? _disk;
  final ListStatusCache? _statuses;
  final String? Function() _owner;
  final DateTime Function() _clock;
  final String Function()? _titleLang;

  /// How long a list read is shown as it is; an older one is brought up to date first.
  final Duration keepFor;

  /// Age of the last whole read after which a refresh reads the whole list again.
  final Duration fullEvery;

  KitsuHttp get http => _http ?? KitsuHttp.instance;
  KitsuViewer get _who => _viewer ?? KitsuViewer.instance;
  KitsuDiskCache get _store => _disk ?? KitsuDiskCache.instance;

  String? get owner => _owner();

  /// Library entries per request: the largest page Kitsu gives for the library.
  static const int pageSize = 500;

  /// At most this many entries per saved row.
  static const int chunkEntries = 300;

  /// At most this many bytes (UTF-8) per saved row: Android reads a row through a 2 MB window.
  static const int chunkBytes = 512 * 1024;

  /// Airing anime whose next date a delta reads again, at most (20 per request).
  static const int maxAiring = 60;

  /// Pages of a whole read asked at the same time.
  static const int _parallel = 4;

  /// Requests this service sent (tests, diagnostics); [fullReads] counts the whole reads.
  int requests = 0;
  int fullReads = 0;

  final Map<String, _Kept> _kept = {};
  final Map<String, Future<List<ListEntryView>>> _inFlight = {};
  final Map<String, Future<bool>> _refreshing = {};
  final Map<String, int> _chunksOf = {};
  final ValueNotifier<int> _revision = ValueNotifier(0);
  int _epoch = 0;
  bool _registered = false;
  static final Random _random = Random();

  /// Moves each time a list is replaced by what Kitsu answered in the background.
  ValueListenable<int> get revision => _revision;

  /// The key of the saved list of [who]'s [category] (its header row).
  static String diskKey(String who, String category) => 'list:${who.toLowerCase()}|$category';

  /// The row of part [index] of the saved list under [key].
  static String chunkKey(String key, int index) => '$key#$index';

  String get _lang =>
      _titleLang?.call() ?? KitsuCatalog.instance.account?.titleLang ?? Preferences.general.preferredTitle.name;

  void _register() {
    if (_registered) return;
    _registered = true;
    SessionScopedCaches.register(AccountType.kitsu, clear);
  }

  // Reads ---------------------------------------------------------------------------------

  /// Every entry of [category] (`anime` | `manga`), any status, last changed first. [force]
  /// (a pull to refresh) reads the whole list from Kitsu.
  Future<List<ListEntryView>> all(String category, {bool force = false}) {
    _register();
    final who = owner ?? '';
    final kept = _kept[category];
    final mine = kept != null && kept.owner == who;
    if (!force && mine && _clock().difference(kept.at) < keepFor) return Future.value(kept.views);
    if (!force && mine) {
      return _refresh(category, who).then((_) => _kept[category]?.views ?? kept.views);
    }
    final running = _inFlight[category];
    if (running != null) return running;
    final future = force ? _load(category, who) : _open(category, who);
    _inFlight[category] = future;
    future.whenComplete(() {
      if (identical(_inFlight[category], future)) _inFlight.remove(category);
    }).ignore();
    return future;
  }

  /// The rows of [category] as last loaded, without asking Kitsu; null before a load.
  List<ListEntryView>? keptEntries(String category) => _kept[category]?.views;

  /// Kitsu's fields of the row of [mediaId] in [category], once the list is loaded.
  KitsuListEntry? detailOf(String category, int mediaId) => _kept[category]?.details[mediaId];

  /// A cold start: the saved list at once (brought up to date in the background when older
  /// than [keepFor]), else the whole list from Kitsu.
  Future<List<ListEntryView>> _open(String category, String who) async {
    final epoch = _epoch;
    final saved = await _readSaved(category, who);
    if (saved == null || epoch != _epoch) return _load(category, who);
    final kept = await _keptOf(saved, who, at: saved.at);
    if (epoch != _epoch) return _load(category, who);
    _keep(category, kept);
    if (_clock().difference(saved.at) >= keepFor) {
      unawaited(_refresh(category, who, saved: saved).then((changed) {
        if (changed) _revision.value++;
      }, onError: (Object _) {}));
    }
    return kept.views;
  }

  Future<bool> _refresh(String category, String who, {_Saved? saved}) {
    final running = _refreshing[category];
    if (running != null) return running;
    final future = _runRefresh(category, who, saved);
    _refreshing[category] = future;
    future.whenComplete(() {
      if (identical(_refreshing[category], future)) _refreshing.remove(category);
    }).ignore();
    return future;
  }

  Future<bool> _runRefresh(String category, String who, _Saved? known) async {
    final epoch = _epoch;
    final diskEpoch = KitsuDiskCache.epoch;
    final saved = known ?? _kept[category]?.saved ?? await _readSaved(category, who);
    if (saved == null || _clock().difference(saved.fullAt) >= fullEvery) {
      await _load(category, who);
      return true;
    }
    final merged = await _delta(category, saved);
    if (epoch != _epoch) return false;
    if (merged == null) {
      await _load(category, who);
      return true;
    }
    final kept = await _keptOf(merged, who, at: merged.at);
    if (epoch != _epoch) return false;
    _keep(category, kept);
    _queue(() => _save(category, merged, since: diskEpoch));
    return true;
  }

  /// The parameters of a library read of [category] with the fields a row shows.
  Map<String, String> _rowParams(String userId, String category) {
    final kind = category == 'manga' ? 'manga' : 'anime';
    final isAnime = kind == 'anime';
    return {
      'filter[userId]': userId,
      'filter[kind]': kind,
      'include': '$kind,mediaReaction',
      'fields[libraryEntries]': 'status,progress,volumesOwned,ratingTwenty,reconsuming,reconsumeCount,'
          'private,notes,startedAt,finishedAt,progressedAt,updatedAt,$kind,mediaReaction',
      'fields[$kind]': 'canonicalTitle,titles,abbreviatedTitles,posterImage,averageRating,userCount,'
          'popularityRank,subtype,status,startDate,endDate,'
          '${isAnime ? 'episodeCount,episodeLength,nextRelease' : 'chapterCount,volumeCount'}',
      'fields[mediaReactions]': 'reaction',
      'page[limit]': '$pageSize',
    };
  }

  Future<Map<String, dynamic>> _get(Map<String, String> query, {String path = '/library-entries'}) {
    requests++;
    return http.getJson(path, query: query, auth: true);
  }

  /// The whole list of [category] from Kitsu, kept in memory and on the device.
  Future<List<ListEntryView>> _load(String category, String who) async {
    final epoch = _epoch;
    final diskEpoch = KitsuDiskCache.epoch;
    final userId = await _who.id();
    fullReads++;
    final base = _rowParams(userId, category);
    final first = await _get({...base, 'page[offset]': '0'});
    final rows = <int, Map<String, dynamic>>{};
    _collect(first, category, rows);
    final doc = KitsuDocument.from(first);
    final count = (doc.meta['count'] as num?)?.toInt();
    if (doc.hasNext) {
      // The count says how many pages follow: asked a few at a time.
      final pages = count == null ? 40 : ((count - 1) ~/ pageSize).clamp(0, 40);
      var offset = pageSize;
      var more = true;
      for (var p = 0; p < pages && more; p += _parallel) {
        final batch = [
          for (var i = 0; i < _parallel && p + i < pages; i++) offset + i * pageSize,
        ];
        final answers = await Future.wait([for (final o in batch) _get({...base, 'page[offset]': '$o'})]);
        for (final a in answers) {
          _collect(a, category, rows);
        }
        more = KitsuDocument.from(answers.last).hasNext;
        offset += batch.length * pageSize;
      }
    }
    final now = _clock();
    final saved = _Saved(
      owner: who,
      userId: userId,
      at: now,
      fullAt: now,
      counts: _statusCountsOf(first),
      rows: rows.values.toList(),
    );
    final kept = await _keptOf(saved, who, at: now);
    if (epoch == _epoch) {
      _keep(category, kept);
      _queue(() => _save(category, saved, since: diskEpoch));
    }
    return kept.views;
  }

  /// What changed since [saved], merged into it; null when the whole list must be read again
  /// (more than one page changed, entries removed elsewhere, a failed read).
  Future<_Saved?> _delta(String category, _Saved saved) async {
    final newest = saved.newest;
    if (newest == null) return null;
    final userId = saved.userId;
    final now = _clock().toUtc();
    final stale = [
      for (final r in saved.rows)
        if (_staleAiring(r, now)) _mediaIdOf(r),
    ];
    if (stale.length > maxAiring) stale.length = maxAiring;
    final Map<String, dynamic> changes;
    final Map<String, dynamic> counts;
    final List<Map<String, dynamic>> airing;
    try {
      final answers = await Future.wait([
        _get({..._rowParams(userId, category), 'filter[since]': newest.toUtc().toIso8601String()}),
        _get({
          'filter[userId]': userId,
          'filter[kind]': category == 'manga' ? 'manga' : 'anime',
          'fields[libraryEntries]': 'status',
          'page[limit]': '1',
        }),
        for (var i = 0; i < stale.length; i += 20)
          _get({
            'filter[id]': stale.skip(i).take(20).join(','),
            'fields[anime]': 'status,episodeCount,nextRelease',
            'page[limit]': '20',
          }, path: '/anime'),
      ]);
      changes = answers[0];
      counts = answers[1];
      airing = answers.sublist(2);
    } on KitsuSessionExpired {
      rethrow;
    } catch (_) {
      return null;
    }
    if (KitsuDocument.from(changes).hasNext) return null;
    final byMedia = {for (final r in saved.rows) _mediaIdOf(r): r};
    final fresh = <int, Map<String, dynamic>>{};
    _collect(changes, category, fresh);
    byMedia.addAll(fresh);
    for (final answer in airing) {
      for (final m in KitsuDocument.from(answer).data) {
        final id = int.tryParse('${m['id']}') ?? 0;
        final row = byMedia[id];
        if (row == null) continue;
        final media = Map<String, dynamic>.from(row['m'] as Map);
        media['attributes'] = {...kitsuAttrs(media), ...kitsuAttrs(m)};
        byMedia[id] = {...row, 'm': media};
      }
    }
    final merged = byMedia.values.toList();
    final expected = _statusCountsOf(counts);
    // Entries removed elsewhere do not show in the changes: the counts tell.
    if (expected == null) {
      final total = (KitsuDocument.from(counts).meta['count'] as num?)?.toInt();
      if (total != null && total != merged.length) return null;
    } else if (!mapEquals(expected, _countRows(merged))) {
      return null;
    }
    return _Saved(
      owner: saved.owner,
      userId: userId,
      at: _clock(),
      fullAt: saved.fullAt,
      counts: expected ?? saved.counts,
      rows: merged,
    );
  }

  /// An airing (or upcoming) anime whose saved next episode date has passed. Kitsu gives no
  /// date for many airing titles: those are not asked each time (a whole read brings one).
  static bool _staleAiring(Map<String, dynamic> row, DateTime now) {
    final media = row['m'];
    if (media is! Map || media['type'] != 'anime') return false;
    final a = media['attributes'];
    if (a is! Map || (a['status'] != 'current' && a['status'] != 'upcoming')) return false;
    final next = DateTime.tryParse('${a['nextRelease'] ?? ''}');
    return next != null && !next.isAfter(now);
  }

  /// `meta.statusCounts` of a library answer as Kitsu's words, null when it has none.
  static Map<String, int>? _statusCountsOf(Map<String, dynamic> json) {
    final counts = (json['meta'] as Map?)?['statusCounts'];
    if (counts is! Map) return null;
    int n(String key) => (counts[key] as num?)?.toInt() ?? 0;
    return {
      'current': n('current'),
      'planned': n('planned'),
      'completed': n('completed'),
      'on_hold': n('onHold') + n('on_hold'),
      'dropped': n('dropped'),
    };
  }

  static Map<String, int> _countRows(List<Map<String, dynamic>> rows) {
    final out = {for (final k in const ['current', 'planned', 'completed', 'on_hold', 'dropped']) k: 0};
    for (final r in rows) {
      final s = (r['e'] as Map?)?['attributes']?['status'];
      if (out.containsKey(s)) out[s as String] = out[s]! + 1;
    }
    return out;
  }

  /// Adds the rows of a library answer to [rows] (by media id), in the saved format: the entry
  /// (`e`: id and attributes), its media (`m`: id, type, attributes) and the reaction (`r`).
  static void _collect(Map<String, dynamic> json, String category, Map<int, Map<String, dynamic>> rows) {
    final doc = KitsuDocument.from(json);
    final relation = category == 'manga' ? 'manga' : 'anime';
    for (final r in doc.data) {
      final media = doc.related(r, relation);
      if (media == null) continue;
      final id = int.tryParse('${media['id']}') ?? 0;
      if (id == 0) continue;
      final reaction = doc.related(r, 'mediaReaction');
      final text = reaction == null ? null : kitsuAttrs(reaction)['reaction'];
      rows[id] = {
        'e': {'id': '${r['id']}', 'attributes': kitsuAttrs(r)},
        'm': {'id': '$id', 'type': relation, 'attributes': kitsuAttrs(media)},
        if (text is String && text.trim().isNotEmpty) 'r': text.trim(),
      };
    }
  }

  static int _mediaIdOf(Map<String, dynamic> row) => int.tryParse('${(row['m'] as Map?)?['id']}') ?? 0;

  /// [saved] parsed for the screens (off the UI isolate when long).
  Future<_Kept> _keptOf(_Saved saved, String who, {required DateTime at}) async {
    final job = (saved.rows, _lang);
    final rows = saved.rows.length > 200 ? await compute(_parseJob, job) : _parseJob(job);
    rows.sort((a, b) {
      final x = a.view.updatedAt, y = b.view.updatedAt;
      if (x == null || y == null) return x == null ? (y == null ? 0 : 1) : -1;
      return y.compareTo(x);
    });
    return _Kept(
      at: at,
      owner: who,
      saved: saved,
      views: List.unmodifiable([for (final r in rows) r.view]),
      details: {for (final r in rows) r.view.id: r.detail},
    );
  }

  static List<KitsuListRow> _parseJob((List<Map<String, dynamic>>, String) job) =>
      [for (final r in job.$1) if (parseRow(r, titleLang: job.$2) case final row?) row];

  static const KitsuDocument _noDoc = KitsuDocument([], {}, {}, false);

  /// One saved row as the card model and Kitsu's fields; null when it cannot be read.
  @visibleForTesting
  static KitsuListRow? parseRow(Map<String, dynamic> row, {required String titleLang}) {
    final e = row['e'], m = row['m'];
    if (e is! Map<String, dynamic> || m is! Map<String, dynamic>) return null;
    final isAnime = m['type'] != 'manga';
    final media = KitsuMedia.fromResource(m, _noDoc, titleLang: titleLang, isAnime: isAnime);
    if (media.id == 0) return null;
    final reaction = row['r'] is String ? row['r'] as String : null;
    final detail = KitsuListEntry.fromResource(e, mediaId: media.id, category: media.category, reaction: reaction);
    if (detail == null) return null;
    final a = kitsuAttrs(e);
    final ma = kitsuAttrs(m);
    String? day(DateTime? d) => d?.toIso8601String().substring(0, 10);
    final length = ma['episodeLength'];
    final next = DateTime.tryParse('${ma['nextRelease'] ?? ''}');
    final view = ListEntryView(
      id: media.id,
      category: media.category,
      title: media.title,
      otherTitles: media.otherTitles,
      imageUrl: media.posterUrl,
      largeImageUrl: media.largePosterUrl,
      mediaType: media.malMediaType,
      releaseState: media.releaseState,
      meanScore: media.meanScore,
      members: media.userCount,
      popularity: media.popularityRank,
      total: media.total,
      totalVolumes: media.totalVolumes,
      releaseStart: media.startDate,
      releaseEnd: media.endDate,
      nextAiringAt: next?.toUtc(),
      // Kitsu's own date only: no other schedule is read for a Kitsu row.
      ownSchedule: true,
      episodeSeconds: isAnime && length is num ? length.toInt() * 60 : 0,
      status: detail.status,
      score: KitsuLibrary.scoreOfTwenty(detail.ratingTwenty ?? 0),
      progress: detail.progress,
      repeating: detail.reconsuming,
      timesRewatched: detail.reconsumeCount,
      comments: detail.notes ?? '',
      updatedAt: DateTime.tryParse('${a['progressedAt'] ?? a['updatedAt'] ?? ''}'),
      listStartDate: day(detail.startedAt),
      listFinishDate: day(detail.finishedAt),
    );
    return (view: view, detail: detail);
  }

  void _keep(String category, _Kept kept) {
    _kept[category] = kept;
    // Every card corner follows the list, with no request of its own.
    KitsuListStatuses.putPage(kept.views, category: category, owner: owner, whole: true, cache: _statuses);
  }

  /// Entries per status of [entries].
  static Map<ListEntryStatus, int> countStatuses(List<ListEntryView> entries) {
    final counts = {for (final s in ListEntryStatus.values) s: 0};
    for (final e in entries) {
      final s = e.status;
      if (s != null) counts[s] = counts[s]! + 1;
    }
    return counts;
  }

  // Writes --------------------------------------------------------------------------------

  /// Keeps what was just written to the entry of [mediaId] in [category]: [attributes] are the
  /// library attributes now on Kitsu (what the write sent, or Kitsu's answer), [removed] drops
  /// the row. The screens, the card corners and the saved copy follow; the saved copy keeps its
  /// age, so the next delta reads the write back and changes nothing.
  void put(String category, int mediaId, {Map<String, Object?>? attributes, bool removed = false}) {
    final kept = _kept[category];
    if (kept == null) {
      if (removed) KitsuListStatuses.remove(mediaId, category, cache: _statuses);
      return;
    }
    final rows = {for (final r in kept.saved.rows) _mediaIdOf(r): r};
    final row = rows[mediaId];
    if (removed) {
      rows.remove(mediaId);
    } else if (row != null && attributes != null) {
      final e = Map<String, dynamic>.from(row['e'] as Map);
      // Kitsu's `updatedAt` stays the one of the last read: it is where the next delta starts,
      // and a change made elsewhere before this write must still be in it.
      e['attributes'] = {
        ...kitsuAttrs(e),
        for (final a in attributes.entries)
          if (a.key != 'updatedAt') a.key: a.value,
      };
      rows[mediaId] = {...row, 'e': e};
    } else {
      // A title not on the kept list: the next refresh brings it.
      return;
    }
    final saved = kept.saved.copyWith(rows: rows.values.toList());
    final parsed = removed ? null : parseRow(rows[mediaId]!, titleLang: _lang);
    final views = [
      for (final v in kept.views)
        if (v.id != mediaId)
          v
        else if (parsed != null)
          parsed.view,
    ];
    final details = {...kept.details}..remove(mediaId);
    if (parsed != null) details[mediaId] = parsed.detail;
    _kept[category] = _Kept(at: kept.at, owner: kept.owner, saved: saved, views: List.unmodifiable(views), details: details);
    if (parsed == null) {
      KitsuListStatuses.remove(mediaId, category, cache: _statuses);
    } else {
      KitsuListStatuses.put(mediaId,
          category: category,
          status: parsed.view.status,
          score: parsed.view.score,
          progress: parsed.view.progress,
          repeating: parsed.view.repeating,
          cache: _statuses);
    }
    final diskEpoch = KitsuDiskCache.epoch;
    _queue(() => _save(category, saved, since: diskEpoch));
  }

  // Device copy ---------------------------------------------------------------------------

  Future<void> _writes = Future.value();

  /// Completes when the background refreshes and the saved copies written so far are done
  /// (tests).
  @visibleForTesting
  Future<void> get settled async {
    while (_refreshing.isNotEmpty) {
      await Future.wait([for (final f in _refreshing.values) f.catchError((Object _) => false)]);
    }
    await _writes;
    await KitsuDiskCache.flush();
  }

  void _queue(Future<void> Function() write) {
    _writes = _writes.then((_) => write()).catchError((Object _) {});
  }

  /// The saved list of [who]'s [category], null when there is none or a part is missing.
  Future<_Saved?> _readSaved(String category, String who) async {
    if (who.isEmpty || !_store.available) return null;
    final key = diskKey(who, category);
    final head = await _store.readText(key);
    if (head == null) return null;
    try {
      final json = jsonDecode(head.payload);
      if (json is! Map || json['v'] != 1) return null;
      final chunks = json['chunks'];
      final id = json['id'];
      if (chunks is! int || chunks < 0 || id is! String) return null;
      if ('${json['owner']}'.toLowerCase() != who.toLowerCase()) return null;
      final parts = await Future.wait([for (var i = 0; i < chunks; i++) _store.readText(chunkKey(key, i))]);
      final texts = <String>[];
      for (final p in parts) {
        if (p == null) return null;
        texts.add(p.payload);
      }
      final size = texts.fold<int>(0, (n, t) => n + t.length);
      final job = (texts, id);
      final rows = size > KitsuDiskCache.isolateBytes ? await compute(_decodeChunks, job) : _decodeChunks(job);
      if (rows == null) return null;
      _chunksOf[key] = chunks;
      final counts = json['counts'];
      return _Saved(
        owner: '${json['owner']}',
        userId: '${json['userId']}',
        at: head.at,
        fullAt: DateTime.fromMillisecondsSinceEpoch((json['fullAt'] as num?)?.toInt() ?? 0),
        counts: counts is Map ? {for (final e in counts.entries) '${e.key}': (e.value as num).toInt()} : null,
        rows: rows,
      );
    } catch (_) {
      return null;
    }
  }

  /// Saves [saved]: the parts first (encoded off the UI isolate when long), then the header
  /// that names them (each write has its own id: a header never points to parts of another
  /// write), then the parts a longer list used are deleted.
  Future<void> _save(String category, _Saved saved, {required int since}) async {
    if (saved.owner.isEmpty || since != KitsuDiskCache.epoch || !_store.available) return;
    final key = diskKey(saved.owner, category);
    final id = '${saved.at.microsecondsSinceEpoch.toRadixString(36)}-${_random.nextInt(1 << 32).toRadixString(36)}';
    final job = (saved.rows, id, chunkEntries, chunkBytes);
    final parts = saved.rows.length > 200 ? await compute(encodeChunks, job) : encodeChunks(job);
    if (since != KitsuDiskCache.epoch) return;
    final before = _chunksOf[key] ?? 0;
    await _store.writeTexts(
      [
        for (var i = 0; i < parts.length; i++) (chunkKey(key, i), parts[i]),
        (
          key,
          jsonEncode({
            'v': 1,
            'id': id,
            'chunks': parts.length,
            'owner': saved.owner,
            'userId': saved.userId,
            'fullAt': saved.fullAt.millisecondsSinceEpoch,
            if (saved.counts != null) 'counts': saved.counts,
          })
        ),
      ],
      maxAge: KitsuDiskCache.keepOnDisk,
      at: saved.at,
      since: since,
    );
    if (since != KitsuDiskCache.epoch) return;
    _chunksOf[key] = parts.length;
    for (var i = parts.length; i < before; i++) {
      await _store.forget(chunkKey(key, i));
    }
  }

  /// Forgets the kept lists and drops the reads running (account switch, sign out; the saved
  /// copies go with every Kitsu row on sign out, see [KitsuDiskCache]).
  void clear() {
    _epoch++;
    _kept.clear();
    _inFlight.clear();
    _refreshing.clear();
  }
}

class _Kept {
  final DateTime at;
  final String owner;
  final _Saved saved;
  final List<ListEntryView> views;
  final Map<int, KitsuListEntry> details;

  const _Kept({required this.at, required this.owner, required this.saved, required this.views, required this.details});
}

/// One category's list as saved: Kitsu's raw rows, the counts per status, when it was last
/// brought up to date ([at]) and last read whole ([fullAt]).
class _Saved {
  final String owner;
  final String userId;
  final DateTime at;
  final DateTime fullAt;
  final Map<String, int>? counts;
  final List<Map<String, dynamic>> rows;

  const _Saved({
    required this.owner,
    required this.userId,
    required this.at,
    required this.fullAt,
    required this.counts,
    required this.rows,
  });

  _Saved copyWith({List<Map<String, dynamic>>? rows}) =>
      _Saved(owner: owner, userId: userId, at: at, fullAt: fullAt, counts: counts, rows: rows ?? this.rows);

  /// The newest `updatedAt` of the saved entries: a delta asks the changes since then.
  DateTime? get newest {
    DateTime? best;
    for (final r in rows) {
      final at = DateTime.tryParse('${(r['e'] as Map?)?['attributes']?['updatedAt'] ?? ''}');
      if (at != null && (best == null || at.isAfter(best))) best = at;
    }
    return best;
  }
}

/// [job]'s rows in parts of at most `maxEntries` entries and `maxBytes` bytes (UTF-8), each
/// `{"id": <write id>, "rows": [...]}`.
@visibleForTesting
List<String> encodeChunks((List<Map<String, dynamic>>, String, int, int) job) {
  final (rows, id, maxEntries, maxBytes) = job;
  final head = '{"id":${jsonEncode(id)},"rows":[';
  const tail = ']}';
  final overhead = utf8.encode(head).length + tail.length;
  final parts = <String>[];
  var current = <String>[];
  var bytes = overhead;
  void close() {
    if (current.isEmpty) return;
    parts.add('$head${current.join(',')}$tail');
    current = <String>[];
    bytes = overhead;
  }

  for (final r in rows) {
    final text = jsonEncode(r);
    final size = utf8.encode(text).length + 1;
    if (current.isNotEmpty && (current.length >= maxEntries || bytes + size > maxBytes)) close();
    current.add(text);
    bytes += size;
  }
  close();
  return parts;
}

/// The rows of the parts of one write ([job]: texts, write id); null when a part belongs to
/// another write or cannot be read.
List<Map<String, dynamic>>? _decodeChunks((List<String>, String) job) {
  final (texts, id) = job;
  final out = <Map<String, dynamic>>[];
  for (final t in texts) {
    final json = jsonDecode(t);
    if (json is! Map || json['id'] != id || json['rows'] is! List) return null;
    for (final r in json['rows'] as List) {
      if (r is Map<String, dynamic>) out.add(r);
    }
  }
  return out;
}
