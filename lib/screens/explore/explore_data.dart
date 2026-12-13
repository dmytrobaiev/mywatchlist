import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:html/parser.dart' as html;
import 'package:http/http.dart' as http;
import 'package:mwl_commons/mwl_commons.dart'
    show
        GenreCategoryList,
        GlobalRecommendationHtml,
        HtmlParsers,
        InterestStack,
        PageParsers,
        RankedPersonHtml,
        ReviewHtml;
import 'package:mywatchlist/constants/constants.dart';
import 'package:mywatchlist/screens/search/data/anime_genres.dart' as anime_genres;
import 'package:mywatchlist/screens/search/data/manga_genres.dart' as manga_genres;
import 'package:mywatchlist/services/api/Jikan/jikan_client.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_json.dart';
import 'package:mywatchlist/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/services/api/MAL/mal_api.dart';
import 'package:mywatchlist/services/api/mwl_api.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/user/user_manager.dart';

/// Keeps the answer of a loader for [ttl], so switching Anime/Manga or coming back to the tab
/// does not download a section again. A failed load is forgotten, so "Try again" really retries.
class ExploreCache {
  ExploreCache._();

  static final ExploreCache instance = ExploreCache._();

  final Map<String, ({DateTime at, Future<Object?> future})> _entries = {};

  Future<T> load<T>(String key, Future<T> Function() fetch,
      {Duration ttl = const Duration(minutes: 10)}) {
    final hit = _entries[key];
    if (hit != null && DateTime.now().difference(hit.at) < ttl) {
      return hit.future.then((v) => v as T);
    }
    final future = fetch();
    _entries[key] = (at: DateTime.now(), future: future);
    future.then<void>((_) {}, onError: (Object _) {
      if (_entries[key]?.future == future) _entries.remove(key);
    });
    return future;
  }

  void forget(String key) => _entries.remove(key);

  void clear() => _entries.clear();
}

/// An anime or manga named inside a recommendation.
@immutable
class RecoRef {
  final int id;
  final String title;
  final String? imageUrl;

  const RecoRef({required this.id, required this.title, this.imageUrl});
}

/// "If you liked [first], you might like [second]", written by [username].
@immutable
class CommunityRecommendation {
  final RecoRef first;
  final RecoRef second;
  final String? username;
  final String? text;

  /// ISO date of the recommendation, as Jikan gives it.
  final String? date;

  /// MyAnimeList id of the recommendation (its "report" link); MAL's page gives it, Jikan
  /// does not.
  final int? id;

  const CommunityRecommendation({
    required this.first,
    required this.second,
    this.username,
    this.text,
    this.date,
    this.id,
  });

  /// MyAnimeList's page to report this recommendation of [category], null without [id].
  String? reportUrl(String category) => id == null
      ? null
      : 'https://myanimelist.net/dbchanges.php?go=report${category == 'manga' ? 'manga' : 'anime'}'
          'recommendation&id=$id';

  /// From one element of Jikan (`jikan-edge` or Jikan v4 / Tenrai) `recommendations/{anime|manga}` list; null when malformed.
  static CommunityRecommendation? fromJikan(Object? json) {
    if (json is! Map) return null;
    final entry = json['entry'];
    if (entry is List && entry.length >= 2) {
      final first = _ref(entry[0]);
      final second = _ref(entry[1]);
      if (first == null || second == null) return null;
      final user = json['user'];
      final text = json['content'];
      return CommunityRecommendation(
        first: first,
        second: second,
        username: user is Map && user['username'] is String ? user['username'] as String : null,
        text: text is String && text.trim().isNotEmpty ? text.trim() : null,
        date: json['date'] is String ? json['date'] as String : null,
      );
    }
    // jikan-edge flat shape
    final firstId = jikanInt(json['malId']);
    final secondId = jikanInt(json['recommendedMalId']);
    if (firstId == null || secondId == null) return null;
    final text = json['content'];
    return CommunityRecommendation(
      first: RecoRef(
        id: firstId,
        title: (json['title'] as String?) ?? '',
        imageUrl: jikanStr(json['imageUrl']),
      ),
      second: RecoRef(
        id: secondId,
        title: (json['recommendedTitle'] as String?) ?? '',
        imageUrl: jikanStr(json['recommendedImageUrl']),
      ),
      username: json['username'] is String ? json['username'] as String : null,
      text: text is String && text.trim().isNotEmpty ? text.trim() : null,
      date: json['date'] is String ? json['date'] as String : null,
    );
  }

  /// From one row of MyAnimeList's recommendation feed (mwl-api or the page read on the
  /// device); null when a side has no id.
  static CommunityRecommendation? fromHtml(GlobalRecommendationHtml row) {
    final first = row.source;
    final second = row.recommended;
    if (first.id == null || second.id == null) return null;
    final text = row.text?.trim();
    return CommunityRecommendation(
      first: RecoRef(id: first.id!, title: first.title ?? '', imageUrl: first.image?.best),
      second: RecoRef(id: second.id!, title: second.title ?? '', imageUrl: second.image?.best),
      username: row.username,
      text: text == null || text.isEmpty ? null : text,
      date: row.timeAdded,
      id: row.id,
    );
  }

  static RecoRef? _ref(Object? json) {
    final map = jikanMap(json);
    final id = map != null ? jikanInt(map['malId'] ?? map['mal_id']) : null;
    if (map == null || id == null) return null;
    return RecoRef(
      id: id,
      title: (map['title'] as String?) ?? '',
      imageUrl: jikanBestImage(map),
    );
  }
}

/// A group of genres as MAL shows it (Genres, Explicit Genres, Themes, Demographics), from the
/// app's own MyAnimeList genre tables: it never needs the network.
@immutable
class GenreGroup {
  /// MAL's English name of the group (`Explicit Genres`), also the key of its picture.
  final String type;

  /// Genre ids in MAL's order.
  final List<int> ids;

  const GenreGroup(this.type, this.ids);

  static const String explicitType = 'Explicit Genres';

  bool get isExplicit => type == explicitType;
}

/// One source of a [ExploreSources.firstNonEmpty] race: started after [delay] (or as soon as
/// every source started before it ended without rows). [load] gives null or throws on failure.
class ExploreSource<T> {
  final Duration delay;
  final Future<List<T>?> Function() load;

  const ExploreSource(this.load, {this.delay = Duration.zero});
}

/// Several sources for one Explore section; the first that gives rows wins.
abstract final class ExploreSources {
  /// Longest wait of a whole section.
  static Duration budget = const Duration(seconds: 15);

  /// Runs [sources] (each after its delay), completes with the first non-empty list. When
  /// every source ended, or [budget] ran out, it gives an empty list if one source answered
  /// "nothing", else it throws, so the section shows "Try again".
  static Future<List<T>> firstNonEmpty<T>(List<ExploreSource<T>> sources, {Duration? budget}) {
    final completer = Completer<List<T>>();
    final timers = <int, Timer>{};
    final started = <int>{};
    var ended = 0;
    var answeredEmpty = false;
    Object? lastError;
    Timer? budgetTimer;

    void finish() {
      if (completer.isCompleted) return;
      for (final timer in timers.values) {
        timer.cancel();
      }
      budgetTimer?.cancel();
      if (answeredEmpty) {
        completer.complete(<T>[]);
      } else {
        completer.completeError(lastError ?? StateError('No source answered'));
      }
    }

    late void Function(int) start;

    void ended1() {
      ended++;
      if (completer.isCompleted) return;
      if (ended == sources.length) return finish();
      if (ended == started.length) {
        // Everything running has failed: start the next one now, without waiting.
        for (var i = 0; i < sources.length; i++) {
          if (!started.contains(i)) return start(i);
        }
      }
    }

    start = (int i) {
      if (completer.isCompleted || !started.add(i)) return;
      timers.remove(i)?.cancel();
      Future<List<T>?>.sync(sources[i].load).then((rows) {
        if (completer.isCompleted) return;
        if (rows != null && rows.isNotEmpty) {
          for (final timer in timers.values) {
            timer.cancel();
          }
          budgetTimer?.cancel();
          completer.complete(rows);
          return;
        }
        if (rows != null) answeredEmpty = true;
        ended1();
      }, onError: (Object error) {
        lastError = error;
        ended1();
      });
    };

    if (sources.isEmpty) {
      finish();
      return completer.future;
    }
    budgetTimer = Timer(budget ?? ExploreSources.budget, finish);
    for (var i = 0; i < sources.length; i++) {
      final delay = sources[i].delay;
      if (delay <= Duration.zero) {
        start(i);
      } else {
        timers[i] = Timer(delay, () => start(i));
      }
    }
    return completer.future;
  }
}

/// MyAnimeList pages read on the device (the source that needs neither Jikan nor mwl-api).
abstract final class ExploreMalPages {
  static Duration timeout = const Duration(seconds: 10);

  /// GET of one page, body as text; throws on a non-200 status or after [timeout]. Replaceable
  /// in tests.
  static Future<String> Function(Uri url) fetch = _fetch;

  /// Tests parse on the calling isolate.
  @visibleForTesting
  static bool parseInline = false;

  static Future<String> _fetch(Uri url) async {
    // A desktop browser: a phone's User-Agent gets MAL's mobile layout, which the parsers
    // (and the page check) do not read, so every read failed over to mwl-api.
    final response = await http.get(url, headers: const {
      'User-Agent': 'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 '
          '(KHTML, like Gecko) Chrome/120.0 Safari/537.36',
      'Accept-Language': 'en-US,en;q=0.9',
    }).timeout(timeout);
    if (response.statusCode != 200) {
      throw http.ClientException('MAL answered ${response.statusCode}', url);
    }
    return response.body;
  }

  static Future<R> _parse<A, R>(R Function(A) parser, A input) =>
      parseInline ? Future.value(parser(input)) : compute(parser, input);

  /// MAL's feed of the latest recommendations (`recommendations.php?s=recentrecs`, 100 rows).
  static Future<List<GlobalRecommendationHtml>> recommendations(String category) async {
    final body = await fetch(Uri.parse(
        'https://myanimelist.net/recommendations.php?s=recentrecs&t=$category&show=0'));
    return _parse(parseRecommendations, (body: body, category: category));
  }

  /// One page of MAL's interest stack listing (`/stacks/search?type=`).
  static Future<List<InterestStack>> interestStacks(String category, int page) async {
    final body =
        await fetch(Uri.parse('https://myanimelist.net/stacks/search?type=$category&p=$page'));
    return _parse(parseStacks, body);
  }

  /// A page without MAL's content wrapper (challenge, maintenance) is an error, never "none".
  static void _checkPage(String body) {
    if (!body.contains('contentWrapper')) throw const FormatException('Not a MyAnimeList page');
  }

  @visibleForTesting
  static List<GlobalRecommendationHtml> parseRecommendations(
      ({String body, String category}) input) {
    _checkPage(input.body);
    return PageParsers.parseRecentRecommendations(html.parse(input.body), input.category);
  }

  @visibleForTesting
  static List<InterestStack> parseStacks(String body) {
    _checkPage(body);
    return [
      for (final row in HtmlParsers.parseInterestStackSearch(html.parse(body)))
        InterestStack.fromJson(row),
    ];
  }
}

/// What the Explore page downloads, each call cached by [ExploreCache].
class ExploreData {
  ExploreData._();

  /// Latest recommendations of the whole community, [limit] at most.
  ///
  /// MyAnimeList's own feed, read on the device and through mwl-api at once (neither needs
  /// Jikan, which is unreachable on some networks); Jikan joins after 4 s or as soon as both
  /// failed. When mwl-api runs in the app it would read the same page from this phone: it
  /// then only steps in if the device read fails ([backendDelay]). The full list is cached
  /// once per category, the strip and "View all" share it.
  static Future<List<CommunityRecommendation>> recommendations(String category,
      {int limit = 25}) async {
    final all = await ExploreCache.instance.load('reco:$category', () async {
      final delay = await backendDelay();
      List<CommunityRecommendation> fromRows(List<GlobalRecommendationHtml> rows) => [
            for (final row in rows)
              if (CommunityRecommendation.fromHtml(row) case final r?) r,
          ];
      return ExploreSources.firstNonEmpty<CommunityRecommendation>([
        ExploreSource(() async => fromRows(await ExploreMalPages.recommendations(category))),
        ExploreSource(() async {
          final rows = await MwlApi.i.getGlobalRecommendations(category: category);
          return rows == null ? null : fromRows(rows);
        }, delay: delay),
        ExploreSource(() => _jikanRecommendations(category), delay: const Duration(seconds: 4)),
      ]);
    });
    return all.take(limit).toList();
  }

  static Future<List<CommunityRecommendation>> _jikanRecommendations(String category) async {
    final url = Uri.parse('${Constants.jikanV4}/recommendations/$category');
    final response = await JikanClient.instance.get(url);
    if (response.statusCode != 200) throw Exception('recommendations ${response.statusCode}');
    final body = await MwlApi.decodeJson(response.body);
    final data = body is Map ? body['data'] : null;
    if (data is! List) return const <CommunityRecommendation>[];
    return [
      for (final item in data)
        if (CommunityRecommendation.fromJikan(item) case final r?) r,
    ];
  }

  /// Latest reviews of [category], MAL page [page].
  static Future<List<ReviewHtml>> reviews(String category, {int page = 1}) {
    return ExploreCache.instance.load(
      'reviews:$category:$page',
      () async {
        final list = await MwlApi.i.getReviewList(category: category, page: page);
        return list.where((r) => (r.reviewText ?? '').trim().isNotEmpty).toList();
      },
    );
  }

  /// Newest interest stacks of [category], page [page]: MAL's listing read on the device and
  /// through mwl-api at once (mwl-api waits [backendDelay]), the first with rows wins.
  static Future<List<InterestStack>> interestStacks(String category, {int page = 1}) {
    return ExploreCache.instance.load(
      'stacks:$category:$page',
      () async => ExploreSources.firstNonEmpty<InterestStack>([
        ExploreSource(() => ExploreMalPages.interestStacks(category, page)),
        ExploreSource(() => MwlApi.i.getInterestStackList(stackType: category, page: page),
            delay: await backendDelay()),
      ]),
    );
  }

  /// When mwl-api waits before joining a section: a remote server races the device at once
  /// (another network path), the in-app one only runs when the device read failed (a source
  /// still waiting starts as soon as every running one failed).
  static Future<Duration> Function() backendDelay = () async =>
      await MwlApi.i.runsOnDevice ? const Duration(minutes: 1) : Duration.zero;

  static Future<List<RankedPersonHtml>> topCharacters({int page = 1}) =>
      ExploreCache.instance.load('chars:$page', () => MwlApi.i.getTopCharacters(page: page));

  static Future<List<RankedPersonHtml>> topPeople({int page = 1}) =>
      ExploreCache.instance.load('people:$page', () => MwlApi.i.getTopPeople(page: page));

  /// MAL genre groups of [category], in MAL's order, explicit genres included (the page
  /// decides how to show them with the NSFW preference). Offline: never fails.
  static List<GenreGroup> genreGroups(String category) {
    final manga = category == 'manga';
    final names = manga ? manga_genres.mangaGenreGroupNames : anime_genres.animeGenreGroupNames;
    final ids = manga ? manga_genres.mangaGenreGroupIds : anime_genres.animeGenreGroupIds;
    return [
      for (var i = 0; i < names.length && i < ids.length; i++) GenreGroup(names[i], ids[i]),
    ];
  }

  /// Number of titles of each genre of [category] (mwl-api, cached); empty when unavailable,
  /// the genres still show without counts.
  static Future<Map<int, int>> genreCounts(String category) async {
    try {
      return await ExploreCache.instance.load('genre-counts:$category', () async {
        final result = await MwlApi.i
            .getGenres(category: category)
            .timeout(const Duration(seconds: 12));
        final data = result?['data'];
        if (data is! Map) throw StateError('No genre counts');
        final list = GenreCategoryList.fromJson(Map<String, dynamic>.from(data));
        return <int, int>{
          for (final c in list.categories)
            for (final g in c.genres)
              if ((g.count ?? 0) > 0) g.id: g.count!,
        };
      });
    } catch (_) {
      return const {};
    }
  }

  /// Rough length of MyAnimeList's popularity ranking per category: every title is in it,
  /// so a random rank in it is a random title. A draw past the end shrinks the range.
  static const Map<String, int> randomPool = {'anime': 29000, 'manga': 75000};

  /// The id of a random anime or manga, never cached. Honours the NSFW preference.
  ///
  /// MyAnimeList's popularity ranking read at a random rank comes first (the MAL API works
  /// when Jikan is down); Jikan's `random/` only answers when MyAnimeList failed and Jikan
  /// is not known to be down.
  static Future<int?> randomId(String category, {Random? random}) async {
    try {
      final id = await randomFromRanking(category, _rankingIdAt(category), random: random);
      if (id != null) return id;
    } catch (e) {
      debugPrint('ExploreData.randomId (MyAnimeList): $e');
    }
    if (JikanClient.instance.isUnreachable) return null;
    return _randomFromJikan(category);
  }

  /// A random id of [category] drawn through [idAt] (the id at a rank, null past the end of
  /// the ranking): a rank below [randomPool], then, while the draw lands past the end, a rank
  /// below the one that missed (four draws at most).
  @visibleForTesting
  static Future<int?> randomFromRanking(String category, Future<int?> Function(int offset) idAt,
      {Random? random}) async {
    final rng = random ?? Random();
    var pool = randomPool[category] ?? 20000;
    for (var attempt = 0; attempt < 4 && pool > 0; attempt++) {
      final offset = rng.nextInt(pool);
      final id = await idAt(offset);
      if (id != null) return id;
      pool = offset;
    }
    return null;
  }

  /// The id at [offset] of MAL's popularity ranking of [category] (one row, ids only).
  static Future<int?> Function(int offset) _rankingIdAt(String category) => (offset) async {
        final endpoint = category == 'manga' ? MalApi.mangaRankingEndPoint : MalApi.animeRankingEndPoint;
        final response = await MalApi.authorizedGet(
                '$endpoint?ranking_type=bypopularity&limit=1&offset=$offset&fields=id')
            .timeout(const Duration(seconds: 12));
        if (response.statusCode != 200) throw Exception('ranking ${response.statusCode}');
        return firstRankingId(await MwlApi.decodeJson(response.body));
      };

  /// Id of the first row of a decoded MAL ranking answer, null when it has no row.
  @visibleForTesting
  static int? firstRankingId(Object? body) {
    final data = body is Map ? body['data'] : null;
    if (data is! List || data.isEmpty) return null;
    final first = data.first;
    final node = first is Map ? first['node'] : null;
    final id = node is Map ? node['id'] : null;
    return id is num ? id.toInt() : null;
  }

  static Future<int?> _randomFromJikan(String category) async {
    try {
      final sfw = !Preferences.general.nsfw;
      final url = Uri.parse('${Constants.jikanV4}/random/$category');
      for (var attempt = 0; attempt < 3; attempt++) {
        final response = await JikanClient.instance.get(url, useCache: false);
        if (response.statusCode != 200) return null;
        final body = await MwlApi.decodeJson(response.body);
        final data = jikanMap(body is Map ? body['data'] : null);
        if (data == null) return null;
        if (sfw && Anime.nsfwFromJikanRating(data['rating'] as String?) == 'black') {
          continue;
        }
        return jikanInt(data['malId'] ?? data['mal_id']);
      }
      return null;
    } catch (e) {
      debugPrint('ExploreData.randomId (Jikan): $e');
      return null;
    }
  }

  /// A random id of the signed-in MyAnimeList user's list [status] (a MAL status word).
  /// Null when the list is empty; throws [NotSignedInException] without a MAL session.
  static Future<int?> randomFromList(String category, String status, {Random? random}) async {
    if (!UserManager.instance.isAuthenticated(AccountType.myanimelist)) {
      throw const NotSignedInException();
    }
    final url = '${MalApi.userBaseEndPoint}/@me/${category}list'
        '?fields=id&limit=1000&status=$status';
    final response = await MalApi.authorizedGet(url);
    if (response.statusCode != 200) throw Exception('list ${response.statusCode}');
    final body = await MwlApi.decodeJson(response.body);
    final data = body is Map ? body['data'] : null;
    final ids = <int>[
      if (data is List)
        for (final item in data)
          if (item is Map && item['node'] is Map && (item['node'] as Map)['id'] is int)
            (item['node'] as Map)['id'] as int,
    ];
    if (ids.isEmpty) return null;
    return ids[(random ?? Random()).nextInt(ids.length)];
  }
}

/// Thrown when an action needs a MyAnimeList session and there is none.
class NotSignedInException implements Exception {
  const NotSignedInException();
}
