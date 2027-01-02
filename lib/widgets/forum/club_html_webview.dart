import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_json.dart' show jikanYoutubeId;
import 'package:mywatchlist/utils/web_launcher.dart';
import 'package:mywatchlist/widgets/MAL/content/videowidget.dart' show showYouTubeVideo;
import 'package:mywatchlist/widgets/common/image_preview.dart';
import 'package:mywatchlist/widgets/forum/forum_common.dart' show MalHtmlBody;
import 'package:webview_flutter/webview_flutter.dart';

/// Embedded, theme-matched, auto-sizing WebView for rich MyAnimeList club
/// General descriptions (tables, sliced multi-image collages, spoilers,
/// YouTube embeds, custom inline styling).
///
/// Falls back cleanly to [MalHtmlBody] on platforms or widget tests where no
/// [WebViewPlatform] implementation is registered.
class ClubHtmlWebView extends StatefulWidget {
  const ClubHtmlWebView({
    super.key,
    required this.html,
    this.baseUrl = defaultBaseUrl,
    this.fallbackStyle,
  });

  static const String defaultBaseUrl = 'https://myanimelist.net/';
  static const String _channelName = 'ClubBridge';

  final String html;
  final String baseUrl;
  final TextStyle? fallbackStyle;

  /// Whether the current platform has a registered [WebViewPlatform].
  static bool get isSupported => WebViewPlatform.instance != null;

  static final RegExp _brTrailingNewlineRe =
      RegExp(r'(<br\s*/?>)[ \t]*\r?\n', caseSensitive: false);

  // The club HTML is user-written and runs next to the page's own script and
  // the [_channelName] bridge, so its scripts and inline event handlers are dropped.
  static final RegExp _scriptRe =
      RegExp(r'<script\b[^>]*>[\s\S]*?</script\s*>', caseSensitive: false);
  static final RegExp _eventHandlerRe = RegExp(
      r'''\son[a-z]+\s*=\s*("[^"]*"|'[^']*'|[^\s>]+)''',
      caseSensitive: false);

  /// [html] without `<script>` elements and `on*=` attributes.
  @visibleForTesting
  static String stripScripts(String html) =>
      html.replaceAll(_scriptRe, '').replaceAll(_eventHandlerRe, '');

  static final RegExp _youtubeEmbedPathRe = RegExp(
    r'^/(?:embed|shorts|live)/([A-Za-z0-9_-]{6,})',
    caseSensitive: false,
  );

  static const Set<String> _youtubeHosts = {
    'youtube.com',
    'www.youtube.com',
    'm.youtube.com',
    'youtu.be',
    'www.youtu.be',
    'youtube-nocookie.com',
    'www.youtube-nocookie.com',
  };

  /// Formats [color] as `#RRGGBB` CSS hex.
  @visibleForTesting
  static String cssHex(Color color) {
    final r = (color.r * 255).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
    final g = (color.g * 255).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
    final b = (color.b * 255).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
    return '#$r$g$b';
  }

  /// Formats [color] as `rgba(r, g, b, a)` CSS value.
  @visibleForTesting
  static String cssRgba(Color color) {
    final r = (color.r * 255).round().clamp(0, 255);
    final g = (color.g * 255).round().clamp(0, 255);
    final b = (color.b * 255).round().clamp(0, 255);
    return 'rgba($r, $g, $b, ${color.a.toStringAsFixed(2)})';
  }

  /// Resolves [rawUrl] against [baseUrl] (handling protocol-relative and root-relative links).
  @visibleForTesting
  static String resolveUrl(String rawUrl, {String baseUrl = defaultBaseUrl}) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return '';
    final parsed = Uri.tryParse(trimmed);
    if (parsed == null) return trimmed;
    if (parsed.hasScheme) return trimmed;
    final base = Uri.tryParse(baseUrl) ?? Uri.parse(defaultBaseUrl);
    return base.resolveUri(parsed).toString();
  }

  /// Returns a canonical YouTube watch URL when [rawUrl] points to YouTube, else null.
  @visibleForTesting
  static String? youtubeWatchUrl(String rawUrl) {
    final resolved = resolveUrl(rawUrl);
    final uri = Uri.tryParse(resolved);
    if (uri == null) return null;
    final host = uri.host.toLowerCase();
    if (!_youtubeHosts.contains(host)) return null;
    final fromHelper = jikanYoutubeId(resolved);
    if (fromHelper != null && fromHelper.isNotEmpty) {
      return 'https://www.youtube.com/watch?v=$fromHelper';
    }
    final match = _youtubeEmbedPathRe.firstMatch(uri.path);
    if (match != null) {
      return 'https://www.youtube.com/watch?v=${match.group(1)}';
    }
    return null;
  }

  /// Builds a self-contained HTML document with theme-matched CSS and bridge JS
  /// for spoilers, responsive sliced collages, link/image interception, and
  /// `ResizeObserver` height reporting.
  @visibleForTesting
  static String buildHtmlDocument({
    required String html,
    required ColorScheme scheme,
    String? fontFamily,
    double fontSize = 14.0,
  }) {
    final isDark = scheme.brightness == Brightness.dark;
    final bgHex = cssHex(scheme.surface);
    final textHex = cssHex(scheme.onSurface);
    final mutedHex = cssHex(scheme.onSurfaceVariant);
    final linkHex = cssHex(scheme.primary);
    final borderRgba = cssRgba(scheme.outlineVariant);
    final quoteBgRgba = cssRgba(scheme.surfaceContainerHighest.withValues(alpha: 0.48));
    final quoteAccentRgba = cssRgba(scheme.primary.withValues(alpha: 0.65));
    final chipBgHex = cssHex(scheme.surfaceContainerHigh);
    final familyStack = fontFamily != null && fontFamily.trim().isNotEmpty
        ? "'${fontFamily.replaceAll("'", '')}', -apple-system, BlinkMacSystemFont, 'Roboto', sans-serif"
        : "-apple-system, BlinkMacSystemFont, 'Roboto', sans-serif";

    final normalizedBody = stripScripts(html)
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .replaceAllMapped(_brTrailingNewlineRe, (m) => m.group(1)!);

    return '''
<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no">
<style>
  :root {
    color-scheme: ${isDark ? 'dark' : 'light'};
  }
  *, *::before, *::after {
    box-sizing: border-box;
  }
  html, body {
    margin: 0;
    padding: 0;
    width: 100%;
    background-color: $bgHex;
    color: $textHex;
    font-family: $familyStack;
    font-size: ${fontSize.toStringAsFixed(1)}px;
    line-height: 1.5;
    overflow-x: hidden;
    word-wrap: break-word;
    overflow-wrap: break-word;
    -webkit-text-size-adjust: 100%;
    -webkit-tap-highlight-color: transparent;
  }
  #club-root {
    width: 100%;
    white-space: pre-wrap;
  }
  a {
    color: $linkHex;
    text-decoration: none;
  }
  a:active {
    text-decoration: underline;
  }
  img {
    max-width: 100%;
    height: auto;
    vertical-align: middle;
    border: 0;
  }
  hr {
    border: 0;
    border-top: 1px solid $borderRgba;
    margin: 12px 0;
  }
  blockquote, .quotetext {
    margin: 8px 0;
    padding: 8px 12px;
    background-color: $quoteBgRgba;
    border: 1px solid $borderRgba;
    border-left: 3px solid $quoteAccentRgba;
    border-radius: 8px;
  }
  pre, code {
    background-color: $chipBgHex;
    border-radius: 6px;
    font-family: monospace;
    font-size: 0.92em;
  }
  code {
    padding: 1px 4px;
  }
  pre {
    padding: 8px 10px;
    overflow-x: auto;
    white-space: pre-wrap;
    word-break: break-word;
  }
  table {
    border-collapse: collapse;
    max-width: 100%;
    white-space: normal;
  }
  td, th {
    vertical-align: top;
  }
  .mwl-table-wrap {
    width: 100%;
    overflow: hidden;
    white-space: normal;
  }
  iframe {
    max-width: 100%;
    border: 0;
    border-radius: 8px;
  }
  .spoiler {
    margin: 6px 0;
    white-space: normal;
  }
  .spoiler input.button,
  .spoiler .show_button,
  .spoiler .hide_button {
    background-color: $chipBgHex;
    color: $textHex;
    border: 1px solid $borderRgba;
    border-radius: 8px;
    padding: 5px 12px;
    font-size: 12px;
    font-weight: 600;
    cursor: pointer;
    -webkit-appearance: none;
    appearance: none;
  }
  .spoiler .spoiler_content {
    margin-top: 6px;
    padding: 8px 10px;
    background-color: $quoteBgRgba;
    border: 1px solid $borderRgba;
    border-radius: 8px;
    white-space: pre-wrap;
  }
  .mwl-collage-row {
    display: flex;
    flex-wrap: nowrap;
    justify-content: center;
    align-items: flex-start;
    width: 100%;
    max-width: 100%;
    line-height: 0;
    white-space: normal;
  }
  .mwl-collage-row > a,
  .mwl-collage-row > img {
    min-width: 0;
    display: block;
  }
  .mwl-collage-row img {
    display: block;
    width: 100%;
    height: auto;
  }
  .mwl-yt-card {
    position: relative;
    display: block;
    width: 100%;
    max-width: 360px;
    margin: 8px auto;
    border-radius: 10px;
    overflow: hidden;
    background: #000;
    aspect-ratio: 16 / 9;
    cursor: pointer;
  }
  .mwl-yt-card img {
    width: 100%;
    height: 100%;
    object-fit: cover;
    display: block;
  }
  .mwl-yt-play {
    position: absolute;
    top: 50%;
    left: 50%;
    transform: translate(-50%, -50%);
    width: 52px;
    height: 52px;
    border-radius: 50%;
    background: rgba(0, 0, 0, 0.78);
    display: flex;
    align-items: center;
    justify-content: center;
  }
  .mwl-yt-play::after {
    content: '';
    margin-left: 4px;
    border-style: solid;
    border-width: 10px 0 10px 18px;
    border-color: transparent transparent transparent #fff;
  }
  small, .caption {
    color: $mutedHex;
  }
</style>
</head>
<body>
<div id="club-root">$normalizedBody</div>
<script>
(function() {
  var root = document.getElementById('club-root');
  var lastHeight = -1;

  function post(payload) {
    try {
      if (window.$_channelName && window.$_channelName.postMessage) {
        window.$_channelName.postMessage(JSON.stringify(payload));
      }
    } catch (_) {}
  }

  function reportHeight() {
    if (!root) return;
    var rect = root.getBoundingClientRect();
    var h = Math.ceil(Math.max(rect.height || 0, root.scrollHeight || 0, document.body.scrollHeight || 0));
    if (h > 0 && Math.abs(h - lastHeight) >= 1) {
      lastHeight = h;
      post({ type: 'height', height: h });
    }
  }

  function extractYoutubeId(raw) {
    if (!raw) return null;
    var m = raw.match(/(?:youtube\\.com|youtube-nocookie\\.com)\\/(?:embed|shorts|live)\\/([A-Za-z0-9_-]{6,})/i)
      || raw.match(/[?&]v=([A-Za-z0-9_-]{6,})/i)
      || raw.match(/youtu\\.be\\/([A-Za-z0-9_-]{6,})/i);
    return m ? m[1] : null;
  }

  function hydrateLazyImages() {
    var imgs = root.querySelectorAll('img[data-src]');
    for (var i = 0; i < imgs.length; i++) {
      var img = imgs[i];
      var dataSrc = img.getAttribute('data-src');
      var curSrc = img.getAttribute('src') || '';
      if (dataSrc && (!curSrc || curSrc.indexOf('spacer') !== -1 || curSrc.indexOf('data:image') === 0)) {
        img.setAttribute('src', dataSrc);
      }
    }
  }

  function upgradeYoutubeIframes() {
    var iframes = root.querySelectorAll('iframe');
    for (var i = 0; i < iframes.length; i++) {
      var iframe = iframes[i];
      var src = iframe.getAttribute('src') || '';
      var vid = extractYoutubeId(src);
      if (!vid) continue;
      var card = document.createElement('div');
      card.className = 'mwl-yt-card';
      card.setAttribute('data-yt-url', 'https://www.youtube.com/watch?v=' + vid);
      var thumb = document.createElement('img');
      thumb.src = 'https://img.youtube.com/vi/' + vid + '/hqdefault.jpg';
      thumb.alt = 'YouTube';
      var play = document.createElement('div');
      play.className = 'mwl-yt-play';
      card.appendChild(thumb);
      card.appendChild(play);
      if (iframe.parentNode) {
        iframe.parentNode.replaceChild(card, iframe);
      }
    }
  }

  function wireSpoilers() {
    var spoilers = root.querySelectorAll('.spoiler');
    for (var i = 0; i < spoilers.length; i++) {
      (function(box) {
        var showBtn = box.querySelector('.show_button');
        var content = box.querySelector('.spoiler_content');
        var hideBtn = box.querySelector('.hide_button');
        if (!content) return;
        content.style.display = 'none';
        if (showBtn) {
          showBtn.removeAttribute('onclick');
          showBtn.style.display = 'inline-block';
          showBtn.addEventListener('click', function(e) {
            e.preventDefault();
            e.stopPropagation();
            content.style.display = 'block';
            showBtn.style.display = 'none';
            scaleLayout();
            reportHeight();
          });
        }
        if (hideBtn) {
          hideBtn.removeAttribute('onclick');
          hideBtn.addEventListener('click', function(e) {
            e.preventDefault();
            e.stopPropagation();
            content.style.display = 'none';
            if (showBtn) showBtn.style.display = 'inline-block';
            reportHeight();
          });
        }
      })(spoilers[i]);
    }
  }

  function isImageOnlyNode(node) {
    if (!node || node.nodeType !== 1) return false;
    var tag = node.tagName;
    if (tag === 'IMG') return true;
    if (tag === 'A') {
      var imgs = node.querySelectorAll('img');
      if (imgs.length !== 1) return false;
      return (node.textContent || '').trim().length === 0;
    }
    return false;
  }

  function imageWidthOf(node) {
    var img = node.tagName === 'IMG' ? node : node.querySelector('img');
    if (!img) return 0;
    return img.naturalWidth || parseInt(img.getAttribute('width') || '0', 10) || img.clientWidth || 0;
  }

  function scaleWideCollages() {
    var containers = [root];
    var blocks = root.querySelectorAll('div, p, center, span.spoiler_content');
    for (var i = 0; i < blocks.length; i++) {
      if (!blocks[i].classList.contains('mwl-collage-row') && !blocks[i].classList.contains('mwl-yt-card')) {
        containers.push(blocks[i]);
      }
    }
    for (var c = 0; c < containers.length; c++) {
      var container = containers[c];
      var available = container.clientWidth || root.clientWidth || window.innerWidth;
      if (!available || available <= 0) continue;
      var children = Array.prototype.slice.call(container.childNodes);
      var run = [];

      function flushRun() {
        if (run.length >= 2) {
          var totalW = 0;
          var widths = [];
          for (var k = 0; k < run.length; k++) {
            var w = imageWidthOf(run[k]);
            widths.push(w);
            totalW += w;
          }
          if (totalW > available + 2) {
            var row = document.createElement('span');
            row.className = 'mwl-collage-row';
            container.insertBefore(row, run[0]);
            for (var j = 0; j < run.length; j++) {
              var item = run[j];
              var weight = widths[j] > 0 ? widths[j] : 1;
              item.style.flex = weight + ' 1 0px';
              row.appendChild(item);
            }
          }
        }
        run = [];
      }

      for (var n = 0; n < children.length; n++) {
        var child = children[n];
        if (child.nodeType === 3) {
          if (child.textContent.indexOf('\\n') !== -1 || child.textContent.trim().length > 0) {
            flushRun();
          }
          continue;
        }
        if (isImageOnlyNode(child)) {
          run.push(child);
        } else {
          flushRun();
        }
      }
      flushRun();
    }
  }

  function scaleWideTables() {
    var available = root.clientWidth || window.innerWidth;
    if (!available || available <= 0) return;
    var tables = root.querySelectorAll('table');
    for (var i = 0; i < tables.length; i++) {
      var table = tables[i];
      if (table.parentElement && table.parentElement.closest('table')) continue;
      table.style.transform = '';
      table.style.transformOrigin = '';
      var naturalW = table.scrollWidth;
      if (naturalW > available + 2) {
        var scale = available / naturalW;
        table.style.transformOrigin = 'top left';
        table.style.transform = 'scale(' + scale + ')';
        var wrap = table.parentElement;
        if (!wrap || !wrap.classList.contains('mwl-table-wrap')) {
          wrap = document.createElement('div');
          wrap.className = 'mwl-table-wrap';
          table.parentNode.insertBefore(wrap, table);
          wrap.appendChild(table);
        }
        wrap.style.height = Math.ceil(table.offsetHeight * scale) + 'px';
      }
    }
  }

  function scaleLayout() {
    scaleWideCollages();
    scaleWideTables();
  }

  function attachImageListeners() {
    var imgs = root.querySelectorAll('img');
    for (var i = 0; i < imgs.length; i++) {
      imgs[i].addEventListener('load', function() {
        scaleLayout();
        reportHeight();
      });
      imgs[i].addEventListener('error', reportHeight);
    }
  }

  document.addEventListener('click', function(e) {
    var ytCard = e.target.closest ? e.target.closest('.mwl-yt-card') : null;
    if (ytCard) {
      e.preventDefault();
      e.stopPropagation();
      var ytUrl = ytCard.getAttribute('data-yt-url');
      if (ytUrl) post({ type: 'youtube', url: ytUrl });
      return;
    }
    var anchor = e.target.closest ? e.target.closest('a[href]') : null;
    if (anchor) {
      var href = anchor.getAttribute('href') || '';
      if (href && href !== '#' && href.indexOf('javascript:') !== 0) {
        e.preventDefault();
        e.stopPropagation();
        var fullHref = anchor.href || href;
        var vid = extractYoutubeId(fullHref);
        if (vid && /(?:youtube\\.com|youtu\\.be|youtube-nocookie\\.com)/i.test(fullHref)) {
          post({ type: 'youtube', url: 'https://www.youtube.com/watch?v=' + vid });
        } else {
          post({ type: 'link', url: fullHref });
        }
      }
      return;
    }
    var img = e.target && e.target.tagName === 'IMG' ? e.target : null;
    if (img) {
      var src = img.currentSrc || img.getAttribute('src');
      if (src) {
        e.preventDefault();
        e.stopPropagation();
        post({ type: 'image', url: src });
      }
    }
  }, true);

  function boot() {
    hydrateLazyImages();
    upgradeYoutubeIframes();
    wireSpoilers();
    attachImageListeners();
    scaleLayout();
    reportHeight();
    if (typeof ResizeObserver !== 'undefined' && root) {
      var ro = new ResizeObserver(function() {
        reportHeight();
      });
      ro.observe(root);
    }
    requestAnimationFrame(function() {
      scaleLayout();
      reportHeight();
    });
    setTimeout(function() { scaleLayout(); reportHeight(); }, 180);
    setTimeout(function() { scaleLayout(); reportHeight(); }, 500);
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', boot);
  } else {
    boot();
  }
  window.addEventListener('load', function() {
    scaleLayout();
    reportHeight();
  });
})();
</script>
</body>
</html>
''';
  }

  @override
  State<ClubHtmlWebView> createState() => _ClubHtmlWebViewState();
}

class _ClubHtmlWebViewState extends State<ClubHtmlWebView> {
  WebViewController? _controller;
  String? _loadedSignature;
  double _contentHeight = 120.0;
  bool _ready = false;
  bool _initialLoadDone = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!ClubHtmlWebView.isSupported) return;
    _ensureLoaded();
  }

  @override
  void didUpdateWidget(covariant ClubHtmlWebView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!ClubHtmlWebView.isSupported) return;
    if (oldWidget.html != widget.html || oldWidget.baseUrl != widget.baseUrl) {
      _ensureLoaded();
    }
  }

  void _ensureLoaded() {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final bodyStyle = widget.fallbackStyle ?? theme.textTheme.bodyMedium;
    final fontSize = bodyStyle?.fontSize ?? 14.0;
    final fontFamily = bodyStyle?.fontFamily;
    final sig = '${widget.baseUrl}|${widget.html.hashCode}|${widget.html.length}|'
        '${scheme.brightness}|${scheme.surface.toARGB32()}|'
        '${scheme.onSurface.toARGB32()}|${scheme.primary.toARGB32()}|$fontSize';
    if (_loadedSignature == sig && _controller != null) return;
    _loadedSignature = sig;

    final controller = _controller ?? _createController();
    _controller = controller;
    _initialLoadDone = false;

    final document = ClubHtmlWebView.buildHtmlDocument(
      html: widget.html,
      scheme: scheme,
      fontFamily: fontFamily,
      fontSize: fontSize,
    );
    unawaited(controller.setBackgroundColor(scheme.surface));
    unawaited(controller.loadHtmlString(document, baseUrl: widget.baseUrl));
  }

  WebViewController _createController() {
    final controller = WebViewController();
    unawaited(controller.setJavaScriptMode(JavaScriptMode.unrestricted));
    unawaited(controller.addJavaScriptChannel(
      ClubHtmlWebView._channelName,
      onMessageReceived: _onJsMessage,
    ));
    unawaited(controller.setNavigationDelegate(
      NavigationDelegate(
        onNavigationRequest: _onNavigationRequest,
        onPageFinished: (_) {
          _initialLoadDone = true;
          if (!mounted) return;
          unawaited(_measureFallbackHeight());
        },
      ),
    ));
    return controller;
  }

  NavigationDecision _onNavigationRequest(NavigationRequest request) {
    final url = request.url;
    if (!_initialLoadDone &&
        request.isMainFrame &&
        (url == widget.baseUrl || url == 'about:blank' || url.startsWith('data:'))) {
      return NavigationDecision.navigate;
    }
    if (!request.isMainFrame) {
      return NavigationDecision.navigate;
    }
    unawaited(_handleLink(url));
    return NavigationDecision.prevent;
  }

  Future<void> _measureFallbackHeight() async {
    final controller = _controller;
    if (controller == null || !mounted) return;
    try {
      final raw = await controller.runJavaScriptReturningResult(
        '(function(){ var r = document.getElementById("club-root"); '
        'return r ? Math.ceil(Math.max(r.scrollHeight, r.getBoundingClientRect().height)) : 0; })()',
      );
      if (!mounted) return;
      final parsed = double.tryParse(raw.toString());
      if (parsed != null && parsed > 0) {
        _applyHeight(parsed);
      } else if (!_ready) {
        setState(() => _ready = true);
      }
    } catch (_) {
      if (mounted && !_ready) setState(() => _ready = true);
    }
  }

  void _onJsMessage(JavaScriptMessage message) {
    if (!mounted) return;
    try {
      final decoded = jsonDecode(message.message);
      if (decoded is! Map<String, dynamic>) return;
      final type = decoded['type'];
      switch (type) {
        case 'height':
          final h = (decoded['height'] as num?)?.toDouble();
          if (h != null && h > 0) _applyHeight(h);
        case 'link':
          final url = decoded['url'] as String?;
          if (url != null && url.isNotEmpty) unawaited(_handleLink(url));
        case 'youtube':
          final url = decoded['url'] as String?;
          if (url != null && url.isNotEmpty) unawaited(_handleYoutube(url));
        case 'image':
          final url = decoded['url'] as String?;
          if (url != null && url.isNotEmpty) _handleImage(url);
      }
    } catch (_) {}
  }

  void _applyHeight(double measured) {
    final clamped = measured.clamp(24.0, 30000.0);
    if (!mounted) return;
    if (!_ready || (clamped - _contentHeight).abs() >= 1.0) {
      setState(() {
        _contentHeight = clamped;
        _ready = true;
      });
    }
  }

  Future<void> _handleYoutube(String rawUrl) async {
    if (!mounted) return;
    final ytUrl = ClubHtmlWebView.youtubeWatchUrl(rawUrl) ??
        ClubHtmlWebView.resolveUrl(rawUrl, baseUrl: widget.baseUrl);
    await showYouTubeVideo(url: ytUrl, context: context);
  }

  Future<void> _handleLink(String rawUrl) async {
    if (!mounted) return;
    final resolved = ClubHtmlWebView.resolveUrl(rawUrl, baseUrl: widget.baseUrl);
    if (resolved.isEmpty) return;
    final ytUrl = ClubHtmlWebView.youtubeWatchUrl(resolved);
    if (ytUrl != null) {
      await showYouTubeVideo(url: ytUrl, context: context);
      return;
    }
    await openLink(context, resolved);
  }

  void _handleImage(String rawUrl) {
    if (!mounted) return;
    final resolved = ClubHtmlWebView.resolveUrl(rawUrl, baseUrl: widget.baseUrl);
    if (resolved.isEmpty) return;
    zoomInImage(context, resolved);
  }

  @override
  Widget build(BuildContext context) {
    if (!ClubHtmlWebView.isSupported || _controller == null) {
      return MalHtmlBody(widget.html, style: widget.fallbackStyle);
    }
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: _contentHeight,
      child: Stack(
        fit: StackFit.expand,
        children: [
          WebViewWidget(controller: _controller!),
          if (!_ready)
            ColoredBox(
              color: scheme.surface,
              child: const Center(
                child: SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
