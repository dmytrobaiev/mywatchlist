import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/services/api/SimKl/scrapper/simkl_page_parser.dart';
import 'package:mywatchlist/services/api/SimKl/scrapper/simkl_web_client.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_client.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_detail_models.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_store.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_title_language.dart';

/// Simkl has no title with this id (`GET /{tv|anime|movies}/{id}` answered `[]`).
class SimklTitleNotFound implements Exception {
  final int simklId;
  const SimklTitleNotFound(this.simklId);

  @override
  String toString() => 'SimklTitleNotFound($simklId)';
}

/// Runs [parse] on [input] off the UI isolate (`compute` by default; tests may run inline).
typedef SimklParseRunner = Future<R> Function<Q, R>(R Function(Q input) parse, Q input);

Future<R> _computeRunner<Q, R>(R Function(Q input) parse, Q input) => compute(parse, input);

/// Everything the native Simkl title page reads, read-only:
/// - the record (`GET /{tv|anime|movies}/{id}`) and the episodes (`GET /{tv|anime}/episodes/{id}`,
///   none for a movie) through
///   [SimklClient] (Cloudflare-cached by Simkl, not counted against the quota);
/// - the title page, its `reviews/`, `comments/`, `memos/` sub-pages and its episode pages from
///   simkl.com through [SimklWebClient] (desktop User-Agent, one request per second), parsed off the UI isolate.
///
/// Answers are kept in memory for [ttl] (the last [maxEntries] of each kind) and concurrent
/// asks for the same thing share one request. They are also saved for [ttl] in the app's
/// database ([SimklStore], the raw JSON and the pages without their scripts, under the same
/// keys), so a title opened again after a restart asks nothing while its copy is that young.
class SimklDetailService {
  SimklDetailService({
    SimklClient? client,
    SimklWebClient? web,
    SimklParseRunner? runner,
    DateTime Function()? now,
    this.ttl = const Duration(minutes: 30),
    this.maxEntries = 24,
  })  : _client = client ?? SimklClient.instance,
        _web = web ?? SimklWebClient.instance,
        _run = runner ?? _computeRunner,
        _now = now ?? DateTime.now;

  static SimklDetailService instance = SimklDetailService();

  final SimklClient _client;
  final SimklWebClient _web;
  final SimklParseRunner _run;
  final DateTime Function() _now;
  final Duration ttl;
  final int maxEntries;

  final LinkedHashMap<String, _Kept> _kept = LinkedHashMap();
  final Map<String, Future<Object?>> _inflight = {};

  /// The kept answer of [key] while fresh, without asking (null when absent or stale).
  T? peek<T>(String key) {
    final k = _kept[key];
    if (k == null || _now().difference(k.at) > ttl) return null;
    final v = k.value;
    return v is T ? v : null;
  }

  /// [key] from memory, else from the saved copy younger than [ttl] ([fromText] reads it), else
  /// from [fetch], whose text (JSON, or the page without its scripts) is then saved.
  Future<T> _cached<T>(
    String key,
    int id,
    Future<(T, String?)> Function() fetch,
    Future<T> Function(String text) fromText, {
    bool force = false,
  }) {
    if (!force) {
      final k = _kept[key];
      if (k != null && _now().difference(k.at) <= ttl && k.value is T) {
        _kept.remove(key);
        _kept[key] = k; // most recent last
        return Future.value(k.value as T);
      }
      final running = _inflight[key];
      if (running != null) return running.then((v) => v as T);
    }
    final useDisk = !force && !_refreshed.contains(id);
    if (force) _refreshed.add(id);
    final future = _load(key, fetch, fromText, useDisk).then((loaded) {
      _kept.remove(key);
      _kept[key] = _Kept(loaded.$1, loaded.$2);
      while (_kept.length > maxEntries * 6) {
        _kept.remove(_kept.keys.first);
      }
      return loaded.$1;
    });
    _inflight[key] = future;
    future.whenComplete(() {
      if (identical(_inflight[key], future)) _inflight.remove(key);
    }).ignore();
    return future;
  }

  Future<(T, DateTime)> _load<T>(
    String key,
    Future<(T, String?)> Function() fetch,
    Future<T> Function(String text) fromText,
    bool useDisk,
  ) async {
    final diskKey = '${SimklStore.prefix}title:$key';
    if (useDisk) {
      final saved = await SimklStore.read(diskKey, maxAge: ttl, now: _now());
      if (saved != null) {
        try {
          return (await fromText(saved.payload), saved.fetchedAt);
        } catch (_) {
          // an unreadable copy: asked again
        }
      }
    }
    final (value, text) = await fetch();
    if (text != null) unawaited(SimklStore.write(diskKey, text, maxAge: ttl, now: _now()));
    return (value, _now());
  }

  /// Titles refreshed this run: their saved copies are older than what was asked since.
  final Set<int> _refreshed = {};

  /// Drops everything kept for [simklId] (pull to refresh); its saved copies are not read again
  /// this run.
  void invalidate(int simklId) {
    _kept.removeWhere((k, _) => k.endsWith(':$simklId'));
    _refreshed.add(simklId);
  }

  /// The record is titled for the profile's language: each language has its own entry.
  static String titleKey(int id, [SimklKind kind = SimklKind.anime, SimklTitleLanguage? lang]) =>
      '${kind.name}:title:${(lang ?? SimklTitlePreference.language).name}:$id';
  static String episodesKey(int id, [SimklKind kind = SimklKind.anime]) => '${kind.name}:episodes:$id';
  static String pageKey(int id, [SimklKind kind = SimklKind.anime]) => '${kind.name}:page:$id';
  static String reviewsKey(int id, [SimklKind kind = SimklKind.anime]) => '${kind.name}:reviews:$id';
  static String commentsKey(int id, [SimklKind kind = SimklKind.anime]) => '${kind.name}:comments:$id';
  static String memosKey(int id, [SimklKind kind = SimklKind.anime]) => '${kind.name}:memos:$id';
  static String episodePageKey(int id, SimklEpisode e, [SimklKind kind = SimklKind.anime]) =>
      '${kind.name}:episode:${e.season ?? '-'}x${e.number}:$id';

  /// `https://simkl.com/{tv|anime|movies}/{id}/{slug}` (no trailing slash: that form redirects).
  static String pageUrl(int id, String? slug, [SimklKind kind = SimklKind.anime]) => kind.pageUrl(id, slug);

  static String subPageUrl(int id, String? slug, String sub, [SimklKind kind = SimklKind.anime]) =>
      '${pageUrl(id, slug, kind)}/$sub/';

  /// The page of episode [e] on simkl.com: `…/season-{s}/episode-{n}/` for a show,
  /// `…/episode-{n}/` for an anime; the title page itself for a special or an unnumbered one.
  static String episodeUrl(int id, String? slug, SimklEpisode e, [SimklKind kind = SimklKind.anime]) {
    final base = pageUrl(id, slug, kind);
    final n = e.number;
    if (n == null || e.isSpecial) return base;
    return e.season != null ? '$base/season-${e.season}/episode-$n/' : '$base/episode-$n/';
  }

  /// The full record. Throws [SimklTitleNotFound] for an unknown id.
  Future<SimklTitle> title(int id, {SimklKind kind = SimklKind.anime, bool force = false}) {
    final lang = SimklTitlePreference.language;
    SimklTitle parse(Object? data) {
      final title = SimklTitle.fromJson(data, fallbackId: id, language: lang, kind: kind);
      if (title == null) throw SimklTitleNotFound(id);
      return title;
    }

    return _cached(titleKey(id, kind, lang), id, () async {
      final data = await _client.getPublic('/${kind.api}/$id');
      return (parse(data), jsonEncode(data));
    }, (text) async => parse(await SimklStore.decode(text)), force: force);
  }

  /// The episodes and specials, in Simkl's order (a movie has none).
  Future<List<SimklEpisode>> episodes(int id, {SimklKind kind = SimklKind.anime, bool force = false}) {
    if (!kind.hasEpisodes) return Future.value(const <SimklEpisode>[]);
    return _cached(episodesKey(id, kind), id, () async {
      final data = await _client.getPublic('/${kind.api}/episodes/$id');
      return (SimklEpisode.listFrom(data), await SimklStore.encode(data));
    }, (text) async => SimklEpisode.listFrom(await SimklStore.decode(text)), force: force);
  }

  /// A simkl.com page: read, stripped of its scripts and styles and parsed off the UI isolate;
  /// the stripped page is what is saved.
  Future<T> _page<T>(String key, int id, String url, T Function(String html) parse, bool force) =>
      _cached<T>(key, id, () async {
        final html = await _web.page(url);
        final (T, String) done = await _run(_pageJob<T>, (html: html, parse: parse));
        return done;
      }, (text) => _run(parse, text), force: force);

  /// Watchers, counters, first reviews, tags and links of the title page.
  Future<SimklTitlePage> page(int id, String? slug, {SimklKind kind = SimklKind.anime, bool force = false}) =>
      _page(pageKey(id, kind), id, pageUrl(id, slug, kind), parseSimklTitlePage, force);

  /// Every review (null when the page no longer has the review markup).
  Future<SimklReviews?> reviews(int id, String? slug, {SimklKind kind = SimklKind.anime, bool force = false}) =>
      _page(reviewsKey(id, kind), id, subPageUrl(id, slug, 'reviews', kind), parseSimklReviews, force);

  /// Comments with their replies (null when the markup is not recognised).
  Future<List<SimklComment>?> comments(int id, String? slug, {SimklKind kind = SimklKind.anime, bool force = false}) =>
      _page(commentsKey(id, kind), id, subPageUrl(id, slug, 'comments', kind), parseSimklComments, force);

  /// What the episode page adds to the API's episode [e] (null when the markup is not
  /// recognised, or for a special, which has no page of its own).
  Future<SimklEpisodePage?> episodePage(int id, String? slug, SimklEpisode e,
      {SimklKind kind = SimklKind.anime, bool force = false}) {
    if (e.number == null || e.isSpecial) return Future.value(null);
    return _page(episodePageKey(id, e, kind), id, episodeUrl(id, slug, e, kind), parseSimklEpisodePage, force);
  }

  /// Members' memos (null when the markup is not recognised).
  Future<List<SimklMemo>?> memos(int id, String? slug, {SimklKind kind = SimklKind.anime, bool force = false}) =>
      _page(memosKey(id, kind), id, subPageUrl(id, slug, 'memos', kind), parseSimklMemos, force);
}

/// Parses a simkl.com page once stripped, and gives the stripped page back to be saved.
(T, String) _pageJob<T>(({String html, T Function(String html) parse}) input) {
  final compact = compactSimklHtml(input.html);
  return (input.parse(compact), compact);
}

final RegExp _scripts = RegExp(r'<script\b[^>]*>[\s\S]*?</script\s*>', caseSensitive: false);
final RegExp _styles = RegExp(r'<style\b[^>]*>[\s\S]*?</style\s*>', caseSensitive: false);
final RegExp _comments = RegExp(r'<!--[\s\S]*?-->');

/// A simkl.com page without its scripts, styles and comments: what the parsers read (they never
/// look at those), a fraction of the size to save.
@visibleForTesting
String compactSimklHtml(String html) =>
    html.replaceAll(_scripts, '').replaceAll(_styles, '').replaceAll(_comments, '');

class _Kept {
  final Object? value;
  final DateTime at;
  const _Kept(this.value, this.at);
}
