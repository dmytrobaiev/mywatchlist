import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'package:mywatchlist/services/api/SimKl/simkl_http.dart';
import 'simkl_browser_page.dart';

/// simkl.com answered something other than a page (403 Cloudflare challenge, 404, 5xx).
class SimklPageUnavailable implements Exception {
  final int statusCode;
  const SimklPageUnavailable(this.statusCode);

  @override
  String toString() => 'SimklPageUnavailable($statusCode)';
}

/// Plain GET of a page; tests pass a fake.
typedef SimklPageGet = Future<http.Response> Function(Uri uri, Map<String, String> headers);

/// Read of a page through a real browser, used once Cloudflare challenges the plain client.
typedef SimklBrowserGet = Future<SimklBrowserAnswer> Function(Uri uri, Duration timeout);

/// Anonymous reads of simkl.com's public title pages (allowed by its robots.txt: title pages,
/// their `reviews/`, `comments/`, `memos/` sub-pages and their episode pages). Desktop
/// User-Agent (the parsers read the desktop markup), at most one request per [spacing] for the whole app, nothing written.
///
/// Cloudflare answers the plain client with a challenge (403) it cannot solve: the page is then
/// read through [SimklBrowserPage], and every later page too for the rest of the session.
class SimklWebClient {
  SimklWebClient({
    SimklPageGet? get,
    SimklBrowserGet? browser,
    this.spacing = const Duration(seconds: 1),
    this.timeout = const Duration(seconds: 20),
    DateTime Function()? now,
    Future<void> Function(Duration)? sleep,
  })  : _get = get ?? _defaultGet,
        _browser = browser ?? (get == null && _hasWebView ? _defaultBrowser : null),
        _now = now ?? DateTime.now,
        _sleep = sleep ?? ((d) => Future<void>.delayed(d));

  static SimklWebClient instance = SimklWebClient();

  static const String userAgent = 'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36';

  final SimklPageGet _get;
  final SimklBrowserGet? _browser;

  /// Cloudflare challenged the plain client: go straight to the browser.
  bool _challenged = false;

  static bool get _hasWebView =>
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  static SimklBrowserPage? _page;

  static Future<SimklBrowserAnswer> _defaultBrowser(Uri uri, Duration timeout) =>
      (_page ??= SimklBrowserPage(userAgent: userAgent)).get(uri, timeout: timeout);
  final Duration spacing;
  final Duration timeout;
  final DateTime Function() _now;
  final Future<void> Function(Duration) _sleep;

  /// When the next request may start; requests queue behind each other.
  DateTime? _nextSlot;

  static Future<http.Response> _defaultGet(Uri uri, Map<String, String> headers) =>
      SimklHttp.get(uri, headers, timeout: const Duration(seconds: 25));

  Future<void> _waitTurn() async {
    final now = _now();
    final slot = _nextSlot;
    final start = slot == null || slot.isBefore(now) ? now : slot;
    _nextSlot = start.add(spacing);
    final wait = start.difference(now);
    if (wait > Duration.zero) await _sleep(wait);
  }

  /// The HTML of [url]; throws [SimklPageUnavailable] on a non-2xx answer.
  Future<String> page(String url) async {
    await _waitTurn();
    final uri = Uri.parse(url);
    final browser = _browser;
    if (!_challenged || browser == null) {
      final response = await _get(uri, const {
        'User-Agent': userAgent,
        'Accept': 'text/html,application/xhtml+xml',
        'Accept-Language': 'en-US,en;q=0.8',
      }).timeout(timeout);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return utf8.decode(response.bodyBytes, allowMalformed: true);
      }
      if (response.statusCode != 403 || browser == null) throw SimklPageUnavailable(response.statusCode);
      _challenged = true;
    }
    // The browser may first wait for Cloudflare's challenge: give it its own, longer budget.
    final answer = await browser(uri, timeout);
    if (answer.statusCode < 200 || answer.statusCode >= 300) throw SimklPageUnavailable(answer.statusCode);
    return answer.body;
  }
}
