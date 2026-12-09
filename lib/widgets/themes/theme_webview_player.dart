import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:mywatchlist/services/audio/theme_player_controller.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// HTML5 `<video playsinline>` / `<audio>` WebView player for AnimeThemes
/// streams (`v.animethemes.moe/*.webm` and `a.animethemes.moe/*.ogg`).
///
/// Uses the app's existing `webview_flutter` dependency with a lightweight JS
/// bridge (`ThemeBridge`) synced with [ThemePlayerController].
class ThemeWebViewPlayer extends StatefulWidget {
  final ThemePlayerController controller;
  final String url;
  final bool isAudio;
  final double initialPositionSeconds;
  final bool autoPlay;

  const ThemeWebViewPlayer({
    super.key,
    required this.controller,
    required this.url,
    required this.isAudio,
    this.initialPositionSeconds = 0,
    this.autoPlay = true,
  });

  @override
  State<ThemeWebViewPlayer> createState() => _ThemeWebViewPlayerState();
}

class _ThemeWebViewPlayerState extends State<ThemeWebViewPlayer> {
  late final WebViewController _web;
  StreamSubscription<ThemePlayerCommand>? _cmdSub;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..addJavaScriptChannel(
        'ThemeBridge',
        onMessageReceived: (msg) {
          try {
            final data = jsonDecode(msg.message);
            if (data is Map<String, dynamic>) {
              widget.controller.handleBridgeEvent(data);
            }
          } catch (_) {}
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            _ready = true;
            _loadMedia(
              url: widget.url,
              isAudio: widget.isAudio,
              startSeconds: widget.initialPositionSeconds,
              autoPlay: widget.autoPlay,
            );
          },
        ),
      );
    unawaited(_web.loadHtmlString(_playerHtml, baseUrl: 'https://animethemes.moe'));
    _cmdSub = widget.controller.commands.listen(_onCommand);
  }

  @override
  void didUpdateWidget(covariant ThemeWebViewPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url || oldWidget.isAudio != widget.isAudio) {
      _loadMedia(
        url: widget.url,
        isAudio: widget.isAudio,
        startSeconds: widget.initialPositionSeconds,
        autoPlay: widget.autoPlay,
      );
    }
  }

  @override
  void dispose() {
    _cmdSub?.cancel();
    super.dispose();
  }

  void _onCommand(ThemePlayerCommand cmd) {
    if (!_ready) return;
    switch (cmd) {
      case ThemeLoadCommand(:final url, :final isAudio, :final startSeconds, :final autoPlay):
        _loadMedia(
          url: url,
          isAudio: isAudio,
          startSeconds: startSeconds,
          autoPlay: autoPlay,
        );
      case ThemePlayCommand():
        unawaited(_web.runJavaScript('window.__mwlPlay && window.__mwlPlay();'));
      case ThemePauseCommand():
        unawaited(_web.runJavaScript('window.__mwlPause && window.__mwlPause();'));
      case ThemeSeekCommand(:final seconds):
        unawaited(_web.runJavaScript('window.__mwlSeek && window.__mwlSeek($seconds);'));
      case ThemeStopCommand():
        unawaited(_web.runJavaScript('window.__mwlStop && window.__mwlStop();'));
    }
  }

  void _loadMedia({
    required String url,
    required bool isAudio,
    required double startSeconds,
    required bool autoPlay,
  }) {
    if (!_ready) return;
    final encodedUrl = jsonEncode(url);
    unawaited(_web.runJavaScript(
      'window.__mwlLoad && window.__mwlLoad($encodedUrl, $isAudio, $startSeconds, $autoPlay);',
    ));
  }

  @override
  Widget build(BuildContext context) {
    return WebViewWidget(controller: _web);
  }
}

const String _playerHtml = r'''
<!DOCTYPE html>
<html>
<head>
<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no">
<style>
  html, body {
    margin: 0; padding: 0; width: 100%; height: 100%;
    background: #000; overflow: hidden;
    display: flex; align-items: center; justify-content: center;
  }
  video {
    width: 100%; height: 100%; object-fit: contain; background: #000;
  }
  audio { display: none; }
</style>
</head>
<body>
<video id="v" playsinline webkit-playsinline preload="auto"></video>
<audio id="a" preload="auto"></audio>
<script>
  const v = document.getElementById('v');
  const a = document.getElementById('a');
  let active = v;
  let lastEmit = 0;

  function emit(obj) {
    try { ThemeBridge.postMessage(JSON.stringify(obj)); } catch (_) {}
  }

  function bind(el) {
    el.addEventListener('timeupdate', () => {
      if (el !== active) return;
      const now = Date.now();
      if (now - lastEmit < 250) return;
      lastEmit = now;
      emit({ type: 'time', currentTime: el.currentTime || 0, duration: el.duration || 0 });
    });
    el.addEventListener('loadedmetadata', () => {
      if (el !== active) return;
      emit({ type: 'time', currentTime: el.currentTime || 0, duration: el.duration || 0 });
    });
    el.addEventListener('playing', () => { if (el === active) emit({ type: 'playing' }); });
    el.addEventListener('pause', () => { if (el === active) emit({ type: 'paused' }); });
    el.addEventListener('waiting', () => { if (el === active) emit({ type: 'waiting' }); });
    el.addEventListener('ended', () => { if (el === active) emit({ type: 'ended' }); });
    el.addEventListener('error', () => { if (el === active) emit({ type: 'error', message: 'Stream unavailable' }); });
  }
  bind(v);
  bind(a);

  window.__mwlLoad = function(url, isAudio, startSec, autoPlay) {
    v.pause(); a.pause();
    v.style.display = isAudio ? 'none' : 'block';
    active = isAudio ? a : v;
    active.src = url;
    active.load();
    if (startSec > 0) {
      active.addEventListener('loadedmetadata', function onMeta() {
        active.removeEventListener('loadedmetadata', onMeta);
        try { active.currentTime = startSec; } catch (_) {}
      });
    }
    if (autoPlay) {
      const p = active.play();
      if (p && p.catch) p.catch(() => emit({ type: 'paused' }));
    }
  };
  window.__mwlPlay = function() {
    const p = active.play();
    if (p && p.catch) p.catch(() => emit({ type: 'paused' }));
  };
  window.__mwlPause = function() { active.pause(); };
  window.__mwlSeek = function(sec) { try { active.currentTime = sec; } catch (_) {} };
  window.__mwlStop = function() {
    v.pause(); v.removeAttribute('src'); v.load();
    a.pause(); a.removeAttribute('src'); a.load();
  };
</script>
</body>
</html>
''';
