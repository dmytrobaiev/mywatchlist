import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/theme_music/theme_player.dart';
import 'package:mywatchlist/widgets/common/custombutton.dart';
import 'package:video_player/video_player.dart';

/// Opens the video of [track] in the same window as the YouTube videos (`showYouTubeVideo`):
/// a rounded dialog over a dimmed page, the close button in its top-right corner, the progress
/// bar in the main colour. The music pauses and the video starts where it was; closing it
/// puts the music back where the video stopped.
Future<void> showThemeVideo(BuildContext context, ThemeTrack track) async {
  final player = ThemePlayer.instance;
  final wasPlaying = player.playing && player.current?.id == track.id;
  final from = player.current?.id == track.id ? player.position.value : Duration.zero;
  await player.pause();
  if (!context.mounted) return;
  player.videoOpen.value = true;
  Duration? end;
  try {
    end = await showDialog<Duration>(
      context: context,
      builder: (context) {
        final size = MediaQuery.of(context).size;
        return AlertDialog(
          insetPadding: EdgeInsets.zero,
          contentPadding: EdgeInsets.zero,
          backgroundColor: Theme.of(context).colorScheme.scrim,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          content: SizedBox(
            width: size.width,
            child: ThemeVideoPlayer(track: track, start: from),
          ),
        );
      },
    );
  } finally {
    player.videoOpen.value = false;
  }
  if (end != null && player.current?.id == track.id) {
    await player.seek(end);
    if (wasPlaying) await player.toggle();
  }
}

/// The video and its controls, YouTube-player style: a tap shows the controls (play/pause in
/// the middle, the time and the progress bar at the bottom) for 3 seconds. Pops with the
/// position it stopped at.
class ThemeVideoPlayer extends StatefulWidget {
  final ThemeTrack track;
  final Duration start;

  const ThemeVideoPlayer({super.key, required this.track, this.start = Duration.zero});

  @override
  State<ThemeVideoPlayer> createState() => _ThemeVideoPlayerState();
}

class _ThemeVideoPlayerState extends State<ThemeVideoPlayer> {
  late final VideoPlayerController _controller =
      VideoPlayerController.networkUrl(Uri.parse(widget.track.theme.main.video));
  bool _failed = false;
  bool _controls = true;
  Timer? _hide;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_changed);
    _controller.initialize().then((_) async {
      if (!mounted) return;
      if (widget.start > Duration.zero) await _controller.seekTo(widget.start);
      await _controller.play();
      _scheduleHide();
    }, onError: (_) {
      if (mounted) setState(() => _failed = true);
    });
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _scheduleHide() {
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 3), () {
      if (mounted && _controller.value.isPlaying) setState(() => _controls = false);
    });
  }

  @override
  void dispose() {
    _hide?.cancel();
    _controller.removeListener(_changed);
    _controller.dispose();
    super.dispose();
  }

  void _close() => Navigator.of(context).pop(_controller.value.position);

  static String _time(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    final scheme = Theme.of(context).colorScheme;
    final value = _controller.value;
    final aspectRatio = MediaQuery.of(context).size.aspectRatio;
    final video = _failed
        ? AspectRatio(
            aspectRatio: 16 / 9,
            child: Center(
              child: Text(s.Ath_Play_Failed, style: const TextStyle(color: Colors.white70)),
            ),
          )
        : value.isInitialized
            ? AspectRatio(aspectRatio: value.aspectRatio, child: VideoPlayer(_controller))
            : const AspectRatio(
                aspectRatio: 16 / 9,
                child: Center(child: CircularProgressIndicator(color: Colors.white)),
              );
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Stack(
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              setState(() => _controls = !_controls);
              if (_controls) _scheduleHide();
            },
            child: Stack(
              alignment: Alignment.center,
              children: [
                video,
                if (value.isInitialized)
                  Positioned.fill(
                    child: AnimatedOpacity(
                      opacity: _controls ? 1 : 0,
                      duration: const Duration(milliseconds: 200),
                      child: IgnorePointer(
                        ignoring: !_controls,
                        child: ColoredBox(
                          color: Colors.black.withValues(alpha: .35),
                          child: Stack(
                            children: [
                              Center(
                                child: IconButton(
                                  iconSize: 56,
                                  color: Colors.white,
                                  tooltip: value.isPlaying ? s.Ath_Pause : s.Ath_Play,
                                  onPressed: () {
                                    value.isPlaying ? _controller.pause() : _controller.play();
                                    _scheduleHide();
                                  },
                                  icon: Icon(value.isPlaying
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded),
                                ),
                              ),
                              Positioned(
                                left: 12,
                                right: 12,
                                bottom: 6,
                                child: Row(
                                  children: [
                                    Text(
                                      '${_time(value.position)} / ${_time(value.duration)}',
                                      style: const TextStyle(color: Colors.white, fontSize: 12),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                if (value.isInitialized)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: VideoProgressIndicator(
                      _controller,
                      allowScrubbing: true,
                      padding: const EdgeInsets.only(top: 8),
                      colors: VideoProgressColors(
                        playedColor: scheme.primary,
                        bufferedColor: Colors.white38,
                        backgroundColor: Colors.white12,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          // Same close button and place as the YouTube player's.
          Positioned(
            right: 10,
            top: aspectRatio > 1 ? MediaQuery.of(context).size.height * 0.1 : 40,
            child: ShadowButton(
              padding: const EdgeInsets.all(10),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              onPressed: _close,
              child: const Icon(Icons.close),
            ),
          ),
        ],
      ),
    );
  }
}
