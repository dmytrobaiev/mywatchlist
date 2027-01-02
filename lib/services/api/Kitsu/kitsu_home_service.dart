import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/services/api/Kitsu/kitsu_cached.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_catalog.dart' show KitsuMediaQuery;
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_http.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_media.dart' show KitsuDocument, KitsuMedia, kitsuAttrs;
import 'package:mywatchlist/services/api/Kitsu/kitsu_viewer.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/user/user_kitsu_v2.dart';
import 'package:mywatchlist/user/user_manager.dart';
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_my_library.dart' show KitsuMyEntry, KitsuMyLibrary;
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart' show ListEntryStatus;

// ---------------------------------------------------------------------------------------------
// Models
// ---------------------------------------------------------------------------------------------

/// One released (or announced) episode of a title: its number and Kitsu's air date
/// (approximate: often midnight UTC).
@immutable
class KitsuHomeEpisode {
  final int number;
  final DateTime? releasedAt;

  const KitsuHomeEpisode(this.number, this.releasedAt);
}

/// A title of a home row, from a GraphQL media node or a JSON:API resource: what a card shows.
@immutable
class KitsuHomeTitle {
  final String id;
  final KitsuMediaKind kind;
  final String? slug;
  final String title;
  final String? posterUrl;

  /// Kitsu's approval (`averageRating`), 0-100.
  final int? score;

  /// Members (`userCount`).
  final int? members;

  /// Kitsu's subtype (`TV`, `MOVIE`, `MANGA`…), when known.
  final String? subtype;

  /// Episodes or chapters, 0 when unknown.
  final int total;

  /// Kitsu's release status, upper case (`CURRENT`, `FINISHED`, `UPCOMING`…).
  final String? status;

  /// The date of the next episode, Kitsu's only schedule data (sparse).
  final DateTime? nextRelease;

  /// The last episodes Kitsu lists, highest number first (the week strip reads them).
  final List<KitsuHomeEpisode> latest;

  const KitsuHomeTitle({
    required this.id,
    required this.kind,
    required this.title,
    this.slug,
    this.posterUrl,
    this.score,
    this.members,
    this.subtype,
    this.total = 0,
    this.status,
    this.nextRelease,
    this.latest = const [],
  });

  bool get isAnime => kind == KitsuMediaKind.anime;
  String get category => isAnime ? 'anime' : 'manga';
  int get intId => int.tryParse(id) ?? 0;

  /// A GraphQL media node asked with [KitsuHomeService.cardFields] (and [KitsuHomeService.airingFields]).
  static KitsuHomeTitle? fromGraphql(Object? json, {required String titleLang}) {
    if (json is! Map) return null;
    final id = json['id'];
    final type = json['__typename'];
    if (id == null || (type != 'Anime' && type != 'Manga')) return null;
    String? text(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;
    int? number(Object? v) => v is num ? v.toInt() : (v is String ? int.tryParse(v) : null);
    final titles = json['titles'] is Map ? json['titles'] as Map : const {};
    final canonical = text(titles['canonical']);
    final title = switch (titleLang) {
          'en' => text(titles['translated']),
          'ja' => text(titles['original']) ?? text(titles['romanized']),
          _ => text(titles['romanized']),
        } ??
        canonical ??
        '';
    final poster = json['posterImage'];
    String? posterUrl;
    if (poster is Map) {
      final views = poster['views'];
      if (views is List) {
        for (final v in views) {
          if (v is Map && text(v['url']) != null) {
            posterUrl = text(v['url']);
            break;
          }
        }
      }
      posterUrl ??= poster['original'] is Map ? text((poster['original'] as Map)['url']) : null;
    }
    final rating = json['averageRating'];
    final episodes = json['episodes'] is Map ? (json['episodes'] as Map)['nodes'] : null;
    final anime = type == 'Anime';
    return KitsuHomeTitle(
      id: '$id',
      kind: anime ? KitsuMediaKind.anime : KitsuMediaKind.manga,
      slug: text(json['slug']),
      title: title,
      posterUrl: posterUrl,
      score: rating is num && rating > 0 ? rating.round() : null,
      members: number(json['userCount']),
      subtype: text(json[anime ? 'animeSubtype' : 'mangaSubtype'] ?? json['subtype']),
      total: number(json[anime ? 'episodeCount' : 'chapterCount']) ?? 0,
      status: text(json['status'])?.toUpperCase(),
      nextRelease: DateTime.tryParse('${json['nextRelease'] ?? ''}')?.toUtc(),
      latest: [
        if (episodes is List)
          for (final e in episodes)
            if (e is Map && number(e['number']) != null)
              KitsuHomeEpisode(number(e['number'])!, DateTime.tryParse('${e['releasedAt'] ?? ''}')?.toUtc()),
      ],
    );
  }

  /// A catalogue title of a JSON:API answer.
  factory KitsuHomeTitle.fromMedia(KitsuMedia m) => KitsuHomeTitle(
        id: '${m.id}',
        kind: m.isAnime ? KitsuMediaKind.anime : KitsuMediaKind.manga,
        title: m.title,
        posterUrl: m.largePosterUrl ?? m.posterUrl,
        score: m.meanScore == null ? null : (m.meanScore! * 10).round(),
        members: m.userCount,
        subtype: m.subtype,
        total: m.total,
      );
}

/// One entry of the user's Kitsu library on the home: the entry and its title.
@immutable
class KitsuHomeEntry {
  final KitsuMyEntry entry;
  final KitsuHomeTitle media;
  final DateTime? updatedAt;

  const KitsuHomeEntry(this.entry, this.media, {this.updatedAt});

  String get entryId => entry.id;
  ListEntryStatus get status => entry.status;
  int get progress => entry.progress;

  /// Episodes or chapters of the title, 0 when unknown.
  int get total => media.total;

  /// The entry after a write ([saved] is what Kitsu answered).
  KitsuHomeEntry withEntry(KitsuMyEntry saved) => KitsuHomeEntry(saved, media, updatedAt: DateTime.now());

  static KitsuHomeEntry? fromGraphql(Object? json, {required String titleLang}) {
    final entry = KitsuMyEntry.parse(json);
    if (entry == null || json is! Map) return null;
    final media = KitsuHomeTitle.fromGraphql(json['media'], titleLang: titleLang);
    if (media == null) return null;
    return KitsuHomeEntry(entry, media, updatedAt: DateTime.tryParse('${json['updatedAt'] ?? ''}'));
  }
}

/// The user's current (and, for anime, planned) library entries, shared by "Continue
/// watching", "Airing this week" and the status corners.
@immutable
class KitsuHomeLibrary {
  final List<KitsuHomeEntry> current;
  final List<KitsuHomeEntry> planned;

  const KitsuHomeLibrary(this.current, this.planned);
}

/// A "Trending in <category>" row of the user's favourite categories.
@immutable
class KitsuHomeCategoryRow {
  final KitsuCategory category;
  final List<KitsuHomeTitle> items;

  const KitsuHomeCategoryRow(this.category, this.items);
}

/// One read of the home: [peek] shows a kept answer at once (no request), [load] reads it
/// (memory, device, then network; `force` skips both copies).
class KitsuHomeRead<T> {
  final String key;
  final Duration maxAge;
  final T? Function() peek;
  final Future<T> Function(bool force) load;

  const KitsuHomeRead(this.key, this.maxAge, this.peek, this.load);
}

/// A GraphQL part waiting for the next batch.
class _Part {
  _Part(this.field, this.auth);

  final String field;
  final bool auth;
  final Completer<Object?> done = Completer<Object?>();
}

// ---------------------------------------------------------------------------------------------
// Service
// ---------------------------------------------------------------------------------------------

/// The reads of the Kitsu home. Every answer goes through [kitsuCached] (memory, then the
/// device's `query_cache`, then the network) under a key carrying the account, the title
/// language and the adult filter ([scope]): coming back to the home or restarting the app
/// within a section's max age sends nothing; a pull to refresh forces.
///
/// The GraphQL reads (the user's library, trending, trending with people you follow,
/// recently updated) asked within [batchWindow] of each other go out in one request with one
/// named field each ([KitsuGraphql.batch]); while the home scrolls ([holdParts]) they wait for
/// it to stop, so a fling sends one request for where it lands. The catalogue rows, reactions,
/// feeds and categories are JSON:API reads with sparse fieldsets (Kitsu's GraphQL has no sorted
/// or filtered catalogue).
class KitsuHomeService {
  KitsuHomeService({
    KitsuGraphql? graphql,
    KitsuHttp? http,
    KitsuViewer? viewer,
    KitsuMemoryCache? cache,
    bool Function()? signedIn,
    String? Function()? owner,
    String Function()? appTitleLang,
    this.batchWindow = const Duration(milliseconds: 40),
    this.scrollHold = const Duration(milliseconds: 150),
  })  : _graphql = graphql,
        _http = http,
        _viewer = viewer,
        _cache = cache,
        _signedIn = signedIn,
        _owner = owner,
        _appTitleLang = appTitleLang;

  /// The service of the Kitsu home; tests replace it.
  static KitsuHomeService instance = KitsuHomeService();

  final KitsuGraphql? _graphql;
  final KitsuHttp? _http;
  final KitsuViewer? _viewer;
  final KitsuMemoryCache? _cache;
  final bool Function()? _signedIn;
  final String? Function()? _owner;
  final String Function()? _appTitleLang;

  /// How long a GraphQL part waits for others to go out with.
  final Duration batchWindow;

  /// While the home scrolls, the parts wait until it has not moved for this long.
  final Duration scrollHold;

  KitsuGraphql get graphql => _graphql ?? KitsuGraphql.instance;
  KitsuHttp get http => _http ?? KitsuHttp.instance;
  KitsuViewer get viewer => _viewer ?? KitsuViewer.instance;
  KitsuMemoryCache get cache => _cache ?? KitsuMemoryCache.instance;

  /// At most this many named fields in one GraphQL request.
  static const int maxPartsPerRequest = 8;

  /// Requests this service sent (tests: what the home costs).
  @visibleForTesting
  int requests = 0;

  bool get signedIn => _signedIn?.call() ?? UserManager.instance.isAuthenticated(AccountType.kitsu);

  String get _user {
    if (!signedIn) return 'anon';
    final name = (_owner?.call() ?? UserKitsuV2.instance.username ?? '').toLowerCase();
    return 'u:$name';
  }

  /// The title language the rows are written in: the Kitsu account's (once read), else the
  /// app's.
  String get titleLang =>
      (signedIn ? viewer.current()?.prefs.titleLang : null) ??
      _appTitleLang?.call() ??
      Preferences.general.preferredTitle.name;

  bool get _sfw => !signedIn || (viewer.current()?.sfwFilter ?? true);

  /// What the answers depend on: the account, the title language and the adult filter.
  String scope() => '$_user|$titleLang|${_sfw ? 'sfw' : 'all'}';

  /// The cache key of [part] for the current [scope] (stable across runs).
  String key(String part) => 'home:${scope()}:$part';

  /// Whether the account settings the keys depend on are known (always signed out).
  bool get isReady => !signedIn || viewer.current() != null || _readyFailed == _user;
  String? _readyFailed;

  /// Reads the account settings the keys depend on (the shared viewer read: memory, device,
  /// then one request), once per account. A failure keeps the app's settings.
  Future<void> ready() async {
    if (isReady) return;
    final user = _user;
    try {
      await viewer.get(maxAge: null);
    } catch (_) {
      _readyFailed = user;
    }
  }

  /// Forgets every home answer of every account, in memory and on the device (home settings:
  /// clear the cache).
  Future<void> forgetAll() => cache.forgetPrefix('home:');

  /// Forgets the library answers of the current account (a write changed them).
  Future<void> forgetLibrary() async {
    final prefix = 'home:${scope()}:';
    await Future.wait([
      for (final p in const ['lib:', 'recent:']) cache.forgetPrefix('$prefix$p'),
    ]);
  }

  // ------------------------------------------------------------------ batching

  final List<_Part> _pending = [];
  Timer? _flush;
  Timer? _hold;

  bool get _holding => _hold?.isActive ?? false;

  void _schedule() {
    if (_pending.isEmpty || _holding) return;
    _flush ??= Timer(batchWindow, _send);
  }

  /// The home is scrolling: the parts asked now wait until it stopped for [scrollHold].
  void holdParts() {
    _hold?.cancel();
    _flush?.cancel();
    _flush = null;
    _hold = Timer(scrollHold, _schedule);
  }

  /// The scroll ended: the waiting parts go now (after [batchWindow]).
  void releaseHold() {
    _hold?.cancel();
    _hold = null;
    _schedule();
  }

  /// Tests: no timer left behind.
  @visibleForTesting
  void dispose() {
    _hold?.cancel();
    _flush?.cancel();
  }

  /// One named field ([field], a root field with its selection) of the next batch; completes
  /// with its data, or fails with its errors.
  Future<Object?> _part(String field, {bool auth = false}) {
    final part = _Part(field, auth);
    _pending.add(part);
    _schedule();
    return part.done.future;
  }

  void _send() {
    _flush = null;
    final all = List.of(_pending);
    _pending.clear();
    for (var i = 0; i < all.length; i += maxPartsPerRequest) {
      unawaited(_sendGroup(all.sublist(i, (i + maxPartsPerRequest).clamp(0, all.length))));
    }
  }

  Future<void> _sendGroup(List<_Part> group) async {
    try {
      final auth = signedIn && group.any((p) => p.auth);
      requests++;
      final batch = await graphql.batch({
        for (var i = 0; i < group.length; i++) 'p$i': group[i].field,
      }, auth: auth);
      for (var i = 0; i < group.length; i++) {
        final data = batch.data['p$i'];
        final error = batch.errors['p$i'];
        if (data == null) {
          group[i].done.completeError(error ?? const KitsuGraphqlError(['No data']));
        } else {
          group[i].done.complete(data);
        }
      }
    } catch (e, st) {
      for (final p in group) {
        if (!p.done.isCompleted) p.done.completeError(e, st);
      }
    }
  }

  // ------------------------------------------------------------------ documents

  static const String _poster = 'posterImage { views(names: ["medium"]) { url } original { url } }';
  static const String _titles = 'titles { canonical romanized translated original }';

  /// The fields of a title card. The subtypes are aliased: Anime and Manga type them apart.
  static const String cardFields = '__typename id slug $_titles $_poster averageRating userCount status startDate '
      '... on Anime { animeSubtype: subtype episodeCount } ... on Manga { mangaSubtype: subtype chapterCount }';

  /// What the week strip reads of an anime: the next episode date and the last two episodes.
  static const String airingFields =
      '... on Anime { nextRelease episodes(first: 2, sort: [{ on: NUMBER, direction: DESCENDING }]) '
      '{ nodes { number releasedAt } } }';

  static const String _entryFields = '${KitsuMyLibrary.entryFields} updatedAt';
  static const String _byUpdate = 'sort: [{ on: UPDATED_AT, direction: DESCENDING }]';

  /// How many current (and planned) entries the library part reads: the week strip looks for
  /// what airs among them.
  static const int libraryCount = 50;

  static String _entries(String connection, KitsuMediaKind kind, int count, {bool airing = false}) =>
      '$connection(first: $count, mediaType: ${kind.graphql}, $_byUpdate) '
      '{ nodes { $_entryFields media { $cardFields${airing ? ' $airingFields' : ''} } } }';

  /// The user's current entries of [kind] (and planned ones for anime), for one part.
  @visibleForTesting
  static String libraryPart(KitsuMediaKind kind) {
    final anime = kind == KitsuMediaKind.anime;
    return 'currentProfile { id library { ${_entries('current', kind, libraryCount, airing: anime)}'
        '${anime ? ' ${_entries('planned', kind, libraryCount, airing: true)}' : ''} } }';
  }

  static String _recentPart(KitsuMediaKind kind, int count) =>
      'currentProfile { id library { ${_entries('all', kind, count)} } }';

  static String _trendingPart(String root, KitsuMediaKind kind, int count) =>
      '$root(mediaType: ${kind.graphql}, first: $count) { nodes { $cardFields } }';

  /// Catalogue fields of a JSON:API card (no mappings: Kitsu data only).
  static String restFields(bool anime) =>
      'canonicalTitle,titles,posterImage,averageRating,userCount,subtype,status,startDate,'
      '${anime ? 'episodeCount' : 'chapterCount'}';

  // ------------------------------------------------------------------ reads

  KitsuHomeRead<T> _read<T>(
    String part, {
    required Duration maxAge,
    required Future<Object?> Function() load,
    required T Function(Object? json) parse,
    bool large = false,
  }) {
    final k = key(part);
    return KitsuHomeRead<T>(
      k,
      maxAge,
      () => cache.peek<T>(k, maxAge: maxAge),
      (force) => kitsuCached<T>(k, maxAge: maxAge, load: load, parse: parse, force: force, large: large, cache: cache),
    );
  }

  List<KitsuHomeEntry> _entriesOf(Object? connection, String lang) {
    final nodes = connection is Map ? connection['nodes'] : null;
    return [
      if (nodes is List)
        for (final n in nodes)
          if (KitsuHomeEntry.fromGraphql(n, titleLang: lang) case final e?) e,
    ];
  }

  List<KitsuHomeTitle> _titlesOf(Object? connection, String lang) {
    final nodes = connection is Map ? connection['nodes'] : null;
    return [
      if (nodes is List)
        for (final n in nodes)
          if (KitsuHomeTitle.fromGraphql(n, titleLang: lang) case final t?) t,
    ];
  }

  /// The user's current entries of [kind], last updated first (and the planned ones for
  /// anime): "Continue watching", "Airing this week".
  KitsuHomeRead<KitsuHomeLibrary> library(KitsuMediaKind kind) {
    final lang = titleLang;
    return _read<KitsuHomeLibrary>(
      'lib:${kind.path}',
      maxAge: const Duration(minutes: 15),
      large: true,
      load: () => _part(libraryPart(kind), auth: true),
      parse: (json) {
        final library = json is Map ? json['library'] : null;
        if (library is! Map) throw const KitsuSessionExpired();
        return KitsuHomeLibrary(_entriesOf(library['current'], lang), _entriesOf(library['planned'], lang));
      },
    );
  }

  /// The [count] entries of [kind] updated last, any status.
  KitsuHomeRead<List<KitsuHomeEntry>> recent(KitsuMediaKind kind, int count) {
    final lang = titleLang;
    return _read<List<KitsuHomeEntry>>(
      'recent:${kind.path}:$count',
      maxAge: const Duration(minutes: 15),
      load: () => _part(_recentPart(kind, count), auth: true),
      parse: (json) {
        final library = json is Map ? json['library'] : null;
        if (library is! Map) throw const KitsuSessionExpired();
        return _entriesOf(library['all'], lang);
      },
    );
  }

  /// Kitsu's trending titles of [kind] (`globalTrending`: the titles come with the answer).
  KitsuHomeRead<List<KitsuHomeTitle>> trending(KitsuMediaKind kind, int count) {
    final lang = titleLang;
    return _read<List<KitsuHomeTitle>>(
      'trending:${kind.path}:$count',
      maxAge: const Duration(hours: 1),
      load: () => _part(_trendingPart('globalTrending', kind, count)),
      parse: (json) => _titlesOf(json, lang),
    );
  }

  /// What the people the user follows are trending on (`localTrending`).
  KitsuHomeRead<List<KitsuHomeTitle>> followingTrending(KitsuMediaKind kind, int count) {
    final lang = titleLang;
    return _read<List<KitsuHomeTitle>>(
      'local:${kind.path}:$count',
      maxAge: const Duration(minutes: 30),
      load: () => _part(_trendingPart('localTrending', kind, count), auth: true),
      parse: (json) => _titlesOf(json, lang),
    );
  }

  /// The JSON:API parameters of a catalogue row ([KitsuMediaQuery] without its mappings).
  @visibleForTesting
  static Map<String, String> catalogueParams(KitsuMediaQuery query, int count) => {
        for (final f in query.filters.entries) 'filter[${f.key}]': f.value,
        if (query.sort != null) 'sort': query.sort!,
        'fields[${query.isAnime ? 'anime' : 'manga'}]': restFields(query.isAnime),
        'page[limit]': '${count.clamp(1, 20)}',
      };

  List<KitsuHomeTitle> _restTitles(Object? json, bool anime, String lang) {
    if (json is! Map<String, dynamic>) return const [];
    final doc = KitsuDocument.from(json);
    return [
      for (final r in doc.data)
        if (KitsuMedia.fromResource(r, doc, titleLang: lang, isAnime: anime) case final m when m.id != 0)
          KitsuHomeTitle.fromMedia(m),
    ];
  }

  /// A catalogue row: [query] (seasons, top rated, popular, upcoming, airing), [count] titles.
  KitsuHomeRead<List<KitsuHomeTitle>> catalogue(KitsuMediaQuery query, int count) {
    final lang = titleLang;
    return _read<List<KitsuHomeTitle>>(
      'media:${query.key}:$count',
      maxAge: const Duration(hours: 2),
      load: () {
        requests++;
        return http.getJson(query.path, query: catalogueParams(query, count), auth: signedIn);
      },
      parse: (json) => _restTitles(json, query.isAnime, lang),
    );
  }

  /// "Trending in <category>" for two of the categories the user marked as favourite on Kitsu,
  /// a different pair each day. One favourites read, one trending read per category and one
  /// read of all their titles.
  KitsuHomeRead<List<KitsuHomeCategoryRow>> favouriteCategories(KitsuMediaKind kind, int count, DateTime now) {
    final lang = titleLang;
    final local = now.toLocal();
    final day = DateTime(local.year, local.month, local.day).difference(DateTime(local.year)).inDays;
    final anime = kind == KitsuMediaKind.anime;
    final each = count.clamp(1, 10);
    return _read<List<KitsuHomeCategoryRow>>(
      'favcats:${kind.path}:$each:${local.year}-$day',
      maxAge: const Duration(hours: 6),
      load: () async {
        final id = await viewer.id();
        requests++;
        final favs = await http.getJson('/category-favorites', query: {
          'filter[userId]': id,
          'include': 'category',
          'fields[categories]': 'title,slug',
          'page[limit]': '20',
        }, auth: true);
        final doc = KitsuDocument.from(favs);
        final all = <Map<String, String>>[
          for (final r in doc.data)
            if (doc.related(r, 'category') case final c?)
              if (kitsuAttrs(c)['slug'] case final String slug when slug.isNotEmpty)
                {'id': '${c['id']}', 'slug': slug, 'title': '${kitsuAttrs(c)['title'] ?? slug}'},
        ];
        final picked = [
          for (var i = 0; i < all.length && i < 2; i++) all[(day + i) % all.length],
        ];
        final ids = <String, List<String>>{};
        for (final c in picked) {
          requests++;
          final trending = await http.getJson('/trending/${kind.path}', query: {
            'limit': '$each',
            'in_category': 'true',
            'category': c['id']!,
          });
          ids[c['id']!] = [for (final r in KitsuDocument.from(trending).data) '${r['id']}'];
        }
        final wanted = {for (final list in ids.values) ...list}.take(20).toList();
        Map<String, dynamic> media = const {};
        if (wanted.isNotEmpty) {
          requests++;
          media = await http.getJson('/${kind.path}', query: {
            'filter[id]': wanted.join(','),
            'fields[${kind.path}]': restFields(anime),
            'page[limit]': '20',
          }, auth: signedIn);
        }
        return {'categories': picked, 'ids': ids, 'media': media};
      },
      parse: (json) {
        if (json is! Map) return const [];
        final byId = {for (final t in _restTitles(json['media'], anime, lang)) t.id: t};
        final ids = json['ids'] is Map ? json['ids'] as Map : const {};
        return [
          for (final c in (json['categories'] as List? ?? const []))
            if (c is Map)
              KitsuHomeCategoryRow(
                KitsuCategory(id: '${c['id']}', slug: '${c['slug']}', title: '${c['title']}'),
                [
                  for (final id in (ids['${c['id']}'] as List? ?? const []))
                    if (byId['$id'] case final t?) t,
                ],
              ),
        ];
      },
    );
  }

  /// The site's latest reactions, with their author and title.
  KitsuHomeRead<List<KitsuReaction>> reactions(int count) => _read<List<KitsuReaction>>(
        'reactions:$count',
        maxAge: const Duration(minutes: 30),
        load: () {
          requests++;
          return http.getJson('/media-reactions', query: {
            'sort': '-createdAt',
            'include': 'user,anime,manga',
            'fields[mediaReactions]': 'reaction,upVotesCount,createdAt,progress,user,anime,manga',
            'fields[users]': 'name,slug,avatar',
            'fields[anime]': 'canonicalTitle,titles,slug,posterImage',
            'fields[manga]': 'canonicalTitle,titles,slug,posterImage',
            'page[limit]': '${count.clamp(1, 20)}',
          });
        },
        parse: (json) => json is Map<String, dynamic> ? parseReactions(KitsuDocument.from(json)) : const [],
      );

  /// The posts of [json], a feed document read with its subjects and their users.
  static List<KitsuFeedPost> _posts(Object? json) => json is Map<String, dynamic>
      ? [
          for (final item in KitsuFeedPage.parse(json).items)
            if (item.post != null) item.post!,
        ]
      : const [];

  /// The latest posts of the people the user follows (`/feeds/timeline/:me`).
  KitsuHomeRead<List<KitsuFeedPost>> following(int count) => _read<List<KitsuFeedPost>>(
        'following:$count',
        maxAge: const Duration(minutes: 10),
        load: () async {
          final id = await viewer.id();
          requests++;
          return http.getJson('/feeds/timeline/$id', query: {
            'include': 'subject,subject.user',
            'page[limit]': '${(count * 3).clamp(10, 40)}',
          }, auth: true);
        },
        parse: (json) => _posts(json).take(count).toList(),
      );

  /// The latest posts of the Kitsu News Network (group 596).
  KitsuHomeRead<List<KitsuFeedPost>> news(int count) => _read<List<KitsuFeedPost>>(
        'news:$count',
        maxAge: const Duration(hours: 1),
        load: () {
          requests++;
          return http.getJson('/feeds/group/596', query: {
            'include': 'subject,subject.user',
            'page[limit]': '${count.clamp(1, 40)}',
          });
        },
        parse: (json) => _posts(json).take(count).toList(),
      );

  /// Parses a `/media-reactions` document that included `user`, `anime` and `manga`.
  @visibleForTesting
  static List<KitsuReaction> parseReactions(KitsuDocument doc) {
    String? str(Object? v) => v is String && v.isNotEmpty ? v : null;
    KitsuImage? image(Object? v, String size) {
      if (v is! Map) return null;
      final url = str(v[size]) ?? str(v['original']);
      return url == null ? null : KitsuImage(url);
    }

    final out = <KitsuReaction>[];
    for (final r in doc.data) {
      final a = kitsuAttrs(r);
      final text = a['reaction'];
      final user = doc.related(r, 'user');
      final anime = doc.related(r, 'anime');
      final media = anime ?? doc.related(r, 'manga');
      if (text is! String || text.trim().isEmpty || user == null || media == null) continue;
      final u = kitsuAttrs(user);
      final m = kitsuAttrs(media);
      final titles = m['titles'] is Map ? m['titles'] as Map : const {};
      out.add(KitsuReaction(
        id: '${r['id']}',
        text: text.trim(),
        progress: (a['progress'] as num?)?.toInt() ?? 0,
        createdAt: DateTime.tryParse('${a['createdAt']}'),
        likes: (a['upVotesCount'] as num?)?.toInt() ?? 0,
        author: KitsuAuthor(
          id: '${user['id']}',
          name: str(u['name']) ?? '?',
          slug: str(u['slug']),
          avatar: image(u['avatar'], 'small'),
        ),
        media: KitsuMediaRef(
          kind: anime != null ? KitsuMediaKind.anime : KitsuMediaKind.manga,
          id: '${media['id']}',
          slug: str(m['slug']),
          titles: KitsuTitles(
            canonical: str(m['canonicalTitle']),
            romanized: str(titles['en_jp']),
            translated: str(titles['en']),
            original: str(titles['ja_jp']),
          ),
          poster: image(m['posterImage'], 'small'),
        ),
      ));
    }
    return out;
  }

  /// Keeps the memory copy of the library of [kind] in step with a write made on the home
  /// (the device copy is forgotten: the next start reads it again).
  void keepEntry(KitsuHomeEntry saved) {
    final k = key('lib:${saved.media.kind.path}');
    final kept = cache.peek<KitsuHomeLibrary>(k);
    if (kept == null) return;
    List<KitsuHomeEntry> swap(List<KitsuHomeEntry> list) => [
          for (final e in list)
            if (e.entryId != saved.entryId) e else if (saved.status == e.status) saved,
        ];
    final current = swap(kept.current);
    final planned = swap(kept.planned);
    if (saved.status == ListEntryStatus.current && !current.any((e) => e.entryId == saved.entryId)) {
      current.insert(0, saved);
    }
    cache.put(k, KitsuHomeLibrary(current, planned), at: cache.readAt(k));
    if (cache.disk.available) unawaited(cache.disk.forget(k));
  }
}
