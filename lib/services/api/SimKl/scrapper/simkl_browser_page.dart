import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// One page read through the browser: its HTTP status and its raw HTML.
class SimklBrowserAnswer {
  final int statusCode;
  final String body;
  const SimklBrowserAnswer(this.statusCode, this.body);
}

/// Reads simkl.com pages through an invisible WebView.
///
/// Cloudflare answers the app's plain HTTP client with a "Just a moment..." challenge (403),
/// which only a real browser solves. The WebView opens the first page, lets Cloudflare's script
/// run until the challenge is gone, then reads every page with a same-origin `fetch()`, so the
/// parsers get the server's raw markup (not the DOM after simkl.com's own scripts ran).
/// The WebView never leaves simkl.com and nothing is written.
class SimklBrowserPage {
  SimklBrowserPage({
    required this.userAgent,
    this.challengeTimeout = const Duration(seconds: 30),
    this.blockedFor = const Duration(minutes: 10),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  static const String host = 'simkl.com';
  static const String _channel = 'MwlSimklFetch';
  static const String _challengeTitle = 'Just a moment';

  final String userAgent;
  final Duration challengeTimeout;

  /// After a challenge that did not pass, how long pages are refused at once (an interactive
  /// challenge never passes in a hidden WebView: no 30 s of Cloudflare script per page).
  final Duration blockedFor;
  final DateTime Function() _now;

  WebViewController? _controller;
  Future<void>? _ready;

  /// The origin is cleared: same-origin fetches pass Cloudflare.
  bool _cleared = false;
  Future<void>? _clearing;
  DateTime? _blockedUntil;

  int _nextId = 0;
  final Map<int, Completer<SimklBrowserAnswer>> _waiting = {};
  Completer<void>? _loaded;

  Future<void> _init() async {
    final c = WebViewController();
    _controller = c;
    await c.setJavaScriptMode(JavaScriptMode.unrestricted);
    await c.setUserAgent(userAgent);
    await c.addJavaScriptChannel(_channel, onMessageReceived: (m) => _answer(m.message));
    await c.setNavigationDelegate(NavigationDelegate(
      onNavigationRequest: (request) {
        if (!request.isMainFrame) return NavigationDecision.navigate;
        final h = Uri.tryParse(request.url)?.host ?? '';
        return h == host || h.endsWith('.$host') ? NavigationDecision.navigate : NavigationDecision.prevent;
      },
      onPageFinished: (_) {
        final l = _loaded;
        if (l != null && !l.isCompleted) l.complete();
      },
    ));
  }

  /// A failed start is not kept: the next page tries again.
  Future<void> _ensureReady() => _ready ??= _init().catchError((Object e, StackTrace st) {
        _ready = null;
        _controller = null;
        Error.throwWithStackTrace(e, st);
      });

  /// Reads one answer of the page script, `id \n status \n body`: no JSON to decode on the UI
  /// isolate for a page of several hundred KB.
  @visibleForTesting
  static ({int id, SimklBrowserAnswer answer})? decodeMessage(String message) {
    final a = message.indexOf('\n');
    if (a < 0) return null;
    final b = message.indexOf('\n', a + 1);
    if (b < 0) return null;
    final id = int.tryParse(message.substring(0, a));
    if (id == null) return null;
    final status = int.tryParse(message.substring(a + 1, b)) ?? 0;
    return (id: id, answer: SimklBrowserAnswer(status, message.substring(b + 1)));
  }

  void _answer(String message) {
    final read = decodeMessage(message);
    if (read == null) {
      if (kDebugMode) debugPrint('Simkl browser answer not read');
      return;
    }
    final waiting = _waiting.remove(read.id);
    if (waiting == null || waiting.isCompleted) return;
    waiting.complete(read.answer);
  }

  /// Whether the document shown is a simkl.com page past Cloudflare's challenge: a real title
  /// (it is empty while Cloudflare redirects) on simkl.com (not the WebView's offline page).
  @visibleForTesting
  static bool isPastChallenge(String? title, String? hostname) {
    if (title == null || title.trim().isEmpty || title.contains(_challengeTitle)) return false;
    final h = hostname ?? '';
    return h == host || h.endsWith('.$host');
  }

  /// Opens [url] in the WebView and waits until Cloudflare's challenge page is gone.
  Future<void> _clear(Uri url) async {
    final c = _controller!;
    // Loading a page ends the fetches of the current one: they are told at once, not in 20 s.
    _failWaiting();
    _loaded = Completer<void>();
    try {
      await c.loadRequest(url);
      final deadline = _now().add(challengeTimeout);
      await _loaded!.future.timeout(challengeTimeout, onTimeout: () {});
      while (_now().isBefore(deadline)) {
        if (isPastChallenge(await _js(c, 'document.title'), await _js(c, 'location.hostname'))) {
          _cleared = true;
          _blockedUntil = null;
          return;
        }
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      throw TimeoutException('simkl.com challenge not passed', challengeTimeout);
    } catch (_) {
      _blockedUntil = _now().add(blockedFor);
      rethrow;
    }
  }

  void _failWaiting() {
    final waiting = _waiting.values.toList();
    _waiting.clear();
    for (final w in waiting) {
      if (!w.isCompleted) w.completeError(const _PageReloaded());
    }
  }

  Future<String?> _js(WebViewController c, String expression) async {
    try {
      final raw = await c.runJavaScriptReturningResult(expression);
      var value = raw.toString();
      if (value.startsWith('"')) value = jsonDecode(value) as String;
      return value;
    } catch (_) {
      return null;
    }
  }

  Future<void> _ensureCleared(Uri url) {
    if (_cleared) return Future<void>.value();
    return _clearing ??= _clear(url).whenComplete(() => _clearing = null);
  }

  Future<SimklBrowserAnswer> _fetch(Uri url, Duration timeout) async {
    final id = _nextId++;
    final waiting = Completer<SimklBrowserAnswer>();
    _waiting[id] = waiting;
    final target = jsonEncode(url.toString());
    await _controller!.runJavaScript('''
fetch($target, {credentials: 'include', headers: {'Accept': 'text/html,application/xhtml+xml'}})
  .then(r => r.text().then(t => $_channel.postMessage('$id\\n' + r.status + '\\n' + t)))
  .catch(e => $_channel.postMessage('$id\\n0\\n' + String(e)));
''');
    return waiting.future.timeout(timeout, onTimeout: () {
      _waiting.remove(id);
      throw TimeoutException('simkl.com page not read', timeout);
    });
  }

  /// The raw HTML of [url] with its status; passes Cloudflare's challenge first when needed.
  /// While a failed challenge is recent, answers 403 at once without touching the WebView.
  Future<SimklBrowserAnswer> get(Uri url, {Duration timeout = const Duration(seconds: 20)}) async {
    final blocked = _blockedUntil;
    if (blocked != null && _now().isBefore(blocked)) return const SimklBrowserAnswer(403, '');
    await _ensureReady();
    var retried = false;
    while (true) {
      try {
        await _ensureCleared(url);
      } catch (_) {
        return const SimklBrowserAnswer(403, ''); // the challenge did not pass
      }
      try {
        final answer = await _fetch(url, timeout);
        if (answer.statusCode != 403 || retried) return answer;
        // The clearance expired: solve the challenge again, once.
        _cleared = false;
      } on _PageReloaded {
        // Another page's challenge reloaded the WebView under this fetch: read it again, once.
        if (retried) return const SimklBrowserAnswer(0, '');
      }
      retried = true;
    }
  }
}

/// The WebView loaded a page while a fetch was running: that fetch will never answer.
class _PageReloaded implements Exception {
  const _PageReloaded();

  @override
  String toString() => 'simkl.com page reloaded';
}
