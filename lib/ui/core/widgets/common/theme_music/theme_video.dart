import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/data/services/theme_music/theme_player.dart';
import 'package:mywatchlist/ui/core/utils/web_launcher.dart' show openInBrowser;
import 'package:mywatchlist/ui/features/detail/widgets/mal/videowidget.dart'
    show FixedWidthTimestamp, MinimalSeekBar, VideoPlayerOverlayMath;
import 'package:video_player/video_player.dart';

Timer? _themeOrientationResetTimer;

void _cancelThemeOrientationReset() {
  _themeOrientationResetTimer?.cancel();
  _themeOrientationResetTimer = null;
}

Future<void> _restoreThemePortraitOrientation() async {
  _cancelThemeOrientationReset();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  await SystemChrome.setPreferredOrientations(const [
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
  _themeOrientationResetTimer = Timer(const Duration(milliseconds: 450), () {
    _themeOrientationResetTimer = null;
    SystemChrome.setPreferredOrientations(const []);
  });
}

/// Opens the video of [track] in the same custom Flutter player overlay as
/// YouTube videos (`showYouTubeVideo`). The music pauses and the video starts
/// where it was; closing it puts the music back where the video stopped.
Future<void> showThemeVideo(BuildContext context, ThemeTrack track) async {
  final player = ThemePlayer.instance;
  final wasPlaying = player.playing && player.current?.id == track.id;
  final from =
      player.current?.id == track.id ? player.position.value : Duration.zero;
  await player.pause();
  if (!context.mounted) return;
  player.videoOpen.value = true;
  Duration? end;
  try {
    end = await showDialog<Duration>(
      context: context,
      useSafeArea: false,
      barrierColor: Colors.black87,
      builder: (_) => _ThemeVideoDialog(track: track, start: from),
    );
  } finally {
    player.videoOpen.value = false;
  }
  if (end != null && player.current?.id == track.id) {
    await player.seek(end);
    if (wasPlaying) await player.toggle();
  }
}

class _ThemeVideoDialog extends StatefulWidget {
  final ThemeTrack track;
  final Duration start;

  const _ThemeVideoDialog({required this.track, required this.start});

  @override
  State<_ThemeVideoDialog> createState() => _ThemeVideoDialogState();
}

class _ThemeVideoDialogState extends State<_ThemeVideoDialog> {
  final GlobalKey _playerKey = GlobalKey();
  bool _isFullScreen = false;

  Future<void> _setFullScreen(bool value) async {
    if (_isFullScreen == value) return;
    setState(() => _isFullScreen = value);
    if (value) {
      _cancelThemeOrientationReset();
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      await SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    } else {
      await _restoreThemePortraitOrientation();
    }
  }

  @override
  void dispose() {
    if (_isFullScreen) {
      unawaited(_restoreThemePortraitOrientation());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
    // Keep the exact same widget hierarchy across windowed/fullscreen toggles
    // so ThemeVideoPlayer's State and VideoPlayerController are never disposed
    // or re-initialized when switching fullscreen.
    return Dialog(
      insetPadding: _isFullScreen
          ? EdgeInsets.zero
          : EdgeInsets.fromLTRB(
              12 + padding.left,
              24 + padding.top,
              12 + padding.right,
              24 + padding.bottom,
            ),
      backgroundColor: _isFullScreen ? Colors.black : Colors.transparent,
      elevation: 0,
      shape: const RoundedRectangleBorder(),
      child: ClipRRect(
        borderRadius: _isFullScreen
            ? BorderRadius.zero
            : BorderRadius.circular(14),
        child: ColoredBox(
          color: Colors.black,
          child: SizedBox(
            width: double.infinity,
            height: _isFullScreen ? double.infinity : null,
            child: ThemeVideoPlayer(
              key: _playerKey,
              track: widget.track,
              start: widget.start,
              isFullScreen: _isFullScreen,
              onFullScreenChanged: _setFullScreen,
            ),
          ),
        ),
      ),
    );
  }
}

/// ExoPlayer (`VideoPlayerController`) player sharing the unified custom
/// Flutter overlay interface with `showYouTubeVideo`: tap controls with 3 s
/// auto-hide, double-tap to play/pause, bottom-left play/pause/replay, smooth
/// 50 ms interpolated seekbar, bottom-right progressive timestamp, fullscreen
/// toggle, and open-in-browser / close actions.
class ThemeVideoPlayer extends StatefulWidget {
  final ThemeTrack track;
  final Duration start;
  final bool isFullScreen;
  final Future<void> Function(bool fullScreen)? onFullScreenChanged;

  const ThemeVideoPlayer({
    super.key,
    required this.track,
    this.start = Duration.zero,
    this.isFullScreen = false,
    this.onFullScreenChanged,
  });

  @override
  State<ThemeVideoPlayer> createState() => _ThemeVideoPlayerState();
}

class _ThemeVideoPlayerState extends State<ThemeVideoPlayer>
    with SingleTickerProviderStateMixin {
  static const Duration _autoHideDelay = Duration(seconds: 3);
  static const Duration _smoothTickInterval = Duration(milliseconds: 50);

  late final VideoPlayerController _controller =
      VideoPlayerController.networkUrl(
    Uri.parse(widget.track.theme.main.video),
  );
  late final AnimationController _playPauseAnim;

  bool _failed = false;
  bool _controlsVisible = true;
  bool _wasPlaying = false;
  bool _wasEnded = false;

  double _positionSeconds = 0;
  double _durationSeconds = 0;
  double _loadedFraction = 0;
  double _syncedPositionSeconds = 0;
  DateTime? _syncedAt;

  bool _scrubbingBar = false;
  double _scrubSeconds = 0;
  double? _pendingSeekTarget;

  Timer? _hideTimer;
  Timer? _seekHoldTimer;
  Timer? _positionTickTimer;
  Timer? _pendingSeekTimer;

  bool get _isPlaying => _controller.value.isPlaying;

  bool get _isEnded {
    final v = _controller.value;
    if (!v.isInitialized || _durationSeconds <= 0) return false;
    final pos = v.position.inMilliseconds / 1000.0;
    return v.isCompleted ||
        (!v.isPlaying &&
            (_positionSeconds >= _durationSeconds - 0.35 ||
                pos >= _durationSeconds - 0.35));
  }

  bool get _isBuffering {
    if (_failed || _isEnded) return false;
    final v = _controller.value;
    return !v.isInitialized || v.isBuffering;
  }

  @override
  void initState() {
    super.initState();
    _playPauseAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 180),
      value: 0.0,
    );
    _controller.addListener(_onControllerValue);
    _controller.initialize().then((_) async {
      if (!mounted) return;
      _durationSeconds = _controller.value.duration.inMilliseconds / 1000.0;
      if (widget.start > Duration.zero) {
        final startSec = widget.start.inMilliseconds / 1000.0;
        await _controller.seekTo(widget.start);
        _anchorPosition(startSec);
        _positionSeconds = startSec;
      }
      await _controller.play();
      if (mounted) {
        _scheduleAutoHide();
        setState(() {});
      }
    }, onError: (_) {
      if (mounted) setState(() => _failed = true);
    });
  }

  void _anchorPosition(double seconds) {
    _syncedPositionSeconds = math.max(0.0, seconds);
    _syncedAt = DateTime.now();
  }

  void _holdPendingSeek(double target) {
    _pendingSeekTarget = target;
    _pendingSeekTimer?.cancel();
    _pendingSeekTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) _pendingSeekTarget = null;
    });
  }

  void _startPositionTick() {
    _positionTickTimer?.cancel();
    _positionTickTimer = Timer.periodic(_smoothTickInterval, (_) {
      _onSmoothTick();
    });
  }

  void _stopPositionTick() {
    _positionTickTimer?.cancel();
    _positionTickTimer = null;
  }

  double _readBufferedFraction(VideoPlayerValue value) {
    final durMs = value.duration.inMilliseconds;
    if (durMs <= 0 || value.buffered.isEmpty) return 0.0;
    var maxEnd = 0;
    for (final range in value.buffered) {
      if (range.end.inMilliseconds > maxEnd) {
        maxEnd = range.end.inMilliseconds;
      }
    }
    return (maxEnd / durMs).clamp(0.0, 1.0);
  }

  void _onSmoothTick() {
    if (!mounted ||
        !_isPlaying ||
        _scrubbingBar ||
        _pendingSeekTarget != null) {
      return;
    }
    final syncedAt = _syncedAt;
    if (syncedAt == null) return;
    final elapsed =
        DateTime.now().difference(syncedAt).inMilliseconds / 1000.0;
    var next = _syncedPositionSeconds + elapsed;
    if (_durationSeconds > 0) {
      next = next.clamp(0.0, _durationSeconds);
    }
    if ((next - _positionSeconds).abs() >= 0.015) {
      setState(() => _positionSeconds = next);
    }
  }

  void _onControllerValue() {
    if (!mounted) return;
    final value = _controller.value;
    if (value.hasError) {
      setState(() => _failed = true);
      return;
    }
    final dur = value.duration.inMilliseconds / 1000.0;
    if (dur > 0) _durationSeconds = dur;
    final pos = value.position.inMilliseconds / 1000.0;
    final loaded = _readBufferedFraction(value);
    final playing = value.isPlaying;
    final ended = value.isInitialized &&
        (value.isCompleted ||
            (!playing && dur > 0 && pos >= dur - 0.35));

    final playingChanged = playing != _wasPlaying;
    final endedChanged = ended != _wasEnded;
    _wasPlaying = playing;
    _wasEnded = ended;

    if (playingChanged) {
      if (playing) {
        _playPauseAnim.forward();
        _anchorPosition(pos);
        _startPositionTick();
        _scheduleAutoHide();
      } else {
        _playPauseAnim.reverse();
        _stopPositionTick();
        if (ended) {
          _hideTimer?.cancel();
          _pendingSeekTimer?.cancel();
          _pendingSeekTarget = null;
          if (_durationSeconds > 0) {
            _positionSeconds = _durationSeconds;
            _anchorPosition(_durationSeconds);
          }
          _controlsVisible = true;
        } else if (!value.isBuffering) {
          _hideTimer?.cancel();
          _controlsVisible = true;
        }
      }
    } else if (endedChanged && ended) {
      _playPauseAnim.reverse();
      _stopPositionTick();
      _hideTimer?.cancel();
      _pendingSeekTimer?.cancel();
      _pendingSeekTarget = null;
      if (_durationSeconds > 0) {
        _positionSeconds = _durationSeconds;
        _anchorPosition(_durationSeconds);
      }
      _controlsVisible = true;
    }

    if (_scrubbingBar) {
      if ((pos - _scrubSeconds).abs() < 1.0) {
        _seekHoldTimer?.cancel();
        _scrubbingBar = false;
        _anchorPosition(pos);
      } else {
        if (playingChanged || endedChanged) setState(() {});
        return;
      }
    }

    if (_pendingSeekTarget != null) {
      final nearTarget = (pos - _pendingSeekTarget!).abs() < 1.0;
      final nearEnd = _durationSeconds > 0 &&
          _pendingSeekTarget! >= _durationSeconds - 0.5 &&
          pos >= _durationSeconds - 1.5;
      if (nearTarget || nearEnd) {
        _pendingSeekTimer?.cancel();
        _pendingSeekTarget = null;
        final settled = nearEnd ? _durationSeconds : pos;
        _anchorPosition(settled);
        setState(() {
          _positionSeconds = settled;
          _loadedFraction = loaded;
        });
      } else if (playingChanged || endedChanged) {
        setState(() {});
      }
      return;
    }

    final loadedChanged = (loaded - _loadedFraction).abs() >= 0.02;
    _loadedFraction = loaded;

    if (playing) {
      final expected = _syncedAt == null
          ? _positionSeconds
          : _syncedPositionSeconds +
              DateTime.now().difference(_syncedAt!).inMilliseconds / 1000.0;
      if ((pos - expected).abs() > 0.6) {
        _anchorPosition(pos);
        _positionSeconds =
            _durationSeconds > 0 ? pos.clamp(0.0, _durationSeconds) : pos;
        setState(() {});
      } else if (playingChanged || endedChanged || loadedChanged) {
        setState(() {});
      }
    } else {
      final settled =
          (_durationSeconds > 0 && (ended || pos >= _durationSeconds - 0.25))
              ? _durationSeconds
              : math.max(0.0, pos);
      _anchorPosition(settled);
      if ((settled - _positionSeconds).abs() >= 0.05 ||
          playingChanged ||
          endedChanged ||
          loadedChanged) {
        setState(() => _positionSeconds = settled);
      }
    }
  }

  void _scheduleAutoHide() {
    _hideTimer?.cancel();
    if (!_isPlaying) return;
    _hideTimer = Timer(_autoHideDelay, () {
      if (mounted && _isPlaying && !_scrubbingBar) {
        setState(() => _controlsVisible = false);
      }
    });
  }

  void _toggleControls() {
    if (_controlsVisible) {
      _hideTimer?.cancel();
      setState(() => _controlsVisible = false);
    } else {
      setState(() => _controlsVisible = true);
      _scheduleAutoHide();
    }
  }

  void _togglePlayPause() {
    if (_isPlaying) {
      unawaited(_controller.pause());
    } else {
      unawaited(_controller.play());
    }
    _scheduleAutoHide();
  }

  void _replay() {
    _pendingSeekTimer?.cancel();
    _pendingSeekTarget = null;
    unawaited(_controller.seekTo(Duration.zero));
    unawaited(_controller.play());
    _anchorPosition(0);
    setState(() {
      _positionSeconds = 0;
      _scrubSeconds = 0;
    });
    _scheduleAutoHide();
  }

  void _seekToSeconds(double seconds) {
    final ms = (seconds * 1000).round();
    unawaited(_controller.seekTo(Duration(milliseconds: math.max(0, ms))));
  }

  void _seekRelative(double deltaSeconds) {
    final base = _scrubbingBar ? _scrubSeconds : _positionSeconds;
    final upper = _durationSeconds > 0 ? _durationSeconds : double.infinity;
    final target = (base + deltaSeconds).clamp(0.0, upper).toDouble();
    _seekToSeconds(target);
    _anchorPosition(target);
    _holdPendingSeek(target);
    setState(() {
      _positionSeconds = target;
      _scrubSeconds = target;
    });
    _scheduleAutoHide();
  }

  Future<void> _exitFullscreenThen(VoidCallback action) async {
    if (widget.isFullScreen && widget.onFullScreenChanged != null) {
      await widget.onFullScreenChanged!(false);
    }
    if (mounted) action();
  }

  void _close() => Navigator.of(context).pop(_controller.value.position);

  void _openExternally() {
    final url = widget.track.theme.main.video;
    final pos = _controller.value.position;
    Navigator.of(context).pop(pos);
    unawaited(openInBrowser(context, url));
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _seekHoldTimer?.cancel();
    _positionTickTimer?.cancel();
    _pendingSeekTimer?.cancel();
    _playPauseAnim.dispose();
    _controller.removeListener(_onControllerValue);
    _controller.dispose();
    super.dispose();
  }

  Widget _buildBottomSeekBar({
    required double currentSeconds,
    required double playedFraction,
    required TextStyle timeStyle,
    required Color activeColor,
    required double leftPad,
    required double rightPad,
    required double bottomPad,
    required bool isFullScreen,
    required VoidCallback onToggleFullscreen,
  }) {
    final s = S.current;
    final template =
        VideoPlayerOverlayMath.timestampTemplateFor(_durationSeconds);
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [Color(0xB3000000), Colors.transparent],
        ),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(leftPad, 10, rightPad, bottomPad),
        child: Row(
          children: [
            if (isFullScreen)
              FixedWidthTimestamp(
                text: VideoPlayerOverlayMath.formatTimestamp(
                  Duration(seconds: currentSeconds.floor()),
                ),
                template: template,
                style: timeStyle,
                alignment: Alignment.centerRight,
              )
            else
              IconButton(
                tooltip: _isEnded
                    ? s.Video_Replay
                    : (_isPlaying ? s.Ath_Pause : s.Ath_Play),
                color: Colors.white,
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints:
                    const BoxConstraints.tightFor(width: 34, height: 34),
                icon: _isEnded
                    ? const Icon(Icons.replay_rounded, size: 22)
                    : AnimatedIcon(
                        icon: AnimatedIcons.play_pause,
                        progress: _playPauseAnim,
                        size: 24,
                      ),
                onPressed: _isEnded ? _replay : _togglePlayPause,
              ),
            SizedBox(width: isFullScreen ? 8 : 6),
            Expanded(
              child: MinimalSeekBar(
                played: playedFraction,
                buffered: _loadedFraction,
                activeColor: activeColor,
                onScrubStart: (fraction) {
                  if (_durationSeconds <= 0) return;
                  _hideTimer?.cancel();
                  _seekHoldTimer?.cancel();
                  setState(() {
                    _scrubbingBar = true;
                    _scrubSeconds = fraction * _durationSeconds;
                  });
                },
                onScrubUpdate: (fraction) {
                  if (_durationSeconds <= 0) return;
                  setState(() {
                    _scrubbingBar = true;
                    _scrubSeconds = fraction * _durationSeconds;
                  });
                },
                onScrubEnd: (fraction) {
                  if (_durationSeconds <= 0) return;
                  final target = fraction * _durationSeconds;
                  _seekToSeconds(target);
                  _anchorPosition(target);
                  _holdPendingSeek(target);
                  setState(() {
                    _positionSeconds = target;
                    _scrubSeconds = target;
                  });
                  _seekHoldTimer?.cancel();
                  _seekHoldTimer =
                      Timer(const Duration(milliseconds: 1200), () {
                    if (mounted) {
                      setState(() => _scrubbingBar = false);
                    }
                  });
                  _scheduleAutoHide();
                },
                onScrubCancel: () {
                  if (!mounted) return;
                  setState(() => _scrubbingBar = false);
                  _scheduleAutoHide();
                },
              ),
            ),
            const SizedBox(width: 8),
            FixedWidthTimestamp(
              text: VideoPlayerOverlayMath.formatTimestamp(
                isFullScreen
                    ? Duration(milliseconds: (_durationSeconds * 1000).round())
                    : Duration(seconds: currentSeconds.floor()),
              ),
              template: template,
              style: isFullScreen
                  ? timeStyle.copyWith(color: Colors.white70)
                  : timeStyle,
              alignment: Alignment.centerLeft,
            ),
            if (widget.onFullScreenChanged != null) ...[
              const SizedBox(width: 2),
              IconButton(
                color: Colors.white,
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints:
                    const BoxConstraints.tightFor(width: 34, height: 34),
                icon: Icon(
                  isFullScreen
                      ? Icons.fullscreen_exit_rounded
                      : Icons.fullscreen_rounded,
                  size: 22,
                ),
                onPressed: onToggleFullscreen,
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    final theme = Theme.of(context);
    final value = _controller.value;
    final isFullScreen = widget.isFullScreen;
    final mediaPadding = MediaQuery.paddingOf(context);
    final topPad = isFullScreen ? math.max(8.0, mediaPadding.top) : 4.0;
    final leftPad = isFullScreen ? math.max(12.0, mediaPadding.left) : 6.0;
    final rightPad = isFullScreen ? math.max(12.0, mediaPadding.right) : 6.0;
    final bottomPad = isFullScreen ? math.max(10.0, mediaPadding.bottom) : 4.0;

    final displayedSeconds = _scrubbingBar ? _scrubSeconds : _positionSeconds;
    final playedFraction = _durationSeconds > 0
        ? (displayedSeconds / _durationSeconds).clamp(0.0, 1.0)
        : 0.0;
    final timeStyle = theme.textTheme.labelSmall?.copyWith(
          color: Colors.white,
          fontFeatures: const [FontFeature.tabularFigures()],
          fontWeight: FontWeight.w500,
        ) ??
        const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontFeatures: [FontFeature.tabularFigures()],
          fontWeight: FontWeight.w500,
        );

    final videoSurface = _failed
        ? Center(
            child: Text(
              s.Ath_Play_Failed,
              style: const TextStyle(color: Colors.white70),
            ),
          )
        : value.isInitialized
            ? Center(
                child: AspectRatio(
                  aspectRatio:
                      value.aspectRatio > 0 ? value.aspectRatio : (16 / 9),
                  child: VideoPlayer(_controller),
                ),
              )
            : const SizedBox.expand();

    final overlay = Stack(
      fit: StackFit.expand,
      children: [
        videoSurface,
        if (!_failed)
          GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: _toggleControls,
            onDoubleTap: _isEnded ? _replay : _togglePlayPause,
            child: const SizedBox.expand(),
          ),
        IgnorePointer(
          ignoring: !_controlsVisible && !_failed,
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 220),
            opacity: (_controlsVisible || _failed) ? 1.0 : 0.0,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: DecoratedBox(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x99000000), Colors.transparent],
                      ),
                    ),
                    child: Padding(
                      padding:
                          EdgeInsets.fromLTRB(leftPad, topPad, rightPad, 8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          IconButton(
                            tooltip: s.Open_In_Browser,
                            color: Colors.white,
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.open_in_new_rounded,
                                size: 20),
                            onPressed: () =>
                                unawaited(_exitFullscreenThen(_openExternally)),
                          ),
                          IconButton(
                            tooltip: s.Close,
                            color: Colors.white,
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.close_rounded, size: 22),
                            onPressed: () =>
                                unawaited(_exitFullscreenThen(_close)),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (isFullScreen && value.isInitialized && !_failed)
                  Center(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Material(
                          color: Colors.black45,
                          shape: const CircleBorder(),
                          child: InkWell(
                            key: const ValueKey('exo-seek-back-10'),
                            customBorder: const CircleBorder(),
                            onTap: () => _seekRelative(-10),
                            child: const Tooltip(
                              message: '-10s',
                              child: SizedBox.square(
                                dimension: 44,
                                child: Center(
                                  child: Icon(
                                    Icons.replay_10_rounded,
                                    color: Colors.white,
                                    size: 28,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 28),
                        Material(
                          color: Colors.black45,
                          shape: const CircleBorder(),
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: _isEnded ? _replay : _togglePlayPause,
                            child: _isBuffering
                                ? const SizedBox.square(
                                    dimension: 64,
                                    child: Center(
                                      child: SizedBox.square(
                                        dimension: 34,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 3,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  )
                                : _isEnded
                                    ? Tooltip(
                                        message: s.Video_Replay,
                                        child: const SizedBox.square(
                                          dimension: 64,
                                          child: Center(
                                            child: Icon(
                                              Icons.replay_rounded,
                                              color: Colors.white,
                                              size: 38,
                                            ),
                                          ),
                                        ),
                                      )
                                    : Tooltip(
                                        message: _isPlaying
                                            ? s.Ath_Pause
                                            : s.Ath_Play,
                                        child: SizedBox.square(
                                          dimension: 64,
                                          child: Center(
                                            child: AnimatedIcon(
                                              icon: AnimatedIcons.play_pause,
                                              progress: _playPauseAnim,
                                              color: Colors.white,
                                              size: 42,
                                            ),
                                          ),
                                        ),
                                      ),
                          ),
                        ),
                        const SizedBox(width: 28),
                        Material(
                          color: Colors.black45,
                          shape: const CircleBorder(),
                          child: InkWell(
                            key: const ValueKey('exo-seek-forward-10'),
                            customBorder: const CircleBorder(),
                            onTap: () => _seekRelative(10),
                            child: const Tooltip(
                              message: '+10s',
                              child: SizedBox.square(
                                dimension: 44,
                                child: Center(
                                  child: Icon(
                                    Icons.forward_10_rounded,
                                    color: Colors.white,
                                    size: 28,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (value.isInitialized && !_failed)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: _buildBottomSeekBar(
                      currentSeconds: displayedSeconds,
                      playedFraction: playedFraction,
                      timeStyle: timeStyle,
                      activeColor: theme.colorScheme.primary,
                      leftPad: leftPad,
                      rightPad: rightPad,
                      bottomPad: bottomPad,
                      isFullScreen: isFullScreen,
                      onToggleFullscreen: () {
                        unawaited(
                          widget.onFullScreenChanged?.call(!isFullScreen),
                        );
                        _scheduleAutoHide();
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (_isBuffering &&
            (!isFullScreen || !_controlsVisible || !value.isInitialized))
          const IgnorePointer(
            child: Center(
              child: SizedBox.square(
                dimension: 34,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: Colors.white,
                ),
              ),
            ),
          ),
      ],
    );

    final body = isFullScreen
        ? overlay
        : AspectRatio(
            aspectRatio: value.isInitialized && value.aspectRatio > 0
                ? value.aspectRatio
                : (16 / 9),
            child: overlay,
          );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (isFullScreen && widget.onFullScreenChanged != null) {
          unawaited(widget.onFullScreenChanged!(false));
        } else {
          _close();
        }
      },
      child: body,
    );
  }
}
