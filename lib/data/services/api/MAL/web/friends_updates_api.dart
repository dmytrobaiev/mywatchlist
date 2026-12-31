import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:html/parser.dart' as html;
import 'package:http/http.dart' as http;
import 'package:mwl_commons/mwl_commons.dart' show ContentUpdateHtml, ContentUpdatesHtml, PageParsers;
import 'package:mywatchlist/data/services/api/MAL/web/mal_web_client.dart';
import 'package:mywatchlist/data/cache/session_memo.dart';

/// Which members of the stats page's "Recently Updated By" table are listed.
enum FriendsSource {
  /// "My Friends": the default page of a signed-in viewer.
  friends(''),

  /// "My Top Friends" (`?m=top`).
  top('?m=top');

  final String query;
  const FriendsSource(this.query);
}

/// The friends' rows of one title, read from MAL's own stats page with the website session.
@immutable
class FriendsUpdates {
  final List<ContentUpdateHtml> updates;

  /// MAL printed its "My Friends" tab: the page was served to a signed-in viewer.
  final bool signedIn;

  const FriendsUpdates({this.updates = const [], this.signedIn = false});
}

/// The rows of a stats page read for a signed-in viewer. [signedIn] is true when the page
/// has the "My Top Friends | My Friends | All Members" header (absent without a session). Never throws.
FriendsUpdates parseFriendsUpdates(String raw, {DateTime? now}) {
  final doc = html.parse(raw);
  // The current tab is plain text, the others links: look at the tabs header's text.
  final header = doc.querySelectorAll('span').where((e) => e.text.contains('All Members'));
  final signedIn = header.any((e) => e.text.contains('My Friends') && e.text.contains('My Top Friends'));
  // Live header cells are links, which the shared row parser would read as a member
  // called "Member": drop the header row first.
  for (final row in doc.querySelectorAll('table.table-recently-updated tr')) {
    if (row.querySelector('td.fw-b') != null) row.remove();
  }
  final page = PageParsers.parseRecentUpdates(doc, now: now);
  return FriendsUpdates(updates: page.updates, signedIn: signedIn);
}

final RegExp _updatesTableOpenRe = RegExp(
  r'<table\b[^>]*table-recently-updated[^>]*>',
  caseSensitive: false,
);
final RegExp _tableTagRe = RegExp(r'</?table\b[^>]*>', caseSensitive: false);
final RegExp _nextPageLinkRe = RegExp(
  r'<a\b[^>]*show=[^>]*>(?:(?!</a>).)*?Next Page(?:(?!</a>).)*?</a>',
  caseSensitive: false,
  dotAll: true,
);
final RegExp _csrfMetaRe = RegExp(
  r'''<meta\b[^>]*name\s*=\s*['"]csrf_token['"]''',
  caseSensitive: false,
);
final RegExp _titleTagRe = RegExp(
  r'<title[^>]*>(.*?)</title>',
  caseSensitive: false,
  dotAll: true,
);

/// True when [raw] contains recognizable MyAnimeList statistics page markers
/// (`csrf_token` meta or a MAL statistics `<title>`), distinguishing a genuine
/// empty updates page from an anti-bot or challenge 200 response.
@visibleForTesting
bool hasMalStatsMarkers(String raw) {
  if (_csrfMetaRe.hasMatch(raw)) return true;
  final titleMatch = _titleTagRe.firstMatch(raw);
  final title = titleMatch?.group(1)?.toLowerCase() ?? '';
  return title.contains('statistics') && title.contains('myanimelist');
}

/// Extracts only the `table.table-recently-updated` block (plus the pagination
/// "Next Page" anchor when present) so `compute()` copies and parses ~45 KB
/// instead of the full ~150 KB MAL stats page.
///
/// Returns `null` when the page is a valid MAL statistics page with no updates
/// table (genuine empty state). Throws [FormatException] when neither the table
/// nor MAL statistics markers are present (e.g. an anti-bot/challenge page).
@visibleForTesting
String? extractUpdatesTableHtml(String raw) {
  final open = _updatesTableOpenRe.firstMatch(raw);
  if (open == null) {
    if (hasMalStatsMarkers(raw)) return null;
    throw const FormatException('MAL stats page missing updates table and markers');
  }
  var depth = 0;
  var end = raw.length;
  for (final m in _tableTagRe.allMatches(raw, open.start)) {
    final tag = m.group(0)!;
    if (tag.startsWith('</')) {
      depth--;
      if (depth <= 0) {
        end = m.end;
        break;
      }
    } else {
      depth++;
    }
  }
  final tableHtml = raw.substring(open.start, end);
  final nextLink = _nextPageLinkRe.firstMatch(raw)?.group(0);
  return nextLink == null ? tableHtml : '$tableHtml$nextLink';
}

ContentUpdatesHtml _parseSnippet(String snippet, {DateTime? now}) {
  final doc = html.parse(snippet);
  for (final row in doc.querySelectorAll('table.table-recently-updated tr')) {
    if (row.querySelector('td.fw-b') != null) row.remove();
  }
  return PageParsers.parseRecentUpdates(doc, now: now);
}

/// Every member's rows of a stats page (`?m=all`), the header row skipped as in
/// [parseFriendsUpdates]; [ContentUpdatesHtml.hasNextPage] follows MAL's "Next Page" link.
/// Throws [FormatException] on blocked/anti-bot pages lacking MAL stats markers.
ContentUpdatesHtml parseAllUpdates(String raw, {DateTime? now}) {
  final snippet = extractUpdatesTableHtml(raw);
  if (snippet == null) return const ContentUpdatesHtml();
  return _parseSnippet(snippet, now: now);
}

ContentUpdatesHtml _parseAllUpdatesSnippet((String, DateTime?) input) =>
    _parseSnippet(input.$1, now: input.$2);

/// Friends' list updates of a title (anime or manga), `GET /{category}/{id}/_/stats` with
/// the website session, and public all-members updates via plain unqueued HTTP.
class FriendsUpdatesApi {
  FriendsUpdatesApi({MalWebClient? client, http.Client? publicClient})
      : _client = client,
        _publicClient = publicClient;

  final MalWebClient? _client;
  final http.Client? _publicClient;
  MalWebClient get _web => _client ?? MalWebClient.instance;

  /// Desktop browser headers matching `MalEpisodesPage._fetch` (no cookies).
  static const Map<String, String> publicHeaders = {
    'User-Agent': 'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36',
    'Accept-Language': 'en-US,en;q=0.9',
  };

  /// Timeout applied to each individual stats page HTTP request.
  @visibleForTesting
  static Duration requestTimeout = const Duration(seconds: 15);

  /// Delay before the single retry on 429, 503, or transient network errors.
  @visibleForTesting
  static Duration retryDelay = const Duration(milliseconds: 400);

  /// Optional override for public `?m=all` GET requests in tests.
  @visibleForTesting
  static Future<http.Response> Function(Uri url, Map<String, String> headers)?
      publicGet;

  /// Parse inline on the calling isolate in tests.
  @visibleForTesting
  static bool parseInline = false;

  /// Restores test overrides.
  @visibleForTesting
  static void resetTesting() {
    requestTimeout = const Duration(seconds: 15);
    retryDelay = const Duration(milliseconds: 400);
    publicGet = null;
    parseInline = false;
  }

  static bool _isRetryableStatus(int statusCode) =>
      statusCode == 429 || statusCode == 503;

  static Future<http.Response> _withSingleRetry(
      Future<http.Response> Function() request) async {
    Future<void> pause() => retryDelay > Duration.zero
        ? Future<void>.delayed(retryDelay)
        : Future<void>.value();
    try {
      final first = await request();
      if (!_isRetryableStatus(first.statusCode)) return first;
      await pause();
      return await request();
    } on SocketException {
      await pause();
      return await request();
    } on http.ClientException {
      await pause();
      return await request();
    } on TimeoutException {
      await pause();
      return await request();
    }
  }

  /// True when a MAL website session is connected.
  Future<bool> get hasSession async {
    final session = _web.session;
    await session.ensureLoaded();
    return session.isConnected;
  }

  /// What the stats pages gave this session, by title and view: a title opened again shows
  /// the rows without asking MAL. Ages ("3 hours ago") are counted when the page is read.
  static final SessionMemo<FriendsUpdates> friendsMemo =
      SessionMemo(keepFor: const Duration(minutes: 10), isComplete: (v) => v.signedIn);
  static final SessionMemo<ContentUpdatesHtml> allMemo =
      SessionMemo(keepFor: const Duration(minutes: 10));

  /// [fetch] through [friendsMemo]. A page MAL gave to a signed-out viewer is not kept.
  Future<FriendsUpdates> cached(String category, int id, FriendsSource source) =>
      friendsMemo.get('$category:$id:${source.name}', () => fetch(category, id, source));

  /// [fetchAll] through [allMemo].
  Future<ContentUpdatesHtml> cachedAll(String category, int id, {int page = 1}) =>
      allMemo.get('$category:$id:$page', () => fetchAll(category, id, page: page));

  /// Throws [MalWebNoSession] without a session and [MalWebSessionExpired] when MAL
  /// refuses it; a page without the friends tabs gives [FriendsUpdates.signedIn] false.
  /// Retries once on 429, 503, or transient network errors.
  Future<FriendsUpdates> fetch(String category, int id, FriendsSource source, {DateTime? now}) async {
    if (!await hasSession) throw const MalWebNoSession();
    final kind = category == 'manga' ? 'manga' : 'anime';
    final response = await _withSingleRetry(
      () => _web.get('/$kind/$id/_/stats${source.query}').timeout(requestTimeout),
    );
    if (response.statusCode != 200) {
      throw MalWebActionFailed(statusCode: response.statusCode);
    }
    return parseFriendsUpdates(response.body, now: now);
  }

  /// Rows per page of MAL's "Recently Updated By" table.
  static const int allPageSize = 75;

  /// Every member's latest updates of a title, page [page] (1 based, [allPageSize] rows):
  /// `GET /{category}/{id}/_/stats?m=all[&show=N]`.
  ///
  /// Uses a plain unqueued HTTP GET with desktop headers and no cookies so it never
  /// waits behind `MalWebClient`'s serialized session queue or fails on stale cookies.
  /// Retries once on 429, 503, or transient network errors, validates page markers
  /// against anti-bot responses, and slices only the updates table before `compute()`.
  Future<ContentUpdatesHtml> fetchAll(String category, int id, {int page = 1, DateTime? now}) async {
    final kind = category == 'manga' ? 'manga' : 'anime';
    final show = page > 1 ? '&show=${(page - 1) * allPageSize}' : '';
    final path = '/$kind/$id/_/stats?m=all$show';
    final uri = Uri.parse('https://myanimelist.net$path');

    final response = await _withSingleRetry(() {
      final Future<http.Response> future;
      if (_publicClient != null) {
        future = _publicClient.get(uri, headers: publicHeaders);
      } else if (publicGet != null) {
        future = publicGet!(uri, publicHeaders);
      } else if (_client != null) {
        future = _client.get(path);
      } else {
        future = http.get(uri, headers: publicHeaders);
      }
      return future.timeout(requestTimeout);
    });
    if (response.statusCode != 200) {
      throw MalWebActionFailed(statusCode: response.statusCode);
    }
    final snippet = extractUpdatesTableHtml(response.body);
    if (snippet == null) return const ContentUpdatesHtml();
    return parseInline
        ? _parseSnippet(snippet, now: now)
        : compute(_parseAllUpdatesSnippet, (snippet, now));
  }
}
