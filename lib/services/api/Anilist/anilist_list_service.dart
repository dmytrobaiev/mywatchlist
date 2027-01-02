import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/services/api/Anilist/anilist_disk_cache.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_graphql.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_viewer.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_write.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_media.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_profile_service.dart';
import 'package:mywatchlist/services/notifications/notification_models.dart';
import 'package:mywatchlist/user/session_scoped_caches.dart';
import 'package:mywatchlist/user/user_anilist_v2.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:mywatchlist/widgets/user/sync/sync_entry.dart' show SyncDates;

/// MyAnimeList list status words of an AniList `MediaListStatus`.
ListEntryStatus? anilistStatus(String? value) => switch (value) {
      'CURRENT' || 'REPEATING' => ListEntryStatus.current,
      'COMPLETED' => ListEntryStatus.completed,
      'PAUSED' => ListEntryStatus.onHold,
      'DROPPED' => ListEntryStatus.dropped,
      'PLANNING' => ListEntryStatus.planned,
      _ => null,
    };

/// AniList `MediaListStatus` of [status].
String anilistStatusValue(ListEntryStatus status) => switch (status) {
      ListEntryStatus.current => 'CURRENT',
      ListEntryStatus.completed => 'COMPLETED',
      ListEntryStatus.onHold => 'PAUSED',
      ListEntryStatus.dropped => 'DROPPED',
      ListEntryStatus.planned => 'PLANNING',
    };

ReleaseState _release(String? status) => switch (status) {
      'RELEASING' => ReleaseState.releasing,
      'FINISHED' => ReleaseState.finished,
      'NOT_YET_RELEASED' => ReleaseState.notYetReleased,
      'HIATUS' => ReleaseState.onHiatus,
      _ => ReleaseState.unknown,
    };

/// The raw `format` as the list filters know it (the shared media type words).
String? anilistMediaType(String? format) => switch (format) {
      'TV' || 'TV_SHORT' => 'tv',
      'MOVIE' => 'movie',
      'SPECIAL' => 'special',
      'OVA' => 'ova',
      'ONA' => 'ona',
      'MUSIC' => 'music',
      'MANGA' => 'manga',
      'NOVEL' => 'light_novel',
      'ONE_SHOT' => 'one_shot',
      _ => format?.toLowerCase(),
    };

/// AniList's own list fields of one entry, beyond what the shared [ListEntryView] carries:
/// the exact score, Rewatching, notes, priority 0-5, private, hidden, custom lists, advanced
/// scores and the list dates. Kept by [AnilistListService] next to each row; the AniList
/// editor reads and writes these.
@immutable
class AnilistListEntry {
  /// The list entry id (DeleteMediaListEntry, UpdateMediaListEntries) and the media id.
  final int entryId;
  final int mediaId;

  /// `anime` or `manga`.
  final String category;

  /// Raw `MediaListStatus` (CURRENT, REPEATING, COMPLETED, PAUSED, DROPPED, PLANNING).
  final String? status;

  /// Score on AniList's raw 0-100 scale (0 = not scored), whatever the user's format.
  final int scoreRaw;
  final int progress;
  final int progressVolumes;
  final int repeat;

  /// AniList's priority, 0 (none) to 5.
  final int priority;
  final bool private;
  final bool hiddenFromStatusLists;
  final String notes;

  /// Names of the custom lists the entry is on.
  final List<String> customLists;

  /// Advanced score per category name (the user's own categories).
  final Map<String, double> advancedScores;
  final String? startedAt;
  final String? completedAt;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  /// Raw media `format` (TV, MOVIE, MANGA…), for the completed sections split by format.
  final String? format;

  const AnilistListEntry({
    required this.entryId,
    required this.mediaId,
    required this.category,
    this.status,
    this.scoreRaw = 0,
    this.progress = 0,
    this.progressVolumes = 0,
    this.repeat = 0,
    this.priority = 0,
    this.private = false,
    this.hiddenFromStatusLists = false,
    this.notes = '',
    this.customLists = const [],
    this.advancedScores = const {},
    this.startedAt,
    this.completedAt,
    this.createdAt,
    this.updatedAt,
    this.format,
  });

  bool get isAnime => category == 'anime';
  bool get isRepeating => status == 'REPEATING';

  /// Reads one `MediaList` of AniList (the list read or a write's answer). The raw score is
  /// `scoreRaw` (`score(format: POINT_100)`), else the 0-10 `score` times ten.
  static AnilistListEntry fromJson(Map<dynamic, dynamic> json,
      {required String category, int? mediaId, String? format}) {
    int toInt(Object? v) => v is num ? v.toInt() : 0;
    DateTime? time(Object? v) =>
        v is num && v > 0 ? DateTime.fromMillisecondsSinceEpoch(v.toInt() * 1000) : null;
    final raw = json['scoreRaw'];
    final score = json['score'];
    final media = json['media'];
    return AnilistListEntry(
      entryId: toInt(json['id']),
      mediaId: mediaId ??
          (json['mediaId'] is num
              ? toInt(json['mediaId'])
              : media is Map
                  ? toInt(media['id'])
                  : 0),
      category: category,
      status: json['status'] is String ? json['status'] as String : null,
      scoreRaw: raw is num
          ? raw.round().clamp(0, 100)
          : score is num
              ? (score * 10).round().clamp(0, 100)
              : 0,
      progress: toInt(json['progress']),
      progressVolumes: toInt(json['progressVolumes']),
      repeat: toInt(json['repeat']),
      priority: toInt(json['priority']).clamp(0, 5),
      private: json['private'] == true,
      hiddenFromStatusLists: json['hiddenFromStatusLists'] == true,
      notes: json['notes'] is String ? json['notes'] as String : '',
      customLists: customListsOf(json['customLists']),
      advancedScores: advancedScoresOf(json['advancedScores']),
      startedAt: SyncDates.fromFuzzy(json['startedAt']),
      completedAt: SyncDates.fromFuzzy(json['completedAt']),
      createdAt: time(json['createdAt']),
      updatedAt: time(json['updatedAt']),
      format: format ?? (media is Map && media['format'] is String ? media['format'] as String : null),
    );
  }

  /// The custom lists an entry is on: `customLists(asArray: true)` answers
  /// `[{name, enabled}]`, without `asArray` it is `{name: enabled}`.
  static List<String> customListsOf(Object? value) => [
        if (value is List)
          for (final e in value)
            if (e is Map && e['enabled'] == true && e['name'] is String) e['name'] as String,
        if (value is Map)
          for (final e in value.entries)
            if (e.value == true && e.key is String) e.key as String,
      ];

  static Map<String, double> advancedScoresOf(Object? value) => {
        if (value is Map)
          for (final e in value.entries)
            if (e.key is String && e.value is num) e.key as String: (e.value as num).toDouble(),
      };

  /// The entry after a write: the fields AniList answered, the media format kept.
  AnilistListEntry merge(Map<String, dynamic> saved) =>
      AnilistListEntry.fromJson(saved, category: category, mediaId: mediaId, format: format);
}

/// The list settings of the account for one category (`MediaListOptions`).
@immutable
class AnilistListOptions {
  final AnilistScoreFormat scoreFormat;

  /// Default row order of the account (`score`, `title`, `updatedAt`, `id`).
  final String? rowOrder;

  /// Section names in the user's order (status sections and custom lists).
  final List<String> sectionOrder;
  final bool splitCompletedSectionByFormat;
  final List<String> customLists;
  final List<String> advancedScoring;
  final bool advancedScoringEnabled;

  const AnilistListOptions({
    this.scoreFormat = AnilistScoreFormat.point10,
    this.rowOrder,
    this.sectionOrder = const [],
    this.splitCompletedSectionByFormat = false,
    this.customLists = const [],
    this.advancedScoring = const [],
    this.advancedScoringEnabled = false,
  });

  /// Advanced scores are shown: enabled, with categories, in a format that has them.
  bool get showsAdvanced =>
      advancedScoringEnabled && advancedScoring.isNotEmpty && scoreFormat.allowsAdvanced;

  /// Reads `mediaListOptions` for [isAnime] (`animeList` / `mangaList`).
  static AnilistListOptions fromJson(Object? json, {required bool isAnime}) {
    if (json is! Map) return const AnilistListOptions();
    final type = json[isAnime ? 'animeList' : 'mangaList'];
    List<String> names(Object? v) => [
          if (v is List)
            for (final s in v)
              if (s is String && s.trim().isNotEmpty) s,
        ];
    return AnilistListOptions(
      scoreFormat: AnilistScoreFormat.parse(json['scoreFormat']),
      rowOrder: json['rowOrder'] is String ? json['rowOrder'] as String : null,
      sectionOrder: type is Map ? names(type['sectionOrder']) : const [],
      splitCompletedSectionByFormat:
          type is Map && type['splitCompletedSectionByFormat'] == true,
      customLists: type is Map ? names(type['customLists']) : const [],
      advancedScoring: type is Map ? names(type['advancedScoring']) : const [],
      advancedScoringEnabled: type is Map && type['advancedScoringEnabled'] == true,
    );
  }
}

/// [detail]'s list fields on the shared row [view]: status (Rewatching = Watching with the
/// repeat badge), score on 0-10, progress, priority folded to three levels, dates.
ListEntryView anilistApplyDetail(ListEntryView view, AnilistListEntry detail) => ListEntryView(
      id: view.id,
      malId: view.malId,
      category: view.category,
      title: view.title,
      otherTitles: view.otherTitles,
      imageUrl: view.imageUrl,
      largeImageUrl: view.largeImageUrl,
      mediaType: view.mediaType,
      releaseState: view.releaseState,
      meanScore: view.meanScore,
      members: view.members,
      scoringUsers: view.scoringUsers,
      popularity: view.popularity,
      total: view.total,
      totalVolumes: view.totalVolumes,
      genres: view.genres,
      releaseStart: view.releaseStart,
      releaseEnd: view.releaseEnd,
      broadcast: view.broadcast,
      nextEpisode: view.nextEpisode,
      nextAiringAt: view.nextAiringAt,
      ownSchedule: view.ownSchedule,
      tags: view.tags,
      episodeSeconds: view.episodeSeconds,
      startSeason: view.startSeason,
      startSeasonYear: view.startSeasonYear,
      ageRating: view.ageRating,
      source: view.source,
      studios: view.studios,
      authors: view.authors,
      timesRewatched: detail.repeat,
      // Built anew rather than copied: a date or a status cleared on AniList is cleared here.
      status: anilistStatus(detail.status),
      score: (detail.scoreRaw / 10).round().clamp(0, 10),
      progress: detail.progress,
      progressVolumes: view.isAnime ? 0 : detail.progressVolumes,
      repeating: detail.isRepeating,
      priority: anilistPriorityLevel(detail.priority),
      listStartDate: detail.startedAt,
      listFinishDate: detail.completedAt,
      updatedAt: detail.updatedAt ?? view.updatedAt,
    );

/// AniList's priority 0-5 as the shared low / medium / high.
int anilistPriorityLevel(int priority) => priority >= 4
    ? 2
    : priority >= 2
        ? 1
        : 0;

/// One row of an AniList list: the shared view and AniList's own fields.
typedef AnilistRow = ({ListEntryView view, AnilistListEntry detail});

/// The list entries of one AniList answer, as the shared list widgets draw them.
/// [titleLang] is a `TitleLang` name.
@visibleForTesting
List<ListEntryView> parseAnilistEntries(List<dynamic> entries,
        {required String category, required String titleLang}) =>
    [for (final r in parseAnilistRows(entries, category: category, titleLang: titleLang)) r.view];

/// The rows of one AniList answer: shared view and AniList fields.
List<AnilistRow> parseAnilistRows(List<dynamic> entries,
    {required String category, required String titleLang}) {
  final isAnime = category == 'anime';
  String? text(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;
  int toInt(Object? v) => v is num ? v.toInt() : 0;
  final out = <AnilistRow>[];
  for (final item in entries) {
    if (item is! Map) continue;
    final mediaRaw = item['media'];
    if (mediaRaw is! Map<String, dynamic> || mediaRaw['id'] is! num) continue;
    final media = AnilistMedia.fromJson(mediaRaw, titleLang: titleLang);
    final titles = mediaRaw['title'];
    final synonyms = mediaRaw['synonyms'];
    final cover = mediaRaw['coverImage'];
    final nextAt = media.nextAiringAt;
    // AniList gives the next airing moment: the weekly slot in Japan time follows from it.
    BroadcastSlot? slot;
    if (isAnime && nextAt != null) {
      final jst = nextAt.add(const Duration(hours: 9));
      slot = BroadcastSlot(jst.weekday, jst.hour * 60 + jst.minute);
    }
    final all = <String>[
      if (titles is Map)
        for (final k in ['romaji', 'english', 'native'])
          if (text(titles[k]) != null) text(titles[k])!,
      if (synonyms is List)
        for (final s in synonyms)
          if (text(s) != null) text(s)!,
    ];
    final detail = AnilistListEntry.fromJson(item,
        category: category, mediaId: media.id, format: media.format);
    final base = ListEntryView(
      id: media.id,
      malId: media.malId,
      category: category,
      title: media.title,
      otherTitles: [
        for (final t in all.toSet())
          if (t != media.title) t,
      ],
      imageUrl: media.coverUrl,
      largeImageUrl: cover is Map ? text(cover['extraLarge']) ?? media.coverUrl : media.coverUrl,
      mediaType: anilistMediaType(media.format),
      releaseState: _release(media.status),
      meanScore: media.score,
      members: media.popularity,
      total: isAnime ? (media.episodes ?? 0) : (media.chapters ?? 0),
      totalVolumes: isAnime ? 0 : toInt(mediaRaw['volumes']),
      genres: media.genres,
      releaseStart: SyncDates.fromFuzzy(mediaRaw['startDate']),
      releaseEnd: SyncDates.fromFuzzy(mediaRaw['endDate']),
      broadcast: slot,
      nextEpisode: isAnime ? media.nextEpisode : null,
      nextAiringAt: isAnime ? nextAt : null,
      // AniList's own `nextAiringEpisode` gives the airing line and the countdown: the cards
      // never ask the shared schedule (LiveChart) for an AniList row.
      ownSchedule: true,
      // AniList's `duration` is minutes per episode: the list header's "time left".
      episodeSeconds: isAnime ? toInt(mediaRaw['duration']) * 60 : 0,
      startSeason: text(mediaRaw['season'])?.toLowerCase(),
      startSeasonYear: media.seasonYear,
      source: text(mediaRaw['source'])?.toLowerCase(),
    );
    out.add((view: anilistApplyDetail(base, detail), detail: detail));
  }
  return out;
}

/// The signed-in user's AniList lists. One request (in chunks) brings a whole category;
/// the status tabs, counts and pages are cut from it in memory and it is kept for a minute,
/// so switching tabs does not hit AniList again.
///
/// Each list is also kept on the device ([AnilistDiskCache], AniList's raw entries with the
/// time they were read), per user and category. A cold start shows the saved list at once and,
/// when it is older than [keepFor], brings it up to date in the background with one small
/// request ([revision] then moves): the entries changed since the newest saved change
/// (`Page.mediaList` sorted `UPDATED_TIME_DESC`, read until an older entry), the airing titles'
/// media (their next episode moves without any list change), the list settings and the entry
/// count. The whole list is read again instead when it is older than [fullEvery], when more
/// than one page changed, or when the count says entries were removed (a delta cannot list
/// removals). A pull to refresh ([all] with `force`) always reads the whole list.
class AnilistListService {
  AnilistListService({
    AnilistGraphql? client,
    String? Function()? owner,
    DateTime Function()? clock,
    String Function()? titleLang,
    Future<String> Function()? accountTitleLang,
    AnilistDiskCache? disk,
    AnilistViewer? viewer,
    this.keepFor = const Duration(minutes: 1),
    this.fullEvery = const Duration(hours: 24),
  })  : _client = client,
        _owner = owner ?? (() => UserAnilistV2.instance.username),
        _clock = clock ?? DateTime.now,
        _titleLang = titleLang,
        _disk = disk,
        _ownViewer = viewer ?? (client == null ? null : AnilistViewer(client: client, owner: () => null)),
        _accountTitleLang =
            accountTitleLang ?? (() => AnilistProfileService.instance.accountTitleLang());

  static AnilistListService instance = AnilistListService();

  final AnilistGraphql? _client;
  final String? Function() _owner;
  final DateTime Function() _clock;
  final AnilistDiskCache? _disk;

  /// The shared `Viewer` read ([AnilistViewer.instance] unless a client is given).
  final AnilistViewer? _ownViewer;
  AnilistViewer get _viewer => _ownViewer ?? AnilistViewer.instance;

  /// Fixed title language (tests); when null the account's own AniList title language is used.
  final String Function()? _titleLang;
  final Future<String> Function() _accountTitleLang;
  final Duration keepFor;

  /// Age of the last whole read after which a refresh reads the whole list again (entries
  /// removed on another device then leave the saved copy).
  final Duration fullEvery;

  final Map<String, _KeptList> _kept = {};
  final Map<String, Future<List<ListEntryView>>> _inFlight = {};
  final Map<String, Future<bool>> _refreshing = {};
  final Set<String> _dirty = {};
  final ValueNotifier<int> _revision = ValueNotifier(0);
  int _epoch = 0;

  /// Requests this service sent.
  @visibleForTesting
  int requests = 0;

  AnilistGraphql get _gql => _client ?? AnilistGraphql.instance;
  AnilistDiskCache get _store => _disk ?? AnilistDiskCache.instance;

  String? get owner => _owner();

  /// Moves each time a list is replaced by what AniList answered in the background (a saved
  /// list brought up to date): the list screens read it again from memory.
  ValueListenable<int> get revision => _revision;

  static const int _perChunk = 500;

  /// Entries asked by a background refresh: more changes than this read the whole list.
  static const int _deltaPage = 50;

  /// Airing titles of the saved list whose media a refresh reads again (above: whole read).
  static const int _maxAiring = 150;

  static const String _optionFields =
      'advancedScoring advancedScoringEnabled customLists sectionOrder '
      'splitCompletedSectionByFormat';

  static const String _listOptions = 'mediaListOptions { scoreFormat rowOrder '
      'animeList { $_optionFields } mangaList { $_optionFields } }';

  /// The account's list settings, asked with the first chunk only.
  static const String _userFields = 'user { $_listOptions }';

  /// The media fields of a list row: the shared ones but the banner (no list row shows it),
  /// plus what the rows, filters and the time line use.
  static final String _mediaFields = '${AnilistMedia.fields.replaceFirst('bannerImage', '')} '
      'volumes synonyms duration season source startDate { year month day } '
      'endDate { year month day }';

  static final String _entryFields = '''
    id status progress progressVolumes repeat priority private notes hiddenFromStatusLists
    updatedAt createdAt
    scoreRaw: score(format: POINT_100)
    score(format: POINT_10_DECIMAL)
    customLists(asArray: true) advancedScores
    startedAt { year month day }
    completedAt { year month day }
    media { $_mediaFields }
  ''';

  /// The key of the saved list of [who]'s [category]: its header row (owner, last whole
  /// read, entry count, list settings, number of parts); the entries are in [chunkKey] rows.
  static String diskKey(String who, String category) => 'list:${who.toLowerCase()}|$category';

  /// The row of part [index] of the saved list under [key] ([diskKey]).
  static String chunkKey(String key, int index) => '$key#$index';

  /// At most this many entries per saved row.
  static const int chunkEntries = 300;

  /// At most this many bytes (UTF-8) per saved row: Android reads a row through a 2 MB
  /// window, a bigger one cannot be read back at all.
  static const int chunkBytes = 512 * 1024;

  /// The number of parts of each saved list as last read or written ([diskKey] → count),
  /// so a shorter list deletes the parts it no longer uses.
  final Map<String, int> _chunksOf = {};

  static final Random _random = Random();

  /// Every entry of [category] (`anime` | `manga`), any status.
  Future<List<ListEntryView>> all(String category, {bool force = false}) {
    final who = owner ?? '';
    final kept = _kept[category];
    final mine = kept != null && kept.owner == who;
    if (!force && mine && _clock().difference(kept.at) < keepFor) {
      return Future.value(kept.entries);
    }
    if (!force && mine) {
      // Kept but old: brought up to date (one small request when the saved copy allows it).
      // Offline, the kept list is still shown.
      return _refresh(category, who).then(
        (_) => _kept[category]?.entries ?? kept.entries,
        onError: (Object e, StackTrace stack) {
          if (e is AnilistSessionExpired) Error.throwWithStackTrace(e, stack);
          return kept.entries;
        },
      );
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

  /// The rows of [category] as last loaded, without asking AniList; null before a load.
  List<ListEntryView>? keptEntries(String category) => _kept[category]?.entries;

  /// AniList's own fields of the row [mediaId] of [category], once the list is loaded.
  AnilistListEntry? detailOf(String category, int mediaId) =>
      _kept[category]?.details[mediaId];

  /// The account's list settings for [category] (score format, sections, custom lists,
  /// advanced scoring), once the list is loaded.
  AnilistListOptions? optionsOf(String category) => _kept[category]?.options;

  /// A cold start: the saved list at once (brought up to date in the background when older
  /// than [keepFor]), else the whole list from AniList.
  Future<List<ListEntryView>> _open(String category, String who) async {
    _ensureRegistered();
    final epoch = _epoch;
    // The account's name not known yet (not saved on the device at sign in): the shared
    // Viewer read gives it, a small request where the whole list would be several.
    final name = who.isNotEmpty ? who : await _viewerName();
    final saved = await _readSaved(category, name, migrate: true);
    if (saved == null || epoch != _epoch) return _load(category, who);
    final kept = await _keptOf(saved, category, who, at: saved.at);
    if (epoch != _epoch) return _load(category, who);
    _kept[category] = kept;
    if (_dirty.remove(category)) {
      // Forgotten after an edit made elsewhere: the caller waits for the change.
      await _refresh(category, who, saved: saved);
      return _kept[category]?.entries ?? kept.entries;
    }
    if (_clock().difference(saved.at) >= keepFor) {
      unawaited(_refresh(category, who, saved: saved).then((changed) {
        if (changed) _revision.value++;
      }, onError: (Object _) {}));
    }
    return kept.entries;
  }

  /// Brings the list of [category] up to date (shared by concurrent callers); true when the
  /// kept list was replaced.
  Future<bool> _refresh(String category, String who, {_SavedList? saved}) {
    final running = _refreshing[category];
    if (running != null) return running;
    final future = _runRefresh(category, who, saved);
    _refreshing[category] = future;
    future.whenComplete(() {
      if (identical(_refreshing[category], future)) _refreshing.remove(category);
    }).ignore();
    return future;
  }

  Future<bool> _runRefresh(String category, String who, _SavedList? known) async {
    final epoch = _epoch;
    final diskEpoch = AnilistDiskCache.epoch;
    final saved = known ?? await _readSaved(category, who, migrate: true);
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
    final now = _clock();
    final kept = await _keptOf(merged, category, who, at: now);
    if (epoch != _epoch) return false;
    _kept[category] = kept;
    _queue(() => _save(category, merged, at: now, since: diskEpoch));
    return true;
  }

  /// What changed since [saved] in one request, merged into it; null when the whole list
  /// must be read again (too many changes, entries removed, a failed read).
  Future<_SavedList?> _delta(String category, _SavedList saved) async {
    final isAnime = category != 'manga';
    final airing = [
      for (final e in saved.entries)
        if (_airing(e)) _mediaIdOf(e),
    ];
    if (airing.length > _maxAiring) return null;
    final name = saved.owner;
    final parts = <String, String>{
      'changed': 'Page(page: 1, perPage: $_deltaPage) { pageInfo { hasNextPage } '
          'mediaList(userName: \$name, type: \$type, sort: UPDATED_TIME_DESC) { $_entryFields } }',
      'user': 'User(name: \$name) { $_listOptions '
          'statistics { ${isAnime ? 'anime' : 'manga'} { count } } }',
      for (var i = 0; i * 50 < airing.length; i++)
        'airing$i': 'Page(perPage: 50) { media(id_in: '
            '[${airing.skip(i * 50).take(50).join(',')}]) { $_mediaFields } }',
    };
    final AnilistBatch batch;
    try {
      requests++;
      batch = await _gql.batch(parts, variables: {
        'name': GqlVar('String', name),
        'type': GqlVar('MediaType', isAnime ? 'ANIME' : 'MANGA'),
      }, auth: true);
    } on AnilistSessionExpired {
      rethrow;
    } catch (_) {
      return null;
    }
    final page = batch['changed'];
    final user = batch['user'];
    if (page == null || user == null) return null;
    final changed = [
      for (final e in (page['mediaList'] as List? ?? const []))
        if (e is Map<String, dynamic> && e['media'] is Map) e,
    ];
    final newest = saved.newest;
    final fresh = [
      for (final e in changed)
        if (_updatedOf(e) >= newest) e,
    ];
    // Every entry of the page is newer: more may be on the next pages.
    if (fresh.length == changed.length && (page['pageInfo'] as Map?)?['hasNextPage'] == true) {
      return null;
    }
    final byMedia = <int, Map<String, dynamic>>{
      for (final e in saved.entries) _mediaIdOf(e): e,
    };
    final added = fresh.where((e) => !byMedia.containsKey(_mediaIdOf(e))).length;
    for (final e in fresh) {
      byMedia[_mediaIdOf(e)] = e;
    }
    // A title's next episode moves without any change of the list entry.
    for (final alias in parts.keys.where((k) => k.startsWith('airing'))) {
      for (final m in (batch[alias]?['media'] as List? ?? const [])) {
        if (m is! Map<String, dynamic> || m['id'] is! num) continue;
        final id = (m['id'] as num).toInt();
        final entry = byMedia[id];
        if (entry != null) byMedia[id] = {...entry, 'media': m};
      }
    }
    final stats = (user['statistics'] as Map?)?[isAnime ? 'anime' : 'manga'];
    final count = stats is Map && stats['count'] is num ? (stats['count'] as num).toInt() : null;
    // Entries removed elsewhere do not show in the changes: the count tells.
    // Without a count (AniList did not give it) the removals wait for the next whole read.
    if (count != null && saved.count != null && count - saved.count! != added) return null;
    return _SavedList(
      owner: saved.owner,
      at: _clock(),
      fullAt: saved.fullAt,
      count: count ?? saved.count,
      options: user['mediaListOptions'] ?? saved.options,
      entries: byMedia.values.toList(),
    );
  }

  static bool _airing(Map<String, dynamic> entry) {
    final media = entry['media'];
    final status = media is Map ? media['status'] : null;
    return status == 'RELEASING' || status == 'NOT_YET_RELEASED' || status == 'HIATUS';
  }

  static int _mediaIdOf(Map<String, dynamic> entry) {
    final media = entry['media'];
    final id = media is Map ? media['id'] : entry['mediaId'];
    return id is num ? id.toInt() : 0;
  }

  static int _updatedOf(Map<String, dynamic> entry) {
    final v = entry['updatedAt'];
    return v is num ? v.toInt() : 0;
  }

  /// The whole list of [category] from AniList, kept in memory and on the device.
  Future<List<ListEntryView>> _load(String category, String who) async {
    _ensureRegistered();
    final epoch = _epoch;
    final diskEpoch = AnilistDiskCache.epoch;
    final name = who.isNotEmpty ? who : await _viewerName();
    final isAnime = category != 'manga';
    final byMedia = <int, Map<String, dynamic>>{};
    Object? options;
    int? count;
    var chunk = 1;
    while (true) {
      requests++;
      // The first chunk also asks the entry count (the check of the next refreshes), apart:
      // a count AniList does not give never fails the list.
      final batch = await _gql.batch({
        'MediaListCollection': 'MediaListCollection(userName: \$name, type: \$type, '
            'chunk: \$chunk, perChunk: \$perChunk, forceSingleCompletedList: true) { '
            'hasNextChunk ${chunk == 1 ? _userFields : ''} lists { entries { $_entryFields } } }',
        if (chunk == 1)
          'stats': 'User(name: \$name) { statistics { ${isAnime ? 'anime' : 'manga'} { count } } }',
      }, variables: {
        'name': GqlVar('String', name),
        'type': GqlVar('MediaType', isAnime ? 'ANIME' : 'MANGA'),
        'chunk': GqlVar('Int', chunk),
        'perChunk': const GqlVar('Int', _perChunk),
      }, auth: true);
      final collection = batch.require('MediaListCollection');
      final user = collection['user'];
      if (user is Map && user['mediaListOptions'] != null) options = user['mediaListOptions'];
      final stats = batch['stats']?['statistics'];
      final block = stats is Map ? stats[isAnime ? 'anime' : 'manga'] : null;
      final total = block is Map ? block['count'] : null;
      if (total is num) count = total.toInt();
      for (final list in (collection['lists'] as List? ?? const [])) {
        if (list is! Map || list['entries'] is! List) continue;
        // A custom list repeats entries of the main ones: keyed by media, the last wins.
        for (final e in list['entries'] as List) {
          if (e is Map<String, dynamic> && e['media'] is Map && (e['media'] as Map)['id'] is num) {
            byMedia[_mediaIdOf(e)] = e;
          }
        }
      }
      if (collection['hasNextChunk'] != true || chunk >= 40) break;
      chunk++;
    }
    final now = _clock();
    final saved = _SavedList(
      owner: name,
      at: now,
      fullAt: now,
      count: count,
      options: options,
      entries: byMedia.values.toList(),
    );
    final kept = await _keptOf(saved, category, who, at: now);
    if (epoch == _epoch) {
      _kept[category] = kept;
      _dirty.remove(category);
      _queue(() => _save(category, saved, at: now, since: diskEpoch));
    }
    return kept.entries;
  }

  /// [saved] parsed for the screens (off the UI isolate when long), in the title language
  /// of the account.
  Future<_KeptList> _keptOf(_SavedList saved, String category, String who,
      {required DateTime at}) async {
    final fixed = _titleLang;
    final titleLang = fixed != null ? fixed() : await _accountTitleLang();
    final job = (saved.entries, category, titleLang);
    final rows = saved.entries.length > 200 ? await compute(_parseJob, job) : _parseJob(job);
    return _KeptList(
      at: at,
      owner: who,
      entries: List.unmodifiable([for (final r in rows) r.view]),
      details: {for (final r in rows) r.view.id: r.detail},
      options: AnilistListOptions.fromJson(saved.options, isAnime: category != 'manga'),
    );
  }

  static List<AnilistRow> _parseJob((List<Map<String, dynamic>>, String, String) job) =>
      parseAnilistRows(job.$1, category: job.$2, titleLang: job.$3);

  /// The saved list of [who]'s [category], null when there is none or it cannot be read
  /// whole (a part missing or of another write: the whole list is then read again).
  /// [migrate]: a list saved in the old single row is saved again in parts.
  Future<_SavedList?> _readSaved(String category, String who, {bool migrate = false}) async {
    final read = await _readSavedRows(category, who);
    if (read == null) return null;
    if (read.legacy && migrate) {
      final since = AnilistDiskCache.epoch;
      // Read again in the queue: a write queued before this one is not lost.
      _queue(() async {
        final again = await _readSavedRows(category, who);
        if (again != null && again.legacy) {
          await _save(category, again.saved, at: again.saved.at, since: since);
        }
      });
    }
    return read.saved;
  }

  Future<({_SavedList saved, bool legacy})?> _readSavedRows(String category, String who) async {
    if (who.isEmpty) return null;
    final key = diskKey(who, category);
    final head = await _store.readText(key);
    if (head == null) return null;
    try {
      final text = head.payload;
      final json =
          text.length > AnilistDiskCache.isolateBytes ? await compute(_decodeJson, text) : jsonDecode(text);
      if (json is! Map) return null;
      final _SavedList? saved;
      var legacy = false;
      if (json['v'] == 1) {
        // The old format: the whole list in this one row.
        saved = _SavedList.fromJson(json, at: head.at);
        legacy = true;
        _chunksOf[key] = 0;
      } else {
        final chunks = json['chunks'];
        final id = json['id'];
        if (json['v'] != 2 || chunks is! int || chunks < 0 || id is! String) return null;
        final parts = await Future.wait([
          for (var i = 0; i < chunks; i++) _store.readText(chunkKey(key, i)),
        ]);
        final texts = <String>[];
        for (final p in parts) {
          if (p == null) return null;
          texts.add(p.payload);
        }
        final size = texts.fold<int>(0, (n, t) => n + t.length);
        final job = (texts, id);
        final entries = size > AnilistDiskCache.isolateBytes ? await compute(_decodeChunks, job) : _decodeChunks(job);
        if (entries == null) return null;
        _chunksOf[key] = chunks;
        saved = _SavedList.fromHeader(json, at: head.at, entries: entries);
      }
      if (saved == null || saved.owner.toLowerCase() != who.toLowerCase()) return null;
      return (saved: saved, legacy: legacy);
    } catch (_) {
      return null;
    }
  }

  /// Saves [saved] in parts of at most [chunkEntries] entries and [chunkBytes] bytes, encoded
  /// off the UI isolate: the parts first, then the header that names them (a header never
  /// points to parts of an older write: each write has its own id), then the parts a longer
  /// list used are deleted.
  Future<void> _save(String category, _SavedList saved, {required DateTime at, required int since}) async {
    if (saved.owner.isEmpty || since != AnilistDiskCache.epoch || !_store.available) return;
    final key = diskKey(saved.owner, category);
    final id = '${at.microsecondsSinceEpoch.toRadixString(36)}-${_random.nextInt(1 << 32).toRadixString(36)}';
    final job = (saved.entries, id, chunkEntries, chunkBytes);
    final parts = saved.entries.length > 200 ? await compute(_encodeChunks, job) : _encodeChunks(job);
    if (since != AnilistDiskCache.epoch) return;
    final before = _chunksOf[key] ?? await _savedChunkCount(key);
    await _store.writeTexts(
      [
        for (var i = 0; i < parts.length; i++) (chunkKey(key, i), parts[i]),
        (key, jsonEncode(saved.headerJson(chunks: parts.length, id: id))),
      ],
      maxAge: keepFor,
      at: at,
      since: since,
    );
    if (since != AnilistDiskCache.epoch) return;
    _chunksOf[key] = parts.length;
    for (var i = parts.length; i < before; i++) {
      await _store.forget(chunkKey(key, i));
    }
  }

  /// The number of parts the header under [key] names (0: none, or the old single row).
  Future<int> _savedChunkCount(String key) async {
    final head = await _store.readText(key);
    // The old single row is large and has no parts: not decoded for that.
    if (head == null || head.payload.length > AnilistDiskCache.isolateBytes) return 0;
    try {
      final json = jsonDecode(head.payload);
      final chunks = json is Map ? json['chunks'] : null;
      return chunks is int ? chunks : 0;
    } catch (_) {
      return 0;
    }
  }

  Future<String> _viewerName() async {
    final viewer = _viewer;
    final fresh = viewer.current() == null;
    final name = (await viewer.get(maxAge: null)).name;
    if (fresh) requests++;
    if (name.isEmpty) throw const AnilistSessionExpired();
    return name;
  }

  /// Keeps [entry] (saved just now) in the kept list of its category, so the other tabs
  /// see it without another request; [detail] replaces its AniList fields when given. The
  /// saved copy on the device follows ([raw]: the entry as AniList answered the write).
  void put(ListEntryView entry, {bool removed = false, AnilistListEntry? detail}) {
    final kept = _kept[entry.category];
    if (kept == null) return;
    final next = [
      for (final e in kept.entries)
        if (e.id != entry.id) e else if (!removed) entry,
    ];
    if (!removed && !next.any((e) => e.id == entry.id)) next.insert(0, entry);
    final details = {...kept.details};
    if (removed) {
      details.remove(entry.id);
    } else if (detail != null) {
      details[entry.id] = detail;
    }
    _kept[entry.category] = _KeptList(
      at: kept.at,
      owner: kept.owner,
      entries: List.unmodifiable(next),
      details: details,
      options: kept.options,
    );
    _queue(() => _patchSaved(entry, removed: removed, detail: detail));
  }

  /// The writes of the saved copies, one after the other: a patch reads what the read before
  /// it wrote.
  Future<void> _writes = Future.value();

  /// Completes when the saved copies written so far are on the device (tests).
  @visibleForTesting
  Future<void> get settled async {
    await _writes;
    await AnilistDiskCache.flush();
  }

  void _queue(Future<void> Function() write) {
    _writes = _writes.then((_) => write()).catchError((Object _) {});
  }

  /// The saved copy of [entry]'s list with the write applied: the entry's list fields as the
  /// app now holds them (its media kept), or the entry dropped. The saved copy keeps its age
  /// and its newest change: the next refresh reads the write back and changes nothing.
  Future<void> _patchSaved(ListEntryView entry,
      {required bool removed, AnilistListEntry? detail}) async {
    final known = owner ?? '';
    final who = known.isNotEmpty ? known : (_viewer.current()?.name ?? '');
    final diskEpoch = AnilistDiskCache.epoch;
    final saved = await _readSaved(entry.category, who);
    if (saved == null) return;
    final entries = <Map<String, dynamic>>[];
    var found = false;
    for (final e in saved.entries) {
      if (_mediaIdOf(e) != entry.id) {
        entries.add(e);
        continue;
      }
      found = true;
      if (!removed) entries.add(_withWrite(e, entry, detail));
    }
    // A new entry: its media is not known here. The saved copy stays as it is: the next
    // refresh reads the entry (newer than the newest saved change) and counts it.
    if (!removed && !found) return;
    var count = saved.count;
    if (removed && found && count != null) count--;
    await _save(
      entry.category,
      _SavedList(
        owner: saved.owner,
        at: saved.at,
        fullAt: saved.fullAt,
        count: count,
        options: saved.options,
        entries: entries,
      ),
      at: saved.at,
      since: diskEpoch,
    );
  }

  /// [raw] with the write: [d] (AniList's answer to it) when given, else the shared row's
  /// list fields (a quick +1, a status change), the AniList-only fields kept.
  static Map<String, dynamic> _withWrite(
      Map<String, dynamic> raw, ListEntryView entry, AnilistListEntry? d) {
    Map<String, int>? fuzzy(String? date) {
      if (date == null || date.isEmpty) return null;
      final p = date.split('-').map(int.tryParse).toList();
      return {
        if (p.isNotEmpty && p[0] != null) 'year': p[0]!,
        if (p.length > 1 && p[1] != null) 'month': p[1]!,
        if (p.length > 2 && p[2] != null) 'day': p[2]!,
      };
    }

    if (d != null) {
      return {
        ...raw,
        'status': d.status,
        'progress': d.progress,
        'progressVolumes': d.progressVolumes,
        'repeat': d.repeat,
        'scoreRaw': d.scoreRaw,
        'score': d.scoreRaw / 10,
        'priority': d.priority,
        'private': d.private,
        'notes': d.notes,
        'hiddenFromStatusLists': d.hiddenFromStatusLists,
        'customLists': [for (final n in d.customLists) {'name': n, 'enabled': true}],
        'advancedScores': d.advancedScores,
        'startedAt': fuzzy(d.startedAt),
        'completedAt': fuzzy(d.completedAt),
      };
    }
    final status = entry.status;
    final oldRaw = raw['scoreRaw'];
    // The exact score stays while the row's 0-10 score is still its rounding.
    final scoreRaw = oldRaw is num && (oldRaw / 10).round() == entry.score ? oldRaw.toInt() : entry.score * 10;
    return {
      ...raw,
      'status': status == null
          ? null
          : entry.repeating && status == ListEntryStatus.current
              ? 'REPEATING'
              : anilistStatusValue(status),
      'progress': entry.progress,
      'progressVolumes': entry.progressVolumes,
      'repeat': entry.timesRewatched,
      'scoreRaw': scoreRaw,
      'score': scoreRaw / 10,
      'startedAt': fuzzy(entry.listStartDate),
      'completedAt': fuzzy(entry.listFinishDate),
    };
  }

  /// Forgets the kept lists (after an edit made elsewhere). The saved copies stay: the next
  /// read shows them once brought up to date (the edit is among the changes).
  void invalidate([String? category]) {
    if (category == null) {
      _dirty.addAll(_kept.keys);
      _kept.clear();
    } else {
      if (_kept.remove(category) != null) _dirty.add(category);
    }
  }

  /// Forgets the kept lists and drops the reads running (a sign out; the saved copies are
  /// deleted with every AniList row, see [AnilistDiskCache]).
  void clear() {
    _epoch++;
    _kept.clear();
    _dirty.clear();
    _inFlight.clear();
    _refreshing.clear();
  }

  static void _clearSingleton() => instance.clear();

  static void _ensureRegistered() {
    SessionScopedCaches.register(AccountType.anilist, _clearSingleton);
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

  /// The airing anime of the user's Watching and Plan to watch lists, keyed by their MAL
  /// id, for the airing notifications. Titles AniList does not link to MAL are skipped
  /// (the schedule and the notifications work on MAL ids).
  Future<List<AiringCandidate>> airingCandidates() async =>
      airingCandidatesOf(await upToDate('anime'));

  /// [all], waiting for the background refresh a cold start begins: the saved list brought
  /// up to date (at most the small request of the changes), never a whole read by itself.
  /// For the readers that need the list as it is now but must not cost a whole read at each
  /// start (the reminders and home screen widgets ask at every launch).
  Future<List<ListEntryView>> upToDate(String category) async {
    final entries = await all(category);
    final running = _refreshing[category];
    if (running == null) return entries;
    try {
      await running;
    } on AnilistSessionExpired {
      rethrow;
    } catch (_) {
      // A failed refresh keeps the saved copy.
    }
    return _kept[category]?.entries ?? entries;
  }

  @visibleForTesting
  static List<AiringCandidate> airingCandidatesOf(List<ListEntryView> entries) {
    const days = [
      'monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday',
    ];
    String two(int n) => n.toString().padLeft(2, '0');
    return [
      for (final e in entries)
        if (e.malId != null &&
            (e.status == ListEntryStatus.current || e.status == ListEntryStatus.planned) &&
            e.releaseState != ReleaseState.finished)
          AiringCandidate(
            malId: e.malId!,
            title: e.title,
            status: e.status == ListEntryStatus.current ? 'watching' : 'plan_to_watch',
            imageUrl: e.imageUrl,
            numEpisodes: e.total > 0 ? e.total : null,
            airingStatus: switch (e.releaseState) {
              ReleaseState.releasing => 'currently_airing',
              ReleaseState.notYetReleased => 'not_yet_aired',
              _ => null,
            },
            broadcastDay: e.broadcast == null ? null : days[e.broadcast!.weekday - 1],
            broadcastTime: e.broadcast == null
                ? null
                : '${two(e.broadcast!.minutes ~/ 60)}:${two(e.broadcast!.minutes % 60)}',
          ),
    ];
  }
}

/// One category's list as loaded: rows, AniList fields per media id, list settings.
class _KeptList {
  final DateTime at;
  final String owner;
  final List<ListEntryView> entries;
  final Map<int, AnilistListEntry> details;
  final AnilistListOptions options;

  const _KeptList({
    required this.at,
    required this.owner,
    required this.entries,
    required this.details,
    required this.options,
  });
}

/// One category's list as saved on the device: AniList's raw entries (one per media), the
/// list settings and entry count of the account, when it was last brought up to date ([at])
/// and last read whole ([fullAt]).
class _SavedList {
  final String owner;
  final DateTime at;
  final DateTime fullAt;
  final int? count;
  final Object? options;
  final List<Map<String, dynamic>> entries;

  const _SavedList({
    required this.owner,
    required this.at,
    required this.fullAt,
    required this.count,
    required this.options,
    required this.entries,
  });

  /// AniList's time (seconds) of the newest change of the saved entries.
  int get newest {
    var max = 0;
    for (final e in entries) {
      final v = e['updatedAt'];
      if (v is num && v > max) max = v.toInt();
    }
    return max;
  }

  /// The header row: everything but the entries, with the number of parts and the write's id.
  Map<String, dynamic> headerJson({required int chunks, required String id}) => {
        'v': 2,
        'owner': owner,
        'fullAt': fullAt.millisecondsSinceEpoch,
        if (count != null) 'count': count,
        'options': options,
        'chunks': chunks,
        'id': id,
      };

  static _SavedList? fromHeader(Map<dynamic, dynamic> json,
      {required DateTime at, required List<Map<String, dynamic>> entries}) {
    final owner = json['owner'];
    final fullAt = json['fullAt'];
    if (owner is! String || fullAt is! num) return null;
    final count = json['count'];
    return _SavedList(
      owner: owner,
      at: at,
      fullAt: DateTime.fromMillisecondsSinceEpoch(fullAt.toInt()),
      count: count is num ? count.toInt() : null,
      options: json['options'],
      entries: entries,
    );
  }

  /// The old format (`v` 1): the whole list in one row, read once then saved in parts.
  static _SavedList? fromJson(Object? json, {DateTime? at}) {
    if (json is! Map || json['v'] != 1 || at == null) return null;
    final owner = json['owner'];
    final fullAt = json['fullAt'];
    final entries = json['entries'];
    if (owner is! String || fullAt is! num || entries is! List) return null;
    final count = json['count'];
    return _SavedList(
      owner: owner,
      at: at,
      fullAt: DateTime.fromMillisecondsSinceEpoch(fullAt.toInt()),
      count: count is num ? count.toInt() : null,
      options: json['options'],
      entries: [
        for (final e in entries)
          if (e is Map<String, dynamic>) e,
      ],
    );
  }
}

Object? _decodeJson(String text) => jsonDecode(text);

/// [job]'s entries (trimmed to what the rows use) cut into parts of at most `maxEntries`
/// entries and `maxBytes` UTF-8 bytes, each `{"id": <write id>, "entries": [...]}`. An entry
/// alone above `maxBytes` is a part of its own.
List<String> _encodeChunks((List<Map<String, dynamic>>, String, int, int) job) {
  final (entries, id, maxEntries, maxBytes) = job;
  final head = '{"id":${jsonEncode(id)},"entries":[';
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

  for (final e in entries) {
    final text = jsonEncode(_trimmed(e));
    final size = utf8.encode(text).length + 1;
    if (current.isNotEmpty && (current.length >= maxEntries || bytes + size > maxBytes)) close();
    current.add(text);
    bytes += size;
  }
  close();
  return parts;
}

/// [value] without what no list row reads: null fields (absent reads the same) and the
/// banner of copies saved before the list stopped asking it.
Object? _trimmed(Object? value) {
  if (value is Map) {
    return {
      for (final e in value.entries)
        if (e.value != null && e.key != 'bannerImage') e.key: _trimmed(e.value),
    };
  }
  if (value is List) return [for (final v in value) _trimmed(v)];
  return value;
}

/// The entries of the saved parts [job] (texts, write id), in order; null when a part is of
/// another write or cannot be read.
List<Map<String, dynamic>>? _decodeChunks((List<String>, String) job) {
  final (texts, id) = job;
  final out = <Map<String, dynamic>>[];
  for (final t in texts) {
    final json = jsonDecode(t);
    if (json is! Map || json['id'] != id || json['entries'] is! List) return null;
    for (final e in json['entries'] as List) {
      if (e is Map<String, dynamic>) out.add(e);
    }
  }
  return out;
}
