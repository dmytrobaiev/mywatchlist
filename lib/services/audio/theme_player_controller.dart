import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mywatchlist/services/api/AnimeThemes/animethemes_models.dart';

/// Playback presentation mode for AnimeThemes streams.
enum ThemePlayMode { video, audio }

/// Commands forwarded from [ThemePlayerController] to the active WebView host.
sealed class ThemePlayerCommand {
  const ThemePlayerCommand();
}

class ThemeLoadCommand extends ThemePlayerCommand {
  final String url;
  final bool isAudio;
  final double startSeconds;
  final bool autoPlay;
  const ThemeLoadCommand({
    required this.url,
    required this.isAudio,
    this.startSeconds = 0,
    this.autoPlay = true,
  });
}

class ThemePlayCommand extends ThemePlayerCommand {
  const ThemePlayCommand();
}

class ThemePauseCommand extends ThemePlayerCommand {
  const ThemePauseCommand();
}

class ThemeSeekCommand extends ThemePlayerCommand {
  final double seconds;
  const ThemeSeekCommand(this.seconds);
}

class ThemeStopCommand extends ThemePlayerCommand {
  const ThemeStopCommand();
}

/// Shared state controller for AnimeThemes playback across inline previews,
/// the full theme player sheet, the artist page, and the docked mini-player.
class ThemePlayerController extends ChangeNotifier {
  ThemePlayerController();

  static final ThemePlayerController instance = ThemePlayerController();

  final StreamController<ThemePlayerCommand> _commands =
      StreamController<ThemePlayerCommand>.broadcast();

  Stream<ThemePlayerCommand> get commands => _commands.stream;

  AnimeThemeTrack? _current;
  List<AnimeThemeTrack> _queue = const [];
  ThemePlayMode _mode = ThemePlayMode.video;
  bool _playing = false;
  bool _loading = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  String? _error;

  AnimeThemeTrack? get current => _current;
  List<AnimeThemeTrack> get queue => _queue;
  ThemePlayMode get mode => _mode;
  bool get isPlaying => _playing;
  bool get isLoading => _loading;
  Duration get position => _position;
  Duration get duration => _duration;
  String? get error => _error;
  bool get hasTrack => _current != null;

  /// Active stream URL for the current track & mode, falling back to whichever
  /// stream (video or audio) is available.
  String? get activeStreamUrl {
    final t = _current;
    if (t == null) return null;
    if (_mode == ThemePlayMode.audio) {
      return t.audioUrl ?? t.videoUrl;
    }
    return t.videoUrl ?? t.audioUrl;
  }

  /// Tracks coming after [current] in [queue].
  List<AnimeThemeTrack> get upNext {
    final cur = _current;
    if (cur == null || _queue.isEmpty) return const [];
    final idx = _queue.indexWhere((t) => t.id == cur.id && t.slug == cur.slug);
    if (idx < 0) return _queue;
    return [
      ..._queue.skip(idx + 1),
      ..._queue.take(idx),
    ];
  }

  /// Starts playing [track], optionally replacing the [queue] and [mode].
  void play(
    AnimeThemeTrack track, {
    List<AnimeThemeTrack>? queue,
    ThemePlayMode? mode,
  }) {
    final sameTrack = _current?.id == track.id && _current?.slug == track.slug;
    if (queue != null) _queue = List.unmodifiable(queue);
    if (mode != null) {
      _mode = mode;
    } else if (!sameTrack) {
      _mode = track.videoUrl != null ? ThemePlayMode.video : ThemePlayMode.audio;
    }
    _current = track;
    _error = null;
    if (sameTrack && mode == null) {
      togglePlayPause();
      return;
    }
    _position = Duration.zero;
    _duration = Duration.zero;
    _playing = true;
    _loading = true;
    final url = activeStreamUrl;
    if (url == null || url.isEmpty) {
      _playing = false;
      _loading = false;
      _error = 'No playable stream available';
      notifyListeners();
      return;
    }
    _commands.add(ThemeLoadCommand(
      url: url,
      isAudio: _mode == ThemePlayMode.audio,
      startSeconds: 0,
      autoPlay: true,
    ));
    notifyListeners();
  }

  /// Switches between Video (`v.animethemes.moe`) and Audio (`a.animethemes.moe`),
  /// preserving the current playback position.
  void setMode(ThemePlayMode nextMode) {
    if (nextMode == _mode || _current == null) return;
    _mode = nextMode;
    final url = activeStreamUrl;
    if (url == null || url.isEmpty) {
      notifyListeners();
      return;
    }
    _loading = true;
    _error = null;
    _commands.add(ThemeLoadCommand(
      url: url,
      isAudio: _mode == ThemePlayMode.audio,
      startSeconds: _position.inMilliseconds / 1000.0,
      autoPlay: _playing,
    ));
    notifyListeners();
  }

  void togglePlayPause() {
    if (_current == null) return;
    _playing = !_playing;
    _commands.add(_playing ? const ThemePlayCommand() : const ThemePauseCommand());
    notifyListeners();
  }

  void pause() {
    if (!_playing) return;
    _playing = false;
    _commands.add(const ThemePauseCommand());
    notifyListeners();
  }

  void seekTo(Duration target) {
    if (_current == null) return;
    final maxMs = _duration.inMilliseconds;
    final clampedMs = maxMs > 0
        ? target.inMilliseconds.clamp(0, maxMs)
        : target.inMilliseconds.clamp(0, 1 << 30);
    _position = Duration(milliseconds: clampedMs);
    _commands.add(ThemeSeekCommand(clampedMs / 1000.0));
    notifyListeners();
  }

  void seekRelative(Duration delta) => seekTo(_position + delta);

  void playNext() {
    final next = upNext;
    if (next.isEmpty) {
      _playing = false;
      notifyListeners();
      return;
    }
    play(next.first, mode: _mode);
  }

  void stop() {
    _current = null;
    _queue = const [];
    _playing = false;
    _loading = false;
    _position = Duration.zero;
    _duration = Duration.zero;
    _error = null;
    _commands.add(const ThemeStopCommand());
    notifyListeners();
  }

  /// Called by the WebView JS bridge on playback events.
  void handleBridgeEvent(Map<String, dynamic> event) {
    final type = event['type'] as String?;
    switch (type) {
      case 'time':
        final cur = (event['currentTime'] as num?)?.toDouble() ?? 0;
        final dur = (event['duration'] as num?)?.toDouble() ?? 0;
        if (cur.isFinite && cur >= 0) {
          _position = Duration(milliseconds: (cur * 1000).round());
        }
        if (dur.isFinite && dur > 0) {
          _duration = Duration(milliseconds: (dur * 1000).round());
        }
        _loading = false;
        notifyListeners();
      case 'playing':
        _playing = true;
        _loading = false;
        _error = null;
        notifyListeners();
      case 'paused':
        _playing = false;
        notifyListeners();
      case 'waiting':
        _loading = true;
        notifyListeners();
      case 'ended':
        playNext();
      case 'error':
        _loading = false;
        _playing = false;
        _error = (event['message'] as String?) ?? 'Playback error';
        notifyListeners();
    }
  }

  @visibleForTesting
  void resetForTest() {
    _current = null;
    _queue = const [];
    _mode = ThemePlayMode.video;
    _playing = false;
    _loading = false;
    _position = Duration.zero;
    _duration = Duration.zero;
    _error = null;
    notifyListeners();
  }
}
