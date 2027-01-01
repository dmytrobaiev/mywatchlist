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
  SimklBrowserPage({required this.userAgent, this.challengeTimeout = const Duration(seconds: 30)});

  static const String host = 'simkl.com';
  static const String _channel = 'MwlSimklFetch';
  static const String _challengeTitle = 'Just a moment';

  final String userAgent;
  final Duration challengeTimeout;

  WebViewController? _controller;
  Future<void>? _ready;

  /// The origin is cleared: same-origin fetches pass Cloudflare.
  bool _cleared = false;
  Future<void>? _clearing;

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

  void _answer(String message) {
    try {
      final data = jsonDecode(message) as Map<String, dynamic>;
      final waiting = _waiting.remove(data['id'] as int);
      if (waiting == null || waiting.isCompleted) return;
      final status = data['status'] as int? ?? 0;
      waiting.complete(SimklBrowserAnswer(status, data['body'] as String? ?? ''));
    } catch (e) {
      debugPrint('Simkl browser answer not read: $e');
    }
  }

  /// Opens [url] in the WebView and waits until Cloudflare's challenge page is gone.
  Future<void> _clear(Uri url) async {
    final c = _controller!;
    _loaded = Completer<void>();
    await c.loadRequest(url);
    final deadline = DateTime.now().add(challengeTimeout);
    await _loaded!.future.timeout(challengeTimeout, onTimeout: () {});
    while (DateTime.now().isBefore(deadline)) {
      final title = await _title(c);
      if (title != null && !title.contains(_challengeTitle)) {
        _cleared = true;
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    throw TimeoutException('simkl.com challenge not passed', challengeTimeout);
  }

  Future<String?> _title(WebViewController c) async {
    try {
      final raw = await c.runJavaScriptReturningResult('document.title');
      var title = raw.toString();
      if (title.startsWith('"')) title = jsonDecode(title) as String;
      return title;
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
  .then(r => r.text().then(t => $_channel.postMessage(JSON.stringify({id: $id, status: r.status, body: t}))))
  .catch(e => $_channel.postMessage(JSON.stringify({id: $id, status: 0, body: String(e)})));
''');
    return waiting.future.timeout(timeout, onTimeout: () {
      _waiting.remove(id);
      throw TimeoutException('simkl.com page not read', timeout);
    });
  }

  /// The raw HTML of [url] with its status; passes Cloudflare's challenge first when needed.
  Future<SimklBrowserAnswer> get(Uri url, {Duration timeout = const Duration(seconds: 20)}) async {
    await (_ready ??= _init());
    await _ensureCleared(url);
    var answer = await _fetch(url, timeout);
    if (answer.statusCode == 403) {
      // The clearance expired: solve the challenge again, once.
      _cleared = false;
      await _ensureCleared(url);
      answer = await _fetch(url, timeout);
    }
    return answer;
  }
}
