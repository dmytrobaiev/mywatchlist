import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

/// The video of the song playing, shown by the full player in place of the cover. It is made
/// only when the user asks for it and disposed when hidden; the full player drives it with its
/// own slider and play button (the sound is paused meanwhile).
abstract class MusicVideo extends ChangeNotifier {
  /// Where the video is; the full player's slider follows it.
  ValueListenable<Duration> get position;
  Duration? get duration;
  bool get playing;

  /// Loading or buffering.
  bool get loading;
  bool get failed;

  /// Width / height once known.
  double get aspectRatio;

  /// Loads the video and plays it from [from].
  Future<void> start(Duration from);
  Future<void> toggle();
  Future<void> pause();
  Future<void> seek(Duration to);

  /// The picture.
  Widget view(BuildContext context);
}

/// [MusicVideo] on `video_player` (ExoPlayer), as the anime pages' song videos.
class VideoPlayerMusicVideo extends MusicVideo {
  VideoPlayerMusicVideo(String url) : _controller = VideoPlayerController.networkUrl(Uri.parse(url)) {
    _controller.addListener(_onValue);
  }

  final VideoPlayerController _controller;
  final ValueNotifier<Duration> _position = ValueNotifier(Duration.zero);
  bool _failed = false;
  bool _disposed = false;

  @override
  ValueListenable<Duration> get position => _position;
  @override
  Duration? get duration {
    final v = _controller.value;
    return v.isInitialized ? v.duration : null;
  }

  @override
  bool get playing => _controller.value.isPlaying;
  @override
  bool get loading => !_failed && (!_controller.value.isInitialized || _controller.value.isBuffering);
  @override
  bool get failed => _failed;
  @override
  double get aspectRatio {
    final v = _controller.value;
    return v.isInitialized && v.aspectRatio > 0 ? v.aspectRatio : 16 / 9;
  }

  void _onValue() {
    if (_disposed) return;
    _position.value = _controller.value.position;
    if (_controller.value.hasError) _failed = true;
    notifyListeners();
  }

  @override
  Future<void> start(Duration from) async {
    try {
      await _controller.initialize();
      if (_disposed) return;
      if (from > Duration.zero) await _controller.seekTo(from);
      await _controller.play();
    } catch (e) {
      if (kDebugMode) debugPrint('MusicVideo: $e');
      if (_disposed) return;
      _failed = true;
      notifyListeners();
    }
  }

  @override
  Future<void> toggle() => playing ? _controller.pause() : _controller.play();
  @override
  Future<void> pause() => _controller.pause();
  @override
  Future<void> seek(Duration to) {
    _position.value = to;
    return _controller.seekTo(to);
  }

  @override
  Widget view(BuildContext context) => VideoPlayer(_controller);

  @override
  void dispose() {
    _disposed = true;
    _controller.removeListener(_onValue);
    unawaited(_controller.dispose());
    _position.dispose();
    super.dispose();
  }
}
