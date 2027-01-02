import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:mywatchlist/services/api/SimKl/simkl_store.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_feeds.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_models.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_title.dart';
import 'package:mywatchlist/services/api/meta/meta_api.dart' show MetaApi, MetaArt;

export 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_feeds.dart';
export 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_models.dart';
export 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_title.dart';

/// One GET of the metadata API; tests pass a fake.
typedef SimklTmdbFetch = Future<http.Response> Function(Uri uri);

/// Runs a parsing job: on a background isolate by default ([SimklTmdbClient.background]),
/// inline in widget tests ([SimklTmdbClient.inline]: their fake clock never lets an isolate
/// answer).
typedef SimklTmdbParse = Future<R> Function<R>(R Function() job);

/// TMDB data of the Simkl pages, through MyWatchList's metadata API
/// (`meta.mywatchlist.goddivor.dev/tmdb/...`, which holds the TMDB key):
///
/// - `/tmdb/person/{id}`: the person with `images`, `combined_credits`, `external_ids`,
///   `translations`;
/// - `/tmdb/movie/{id}`, `/tmdb/tv/{id}`, `/tmdb/tv/{id}/season/{n}`: TMDB's objects (with
///   `credits` / `aggregate_credits`);
/// - `/tmdb/list/{feed}?page=`: one page of a TMDB list ([SimklTmdbFeed]);
/// - `/tmdb/search/person?q=&page=`: one page of the people search.
///
/// Every route gets `lang` (the app's language, as [MetaApi.language] writes it). Answers are
/// kept for the session (the last [maxTitles] titles and people, the last [maxAnswers] raw
/// answers), and a request already running is shared. A failure or a 404 gives null (not
/// kept: the next page asks again).
///
/// A title bundle (hundreds of kB of credits, images, providers...) is decoded and parsed on
/// a background isolate, and only the parsed [SimklTmdbTitle] is kept, never its raw JSON.
///
/// Every answer but the people search is also saved as the metadata API sent it in the app's
/// database ([SimklStore], keyed by route and language): for [savedFor] (TMDB's lists
/// [listsSavedFor]), so a page opened again after a restart asks nothing. [SimklTmdbClient.title]
/// and [art] with `force`, and [forgetLists], do not read the saved copies again.
class SimklTmdbClient {
  SimklTmdbClient({
    SimklTmdbFetch? fetch,
    String Function()? language,
    String? host,
    SimklTmdbParse? parse,
    DateTime Function()? now,
  })  : _fetch = fetch ?? _defaultFetch,
        _language = language ?? (() => MetaApi.language),
        _host = host ?? MetaApi.host,
        _parse = parse ?? background,
        _now = now ?? DateTime.now;

  /// How long a saved title, person, season or art is read again instead of asked.
  static const Duration savedFor = Duration(hours: 24);

  /// How long a saved page of a TMDB list is read again (they move during the day).
  static const Duration listsSavedFor = Duration(minutes: 30);

  /// Titles and people kept (the detail service keeps as many titles).
  static const maxTitles = 24;

  /// Raw answers kept (list pages, people's JSON, seasons).
  static const maxAnswers = 48;

  /// Runs [job] on a new isolate; only its result is copied back.
  static Future<R> background<R>(R Function() job) => Isolate.run(job);

  /// Runs [job] at once on the calling isolate (widget tests).
  static Future<R> inline<R>(R Function() job) async => job();

  /// Shared instance; tests build their own (or replace this one) with a fake fetch.
  static SimklTmdbClient instance = SimklTmdbClient();

  final SimklTmdbFetch _fetch;
  final String Function() _language;
  final String _host;
  final SimklTmdbParse _parse;
  final DateTime Function() _now;

  /// Paths asked again with `force` this run: their saved copies are older than that.
  final Set<String> _refreshed = {};
  bool _listsRefreshed = false;

  // Insertion-ordered: a read moves the entry last ([_touch]), [_trim] drops the first ones.
  final LinkedHashMap<String, Object> _done = LinkedHashMap();
  final Map<String, Future<Object?>> _running = {};
  final LinkedHashMap<String, SimklTmdbPerson> _people = LinkedHashMap();
  final LinkedHashMap<String, _TitleEntry> _titles = LinkedHashMap();
  final Map<String, Future<SimklTmdbTitle?>> _runningTitles = {};
  final Map<int, MetaArt> _art = {};

  /// Number of network requests made (tests).
  @visibleForTesting
  int requests = 0;

  static final http.Client _client = http.Client();

  static Future<http.Response> _defaultFetch(Uri uri) => _client.get(uri).timeout(const Duration(seconds: 15));

  String get language => _language();

  /// The raw JSON of `/tmdb/person/{id}`.
  Future<Map<String, Object?>?> personJson(int id) => _map('/tmdb/person/$id');

  /// The person [id], null when the API does not answer or TMDB has no such person.
  Future<SimklTmdbPerson?> person(int id) async {
    final lang = language;
    final key = '$id:$lang';
    final known = _touch(_people, key);
    if (known != null) return known;
    final json = await _map('/tmdb/person/$id');
    final person = SimklTmdbPerson.fromJson(json, language: lang);
    if (person != null) {
      _people[key] = person;
      _trim(_people, maxTitles);
    }
    return person;
  }

  /// The person when it is already loaded this session (no request).
  SimklTmdbPerson? peekPerson(int id) => _people['$id:$language'];

  /// The raw JSON of `/tmdb/movie/{id}` (asked again when only the parsed [title] is kept).
  Future<Map<String, Object?>?> movie(int id) => _map('/tmdb/movie/$id');

  /// The raw JSON of `/tmdb/tv/{id}`. Once the show was loaded through [title], this is only
  /// its seasons part (what [SimklTmdbShowSeasons.fromJson] reads), without a new request.
  Future<Map<String, Object?>?> tv(int id) {
    final seasons = _touch(_titles, _titleKey('/tmdb/tv/$id'))?.seasons;
    if (seasons != null) return Future.value(seasons);
    return _map('/tmdb/tv/$id');
  }

  Future<Map<String, Object?>?> season(int tvId, int number) => _map('/tmdb/tv/$tvId/season/$number');

  /// Page [page] (from 1) of the TMDB list [feed]; null when the API does not answer.
  Future<SimklTmdbPage?> feed(SimklTmdbFeed feed, {int page = 1}) async {
    final json = await _map('/tmdb/list/${feed.api}', query: {'page': '$page'});
    return SimklTmdbPage.fromJson(json, fallbackType: feed.type);
  }

  /// Page [page] of the TMDB people matching [query]; an empty query gives an empty page
  /// without a request, a failure gives null.
  Future<SimklTmdbPage?> searchPeople(String query, {int page = 1}) async {
    final q = query.trim();
    if (q.isEmpty) return SimklTmdbPage.empty;
    final json = await _map('/tmdb/search/person', query: {'q': q, 'page': '$page'});
    return SimklTmdbPage.fromJson(json, fallbackType: SimklTmdbItemType.person);
  }

  /// Cast and crew of a movie (`credits`) or a show (`aggregate_credits`); null on failure.
  /// Those of a title already loaded through [title] need no request.
  Future<SimklTmdbCredits?> credits(int tmdbId, {required bool isTv}) async {
    final target = SimklTmdbTarget(tmdbId, isTv: isTv);
    final key = _titleKey(target.path);
    final known = _touch(_titles, key)?.title ?? await _runningTitles[key];
    if (known != null) return known.credits;
    final json = await _map(target.path);
    return json == null ? null : SimklTmdbCredits.fromJson(json);
  }

  String _titleKey(String path) => '$path:$language';

  /// The TMDB movie or show of a title page (the whole bundle, decoded and parsed off the UI
  /// isolate once per language); null when the API does not answer or TMDB has no such entry.
  /// [force] asks again (pull to refresh).
  Future<SimklTmdbTitle?> title(SimklTmdbTarget target, {bool force = false}) {
    final key = _titleKey(target.path);
    if (force) {
      _titles.remove(key);
      _done.removeWhere((k, _) => k.startsWith('${target.path}?'));
      _refreshed.add(target.path);
    }
    final known = _touch(_titles, key)?.title;
    if (known != null) return Future.value(known);
    final running = _runningTitles[key];
    if (running != null) return running;
    final future = _loadTitle(target, key).whenComplete(() {
      _runningTitles.remove(key);
    });
    _runningTitles[key] = future;
    return future;
  }

  Future<SimklTmdbTitle?> _loadTitle(SimklTmdbTarget target, String key) async {
    final lang = language;
    // Already fetched raw (a seasons page opened first): parse that map, no request.
    final raw = _done['${target.path}?${Uri(queryParameters: {'lang': lang}).query}'];
    _TitleEntry? entry;
    try {
      final diskKey = _diskKey(target.path, {'lang': lang});
      final saved = raw != null || _refreshed.contains(target.path)
          ? null
          : await SimklStore.readText(diskKey, maxAge: savedFor, now: _now());
      if (raw != null) {
        entry = await _parse(_mapJob(raw, target.isTv));
      } else if (saved != null) {
        entry = await _parse(_textJob(saved, target.isTv));
      } else {
        final bytes = await _bytes(Uri.https(_host, target.path, {'lang': lang}));
        if (bytes == null) return null;
        final (parsed, text) = await _parse(_bundleJob(bytes, target.isTv));
        entry = parsed;
        // The bundle as the API sent it, read again after a restart.
        if (entry != null) unawaited(SimklStore.write(diskKey, text, maxAge: savedFor, now: _now()));
      }
    } catch (e) {
      if (kDebugMode) debugPrint('SimklTmdbClient: ${target.path}: $e');
      return null;
    }
    if (entry == null) return null;
    _titles[key] = entry;
    _trim(_titles, maxTitles);
    return entry.title;
  }

  /// The title when it is already loaded this session (no request).
  SimklTmdbTitle? peekTitle(SimklTmdbTarget target) => _titles[_titleKey(target.path)]?.title;

  /// Logos and banner of the Simkl title [simklId] (`/art/simkl/{id}`); empty when the API has
  /// none or does not answer (a failure is asked again next time). [force] asks again.
  Future<MetaArt> art(int simklId, {bool force = false}) async {
    if (force) {
      _art.remove(simklId);
      _done.removeWhere((k, _) => k.startsWith('/art/simkl/$simklId?'));
      _refreshed.add('/art/simkl/$simklId');
    }
    final known = _art[simklId];
    if (known != null) return known;
    final json = await _map('/art/simkl/$simklId');
    if (json == null) return MetaArt.empty;
    final art = MetaArt.fromJson(json);
    _art[simklId] = art;
    return art;
  }

  /// The art when it is already loaded this session (no request).
  MetaArt? peekArt(int simklId) => _art[simklId];

  /// Forgets the pages of the TMDB lists and of the people search (pull to refresh), keeping
  /// the titles and people already loaded.
  void forgetLists() {
    _done.removeWhere((key, _) => key.startsWith('/tmdb/list/') || key.startsWith('/tmdb/search/'));
    _listsRefreshed = true;
  }

  /// Forgets every answer (sign-out, memory pressure, tests).
  void clear() {
    _done.clear();
    _people.clear();
    _titles.clear();
    _art.clear();
  }

  Future<Map<String, Object?>?> _map(String path, {Map<String, String> query = const {}}) async {
    final body = await _get(path, query: query);
    return body is Map ? body.cast<String, Object?>() : null;
  }

  Future<Object?> _get(String path, {Map<String, String> query = const {}}) {
    final lang = language;
    final params = {...query, 'lang': lang};
    final key = '$path?${Uri(queryParameters: params).query}';
    final done = _touch(_done, key);
    if (done != null) return Future<Object?>.value(done);
    final running = _running[key];
    if (running != null) return running;
    final future = _loadSaved(path, params).then((value) {
      if (value != null) {
        _done[key] = value;
        _trim(_done, maxAnswers);
      }
      return value;
    }).whenComplete(() {
      _running.remove(key); // a block: returning the removed future would wait on itself
    });
    _running[key] = future;
    return future;
  }

  /// Key of the saved answer of [path] with [params] (the language among them).
  static String _diskKey(String path, Map<String, String> params) =>
      '${SimklStore.prefix}tmdb:$path?${Uri(queryParameters: params).query}';

  /// The saved answer of [path] when young enough, else the network's, saved. The people search
  /// is never saved.
  Future<Object?> _loadSaved(String path, Map<String, String> params) async {
    final list = path.startsWith('/tmdb/list/');
    final saves = !path.startsWith('/tmdb/search/');
    final maxAge = list ? listsSavedFor : savedFor;
    final key = _diskKey(path, params);
    final refreshed = list ? _listsRefreshed : _refreshed.contains(path);
    if (saves && !refreshed) {
      final saved = await SimklStore.readText(key, maxAge: maxAge, now: _now());
      if (saved != null) {
        final value = await _decodeText(saved, Uri(path: path));
        if (value != null) return value;
      }
    }
    final bytes = await _bytes(Uri.https(_host, path, params));
    if (bytes == null) return null;
    final String text;
    try {
      text = utf8.decode(bytes);
    } catch (e) {
      if (kDebugMode) debugPrint('SimklTmdbClient: $path: $e');
      return null;
    }
    final value = await _decodeText(text, Uri(path: path));
    if (value != null && saves) unawaited(SimklStore.write(key, text, maxAge: maxAge, now: _now()));
    return value;
  }

  Future<Object?> _decodeText(String text, Uri uri) async {
    try {
      // A person with a long filmography is a few hundred kB: decode it off the UI isolate.
      return text.length > 128 * 1024 ? await compute(_decode, text) : _decode(text);
    } catch (e) {
      if (kDebugMode) debugPrint('SimklTmdbClient: $uri: $e');
      return null;
    }
  }

  /// The body of a 200 answer, null otherwise.
  Future<Uint8List?> _bytes(Uri uri) async {
    requests++;
    try {
      final res = await _fetch(uri);
      return res.statusCode == 200 ? res.bodyBytes : null;
    } catch (e) {
      if (kDebugMode) debugPrint('SimklTmdbClient: $uri: $e');
      return null;
    }
  }

  /// The value of [key], moved last so that [_trim] drops it last.
  static V? _touch<V>(LinkedHashMap<String, V> map, String key) {
    final value = map.remove(key);
    if (value != null) map[key] = value;
    return value;
  }

  static void _trim(LinkedHashMap<String, Object> map, int max) {
    while (map.length > max) {
      map.remove(map.keys.first);
    }
  }
}

Object? _decode(String body) => jsonDecode(body);

/// A parsed title bundle: the title, and for a show the few keys of its seasons ([tv]).
typedef _TitleEntry = ({SimklTmdbTitle title, Map<String, Object?>? seasons});

// The jobs are built here, at the top level, so that the closure sent to the isolate holds
// nothing but its arguments.

/// Decodes and parses the bundle, and gives its text back to be saved.
(_TitleEntry?, String) Function() _bundleJob(Uint8List bytes, bool isTv) => () {
      final text = utf8.decode(bytes);
      return (_entry(jsonDecode(text), isTv), text);
    };

/// Parses a saved bundle.
_TitleEntry? Function() _textJob(String text, bool isTv) => () => _entry(jsonDecode(text), isTv);

_TitleEntry? Function() _mapJob(Object raw, bool isTv) => () => _entry(raw, isTv);

/// The keys of a show that [SimklTmdbShowSeasons.fromJson] reads.
const _seasonKeys = {
  'id', 'name', 'original_name', 'poster_path', 'seasons', 'external_ids', //
  'last_episode_to_air', 'next_episode_to_air',
};

_TitleEntry? _entry(Object? json, bool isTv) {
  final title = SimklTmdbTitle.fromJson(json, isTv: isTv);
  if (title == null) return null;
  final seasons = isTv && json is Map
      ? <String, Object?>{for (final k in _seasonKeys) if (json.containsKey(k)) k: json[k]}
      : null;
  return (title: title, seasons: seasons);
}
