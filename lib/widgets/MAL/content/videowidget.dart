import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mywatchlist/constants/constants.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_anime_videos.dart';
import 'package:mywatchlist/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/widgets/common/custombutton.dart';
import 'package:youtube_player_flutter/youtube_player_flutter.dart';

class VideoTile {
  final String? title;
  final String? url;
  final String? imageUrl;
  VideoTile(this.title, this.url, this.imageUrl);

  /// Extract YouTube video ID from an embed URL and build a proper VideoTile
  /// with thumbnail and watch URL when the API returns nulls.
  static VideoTile fromTrailer(String? title, Trailer? trailer) {
    String? url = trailer?.url;
    String? imageUrl = trailer?.images?.largeImageUrl ??
        trailer?.images?.maximumImageUrl ??
        trailer?.images?.mediumImageUrl ??
        trailer?.images?.imageUrl;

    // Fallback: extract video ID from embed_url
    if ((url == null || imageUrl == null) && trailer?.embedUrl != null) {
      final videoId = _extractYoutubeId(trailer!.embedUrl!);
      if (videoId != null) {
        url ??= 'https://www.youtube.com/watch?v=$videoId';
        imageUrl ??= 'https://img.youtube.com/vi/$videoId/hqdefault.jpg';
      }
    }

    // Fallback: build thumbnail from youtube_id
    if ((url == null || imageUrl == null) && trailer?.youtubeId != null) {
      url ??= 'https://www.youtube.com/watch?v=${trailer!.youtubeId}';
      imageUrl ??= 'https://img.youtube.com/vi/${trailer!.youtubeId}/hqdefault.jpg';
    }

    return VideoTile(title, url, imageUrl);
  }

  static String? _extractYoutubeId(String embedUrl) {
    final regex = RegExp(r'/embed/([a-zA-Z0-9_-]+)');
    final match = regex.firstMatch(embedUrl);
    return match?.group(1);
  }
}

class VideosWidget extends StatefulWidget {
  final AnimeVideos? videos;
  final double horizPadding;
  final List<ThemeSong>? openingSongs;
  final List<ThemeSong>? endingSongs;

  /// Picture (usually the cover) shown on a video that has no thumbnail.
  final String? fallbackImageUrl;

  const VideosWidget({
    required this.horizPadding,
    this.videos,
    Key? key,
    this.openingSongs,
    this.endingSongs,
    this.fallbackImageUrl,
  }) : super(key: key);

  @override
  State<VideosWidget> createState() => _VideosWidgetState();
}

class _VideosWidgetState extends State<VideosWidget> {
  int pageIndex = 0;

  @override
  Widget build(BuildContext context) {
    final pages = <(String, Widget Function())>[
      if (!nullOrEmpty(widget.videos?.promo))
        (S.current.Promotional, () => promoWidget),
      if (!nullOrEmpty(widget.videos?.musicVideos))
        (S.current.Music_Videos, () => musicVidoeWidget),
      if (!nullOrEmpty(widget.videos?.episodes))
        (S.current.Episodes, () => episodesWidget),
      if (!nullOrEmpty(widget.openingSongs))
        (S.current.Opening_Songs, () => themesWidget(widget.openingSongs!)),
      if (!nullOrEmpty(widget.endingSongs))
        (S.current.Ending_Songs, () => themesWidget(widget.endingSongs!)),
    ];
    if (pages.isEmpty) return const SizedBox.shrink();
    final index = pageIndex.clamp(0, pages.length - 1);
    return DefaultTabController(
      key: ValueKey(pages.length),
      length: pages.length,
      initialIndex: index,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TabBar(
            isScrollable: true,
            onTap: (i) => setState(() => pageIndex = i),
            tabAlignment: TabAlignment.start,
            padding: EdgeInsets.symmetric(horizontal: widget.horizPadding),
            tabs: [
              for (final page in pages)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 6),
                  child: Text(page.$1, style: const TextStyle(fontSize: 13.0)),
                ),
            ],
          ),
          const SizedBox(height: 20),
          KeyedSubtree(key: ValueKey(index), child: pages[index].$2()),
        ],
      ),
    );
  }

  Widget get promoWidget {
    return videoTiles(widget.videos!.promo
            ?.map((e) => VideoTile.fromTrailer(e.title, e.trailer))
            .toList() ??
        []);
  }

  Widget get musicVidoeWidget {
    return videoTiles(widget.videos?.musicVideos
            ?.map((e) => VideoTile.fromTrailer(e.title, e.video))
            .toList() ??
        []);
  }

  Widget get episodesWidget {
    return videoTiles(
        widget.videos!.episodes
                ?.map((e) => VideoTile(
                    '${e.episode}: ${e.title}', e.url, e.images?.jpg?.imageUrl))
                .toList() ??
            [],
        false);
  }

  Widget videoTiles(List<VideoTile> tiles, [bool useYTIcon = true]) {
    final borderRadius = BorderRadius.circular(6);
    final surface = Theme.of(context).colorScheme.surfaceContainerHighest;
    return SizedBox(
      height: 170,
      child: ListView.builder(
        itemCount: tiles.length,
        padding: EdgeInsets.symmetric(horizontal: widget.horizPadding + 10),
        scrollDirection: Axis.horizontal,
        itemBuilder: (_, i) {
          final tile = tiles[i];
          final imageUrl = !nullOrEmpty(tile.imageUrl)
              ? tile.imageUrl
              : widget.fallbackImageUrl;
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 7),
            child: SizedBox(
              width: 200,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    height: 140,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: AppImage(
                            url: imageUrl,
                            width: 200,
                            height: 140,
                            borderRadius: borderRadius,
                            placeholderColor: surface,
                            errorWidget: (_) => DecoratedBox(
                              decoration: BoxDecoration(
                                color: surface,
                                borderRadius: borderRadius,
                              ),
                            ),
                          ),
                        ),
                        Positioned.fill(
                          child: Material(
                            type: MaterialType.transparency,
                            child: _videoInkWell(tile, borderRadius, useYTIcon),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  title(tile.title, textOverflow: TextOverflow.ellipsis),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _videoInkWell(VideoTile tile, BorderRadius borderRadius, bool useYTIcon) {
    final url = tile.url;
    return InkWell(
      borderRadius: borderRadius,
      onTap: url == null ? null : () => showYouTubeVideo(url: url, context: context),
      child: Stack(
        children: [
          Align(
            alignment: Alignment.bottomLeft,
            child: _videoIconWidget(borderRadius, useYTIcon),
          ),
          if (url != null) _copyButton(url),
        ],
      ),
    );
  }

  Positioned _copyButton(String url) {
    return Positioned(
      top: 5.0,
      left: 5.0,
      child: SizedBox(
        height: 30.0,
        width: 30.0,
        child: IconButton.filledTonal(
          tooltip: S.current.Copy,
          onPressed: () => Clipboard.setData(ClipboardData(text: url)),
          icon: const Icon(Icons.copy),
          iconSize: 14.0,
        ),
      ),
    );
  }

  Container _videoIconWidget([
    BorderRadius? borderRadius,
    bool useYTIcon = true,
  ]) {
    return Container(
      height: 50,
      width: 50,
      decoration: BoxDecoration(borderRadius: borderRadius),
      child: ClipRRect(
        borderRadius: borderRadius ?? BorderRadius.circular(6),
        child: Image.asset(useYTIcon
            ? 'assets/images/youtube.png'
            : 'assets/images/mal-icon.png'),
      ),
    );
  }

  Widget themesWidget(List<ThemeSong> data) {
    return SizedBox(
      height: 170,
      child: GridView.builder(
        itemCount: data.length,
        scrollDirection: Axis.horizontal,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          childAspectRatio: .3,
          mainAxisSpacing: 2,
          crossAxisSpacing: 0,
          crossAxisCount: 2,
        ),
        padding: EdgeInsets.symmetric(
            horizontal: widget.horizPadding + 10, vertical: 4),
        itemBuilder: (context, index) => _buildThemeSongTile(data[index]),
      ),
    );
  }

  Widget _buildThemeSongTile(ThemeSong song) {
    return Card(
      child: InkWell(
        onTap: () {
          var songname = getSongName(song.name);
          launchURLWithConfirmation(
              'https://www.youtube.com/results?search_query=' +
                  Uri.encodeQueryComponent(songname ?? song.name ?? ''),
              context: context);
        },
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(8.0),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.start,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _videoIconWidget(),
              const SizedBox(width: 10),
              Expanded(
                child: title(
                  song.name ?? '',
                  textOverflow: TextOverflow.fade,
                  selectable: false,
                ),
              ),
              ToolTipButton(
                onTap: () => Clipboard.setData(ClipboardData(text: song.name!)),
                padding: const EdgeInsets.symmetric(horizontal: 5),
                usePadding: true,
                child: const Icon(
                  Icons.copy,
                  size: 16,
                ),
                message: S.current.Copy,
              )
            ],
          ),
        ),
      ),
    );
  }

  String? getSongName(String? text) {
    try {
      text = text?.substring(text.indexOf('"') + 1) ?? '';
      return text.substring(0, text.indexOf('"'));
    } catch (e) {}
    return null;
  }
}

Future<void> _restorePortraitOrientation() async {
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  await SystemChrome.setPreferredOrientations(const [
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
  unawaited(Future<void>.delayed(const Duration(milliseconds: 450), () {
    SystemChrome.setPreferredOrientations(const []);
  }));
}

/// Pure helpers & tuning constants for the minimal embedded video overlay.
class VideoPlayerOverlayMath {
  VideoPlayerOverlayMath._();

  /// Seconds spanned by a full player-width horizontal drag (reduced from the
  /// package default 120 s for finer control on mobile screens).
  static const double seekWidthSeconds = 60.0;

  /// Seconds jumped by a left/right double-tap.
  static const double doubleTapSeekSeconds = 10.0;

  static double computeDragDelta({
    required double dx,
    required double width,
  }) {
    if (width <= 0) return 0;
    return (dx / width) * seekWidthSeconds;
  }

  static String formatTimestamp(Duration duration) {
    final total = math.max(0, duration.inSeconds);
    final h = total ~/ 3600;
    final m = ((total % 3600) ~/ 60).toString().padLeft(2, '0');
    final s = (total % 60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  static String formatSeekDelta(double deltaSeconds) {
    final abs = deltaSeconds.abs().round();
    final sign = deltaSeconds >= 0 ? '+' : '-';
    final m = abs ~/ 60;
    final s = abs % 60;
    return m > 0 ? '$sign$m:${s.toString().padLeft(2, '0')}' : '$sign${s}s';
  }
}

/// Extra CSS selectors injected into the WebView to hide native player chrome
/// during pause, unpause, buffering, and seeking.
const Set<PlayerElement> _hiddenNativeChromeElements = {
  PlayerElement.custom(
    '.ytp-chrome-top, '
    '.ytp-chrome-bottom, '
    '.ytp-gradient-top, '
    '.ytp-gradient-bottom, '
    '.ytp-bezel, '
    '.ytp-bezel-text-wrapper, '
    '.ytp-cued-thumbnail-overlay, '
    '.ytp-large-play-button, '
    '.ytp-spinner, '
    '.ytp-paid-content-overlay, '
    '.ytp-show-cards-title, '
    '.ytp-title, '
    '.ytp-pause-overlay, '
    '.ytp-pause-overlay-container, '
    '.ytp-ce-element, '
    '.ytp-endscreen-content, '
    '.ytm-player-controls, '
    '.player-controls-top, '
    '.player-controls-middle, '
    '.player-controls-bottom, '
    '.ytwPlayerOverlayLayout',
  ),
};

Future<void> showYouTubeVideo({
  required String url,
  required BuildContext context,
}) async {
  final videoId = YoutubePlayerController.convertUrlToId(url);

  // The embedded player is opt-in (allowYoutubePlayer); otherwise open externally.
  if (videoId != null && Preferences.general.allowYoutubePlayer) {
    var failed = false;
    var openExternally = false;
    var wasFullScreen = false;
    BuildContext? dialogContext;

    void closeDialog() {
      final open = dialogContext;
      if (open != null && open.mounted) {
        Navigator.of(open).pop();
      }
    }

    void handleFailure() {
      if (failed) return;
      failed = true;
      closeDialog();
    }

    final controller = YoutubePlayerController.fromVideoId(
      videoId: videoId,
      autoPlay: true,
      params: const YoutubePlayerParams(
        mute: false,
        enableCaption: true,
        showControls: false,
        showFullscreenButton: false,
        showVideoAnnotations: false,
        strictRelatedVideos: true,
        customElements: _hiddenNativeChromeElements,
      ),
      elementVisibility: (_) => false,
      onLoadError: (_) => handleFailure(),
    );

    final sub = controller.stream.listen((value) {
      if (value.hasError || value.loadError != null) {
        handleFailure();
      }
    });

    try {
      await showDialog<void>(
        context: context,
        barrierColor: Colors.black87,
        builder: (ctx) {
          dialogContext = ctx;
          return Dialog(
            backgroundColor: Colors.black,
            surfaceTintColor: Colors.transparent,
            insetPadding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 24),
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            child: YoutubePlayer(
              controller: controller,
              aspectRatio: 16 / 9,
              autoPlayWhenVisible: false,
              backgroundColor: Colors.black,
              onFullScreenChanged: (isFullScreen) {
                if (isFullScreen) {
                  wasFullScreen = true;
                } else if (wasFullScreen) {
                  wasFullScreen = false;
                  unawaited(_restorePortraitOrientation());
                }
              },
              builder: (playerContext, player, ctrl) => _MinimalVideoOverlay(
                player: player,
                controller: ctrl,
                onOpenExternally: () {
                  openExternally = true;
                  closeDialog();
                },
                onClose: closeDialog,
              ),
            ),
          );
        },
      );
    } finally {
      await sub.cancel();
      controller.close();
      if (wasFullScreen) {
        await _restorePortraitOrientation();
      } else {
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      }
    }

    if ((failed || openExternally) && context.mounted) {
      launchURLWithConfirmation(url, context: context);
    }
  } else {
    launchURLWithConfirmation(url, context: context);
  }
}

class _MinimalVideoOverlay extends StatefulWidget {
  final Widget player;
  final YoutubePlayerController controller;
  final VoidCallback onOpenExternally;
  final VoidCallback onClose;

  const _MinimalVideoOverlay({
    required this.player,
    required this.controller,
    required this.onOpenExternally,
    required this.onClose,
  });

  @override
  State<_MinimalVideoOverlay> createState() => _MinimalVideoOverlayState();
}

class _MinimalVideoOverlayState extends State<_MinimalVideoOverlay>
    with SingleTickerProviderStateMixin {
  static const Duration _autoHideDelay = Duration(seconds: 3);

  late final AnimationController _playPauseAnim;
  StreamSubscription<YoutubePlayerValue>? _valueSub;
  StreamSubscription<YoutubeVideoState>? _videoStateSub;

  bool _controlsVisible = true;
  Timer? _hideTimer;

  PlayerState _playerState = PlayerState.unknown;
  double _positionSeconds = 0;
  double _durationSeconds = 0;
  double _loadedFraction = 0;

  // Seek bar scrubbing state
  bool _scrubbingBar = false;
  double _scrubSeconds = 0;
  Timer? _seekHoldTimer;

  // Horizontal drag seek & double-tap seek toast state
  double? _dragDeltaSeconds;
  double _dragStartX = 0;
  double _dragStartSeconds = 0;
  Offset? _lastDoubleTapPosition;
  double? _toastDeltaSeconds;
  double? _toastTargetSeconds;
  Timer? _toastTimer;

  bool get _isPlaying => _playerState == PlayerState.playing;
  bool get _isBuffering => _playerState == PlayerState.buffering;

  @override
  void initState() {
    super.initState();
    _playerState = widget.controller.value.playerState;
    _positionSeconds = widget.controller.currentTime;
    _loadedFraction = widget.controller.videoLoadedFraction;
    _durationSeconds = _readDurationSeconds();

    _playPauseAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
      value: _isPlaying ? 1.0 : 0.0,
    );

    _valueSub = widget.controller.stream.listen(_onPlayerValue);
    _videoStateSub = widget.controller.videoStateStream.listen(_onVideoState);
    if (_isPlaying) _scheduleAutoHide();
  }

  double _readDurationSeconds() =>
      widget.controller.metadata.duration.inMilliseconds / 1000.0;

  void _onPlayerValue(YoutubePlayerValue value) {
    if (!mounted) return;
    final state = value.playerState;
    final duration = value.metaData.duration.inMilliseconds / 1000.0;
    final stateChanged = state != _playerState;
    if (stateChanged) {
      _playerState = state;
      if (_isPlaying) {
        _playPauseAnim.forward();
        _scheduleAutoHide();
      } else {
        _playPauseAnim.reverse();
        if (state == PlayerState.paused ||
            state == PlayerState.buffering ||
            state == PlayerState.ended) {
          _hideTimer?.cancel();
          _controlsVisible = true;
        }
      }
    }
    if (duration > 0) _durationSeconds = duration;
    if (stateChanged || duration > 0) setState(() {});
  }

  void _onVideoState(YoutubeVideoState state) {
    if (!mounted) return;
    final pos = state.position.inMilliseconds / 1000.0;
    final dur = _readDurationSeconds();
    if (_scrubbingBar) {
      if ((pos - _scrubSeconds).abs() < 1.0) {
        _seekHoldTimer?.cancel();
        _scrubbingBar = false;
      } else {
        return;
      }
    }
    setState(() {
      _positionSeconds = pos;
      _loadedFraction = state.loadedFraction.clamp(0.0, 1.0);
      if (dur > 0) _durationSeconds = dur;
    });
  }

  void _scheduleAutoHide() {
    _hideTimer?.cancel();
    if (!_isPlaying) return;
    _hideTimer = Timer(_autoHideDelay, () {
      if (mounted && _isPlaying && !_scrubbingBar && _dragDeltaSeconds == null) {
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
      widget.controller.pauseVideo();
    } else {
      widget.controller.playVideo();
    }
    _scheduleAutoHide();
  }

  void _showSeekToast(double delta, double target, {bool persist = false}) {
    _toastTimer?.cancel();
    setState(() {
      _toastDeltaSeconds = delta;
      _toastTargetSeconds = target;
    });
    if (!persist) {
      _toastTimer = Timer(const Duration(milliseconds: 900), () {
        if (mounted) {
          setState(() {
            _toastDeltaSeconds = null;
            _toastTargetSeconds = null;
          });
        }
      });
    }
  }

  void _onDoubleTap() {
    final pos = _lastDoubleTapPosition;
    final width = context.size?.width ?? 0;
    if (pos == null || width <= 0 || _durationSeconds <= 0) return;
    final delta = pos.dx < width / 2
        ? -VideoPlayerOverlayMath.doubleTapSeekSeconds
        : VideoPlayerOverlayMath.doubleTapSeekSeconds;
    final base = _scrubbingBar ? _scrubSeconds : _positionSeconds;
    final target = (base + delta).clamp(0.0, _durationSeconds);
    widget.controller.seekTo(seconds: target, allowSeekAhead: true);
    setState(() => _positionSeconds = target);
    _showSeekToast(delta, target);
  }

  void _onHorizontalDragStart(DragStartDetails details) {
    if (_durationSeconds <= 0) return;
    _hideTimer?.cancel();
    _dragStartX = details.localPosition.dx;
    _dragStartSeconds = _positionSeconds;
    _dragDeltaSeconds = 0;
    _showSeekToast(0, _dragStartSeconds, persist: true);
  }

  void _onHorizontalDragUpdate(DragUpdateDetails details) {
    if (_dragDeltaSeconds == null) return;
    final width = context.size?.width ?? 1;
    final dx = details.localPosition.dx - _dragStartX;
    final delta = VideoPlayerOverlayMath.computeDragDelta(dx: dx, width: width);
    final target = (_dragStartSeconds + delta).clamp(0.0, _durationSeconds);
    _dragDeltaSeconds = target - _dragStartSeconds;
    _showSeekToast(_dragDeltaSeconds!, target, persist: true);
  }

  void _onHorizontalDragEnd(DragEndDetails _) {
    final delta = _dragDeltaSeconds;
    if (delta == null) return;
    final target = (_dragStartSeconds + delta).clamp(0.0, _durationSeconds);
    _dragDeltaSeconds = null;
    widget.controller.seekTo(seconds: target, allowSeekAhead: true);
    setState(() => _positionSeconds = target);
    _showSeekToast(delta, target);
    _scheduleAutoHide();
  }

  void _onHorizontalDragCancel() {
    if (_dragDeltaSeconds == null) return;
    _dragDeltaSeconds = null;
    _toastTimer?.cancel();
    setState(() {
      _toastDeltaSeconds = null;
      _toastTargetSeconds = null;
    });
    _scheduleAutoHide();
  }

  void _onVerticalDragEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    final fullScreen = YoutubeFullScreen.of(context, listen: false);
    if (velocity < -150) {
      fullScreen.enter();
    } else if (velocity > 150) {
      fullScreen.exit();
    }
  }

  void _exitFullscreenThen(VoidCallback action) {
    final fullScreen = YoutubeFullScreen.maybeOf(context, listen: false);
    if (fullScreen != null && fullScreen.isFullScreen) {
      fullScreen.exit();
      WidgetsBinding.instance.addPostFrameCallback((_) => action());
    } else {
      action();
    }
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _seekHoldTimer?.cancel();
    _toastTimer?.cancel();
    _valueSub?.cancel();
    _videoStateSub?.cancel();
    _playPauseAnim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fullScreen = YoutubeFullScreen.of(context);
    final isFullScreen = fullScreen.isFullScreen;
    final mediaPadding = MediaQuery.paddingOf(context);
    final topPad = isFullScreen ? math.max(8.0, mediaPadding.top) : 4.0;
    final leftPad = isFullScreen ? math.max(16.0, mediaPadding.left) : 10.0;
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

    return Stack(
      fit: StackFit.expand,
      children: [
        widget.player,
        GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: _toggleControls,
          onDoubleTapDown: (d) => _lastDoubleTapPosition = d.localPosition,
          onDoubleTap: _onDoubleTap,
          onHorizontalDragStart: _onHorizontalDragStart,
          onHorizontalDragUpdate: _onHorizontalDragUpdate,
          onHorizontalDragEnd: _onHorizontalDragEnd,
          onHorizontalDragCancel: _onHorizontalDragCancel,
          onVerticalDragEnd: _onVerticalDragEnd,
          child: const SizedBox.expand(),
        ),
        IgnorePointer(
          ignoring: !_controlsVisible,
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 220),
            opacity: _controlsVisible ? 1.0 : 0.0,
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Top-right actions (open externally + close) directly inside player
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
                      padding: EdgeInsets.fromLTRB(leftPad, topPad, rightPad, 8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          IconButton(
                            tooltip: S.current.Open_In_Browser,
                            color: Colors.white,
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.open_in_new_rounded, size: 20),
                            onPressed: () =>
                                _exitFullscreenThen(widget.onOpenExternally),
                          ),
                          IconButton(
                            tooltip: S.current.Close,
                            color: Colors.white,
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.close_rounded, size: 22),
                            onPressed: () => _exitFullscreenThen(widget.onClose),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                // Center single play/pause button
                if (!_isBuffering)
                  Center(
                    child: Material(
                      color: Colors.black45,
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: _togglePlayPause,
                        child: SizedBox.square(
                          dimension: 52,
                          child: Center(
                            child: AnimatedIcon(
                              icon: AnimatedIcons.play_pause,
                              progress: _playPauseAnim,
                              color: Colors.white,
                              size: 34,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                // Bottom single-row CloudStream-style timestamp + seekbar + fullscreen
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: DecoratedBox(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        colors: [Color(0xB3000000), Colors.transparent],
                      ),
                    ),
                    child: Padding(
                      padding:
                          EdgeInsets.fromLTRB(leftPad, 10, rightPad, bottomPad),
                      child: Row(
                        children: [
                          Text(
                            VideoPlayerOverlayMath.formatTimestamp(
                              Duration(milliseconds: (displayedSeconds * 1000).round()),
                            ),
                            style: timeStyle,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _MinimalSeekBar(
                              played: playedFraction,
                              buffered: _loadedFraction,
                              activeColor: theme.colorScheme.primary,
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
                                widget.controller
                                    .seekTo(seconds: target, allowSeekAhead: true);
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
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            VideoPlayerOverlayMath.formatTimestamp(
                              Duration(milliseconds: (_durationSeconds * 1000).round()),
                            ),
                            style: timeStyle.copyWith(color: Colors.white70),
                          ),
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
                            onPressed: () {
                              fullScreen.toggle();
                              _scheduleAutoHide();
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_isBuffering)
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
        if (_toastDeltaSeconds != null && _toastTargetSeconds != null)
          IgnorePointer(
            child: Center(
              child: _SeekToastPill(
                deltaSeconds: _toastDeltaSeconds!,
                targetSeconds: _toastTargetSeconds!,
              ),
            ),
          ),
      ],
    );
  }
}

class _MinimalSeekBar extends StatelessWidget {
  final double played;
  final double buffered;
  final Color activeColor;
  final ValueChanged<double> onScrubStart;
  final ValueChanged<double> onScrubUpdate;
  final ValueChanged<double> onScrubEnd;

  const _MinimalSeekBar({
    required this.played,
    required this.buffered,
    required this.activeColor,
    required this.onScrubStart,
    required this.onScrubUpdate,
    required this.onScrubEnd,
  });

  double _fraction(double dx, double width) =>
      width <= 0 ? 0.0 : (dx / width).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) {
            final f = _fraction(d.localPosition.dx, width);
            onScrubStart(f);
            onScrubEnd(f);
          },
          onHorizontalDragStart: (d) =>
              onScrubStart(_fraction(d.localPosition.dx, width)),
          onHorizontalDragUpdate: (d) =>
              onScrubUpdate(_fraction(d.localPosition.dx, width)),
          onHorizontalDragEnd: (_) => onScrubEnd(played),
          child: SizedBox(
            height: 28,
            child: Center(
              child: CustomPaint(
                size: const Size(double.infinity, 3),
                painter: _MinimalSeekBarPainter(
                  played: played,
                  buffered: buffered,
                  activeColor: activeColor,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _MinimalSeekBarPainter extends CustomPainter {
  final double played;
  final double buffered;
  final Color activeColor;

  const _MinimalSeekBarPainter({
    required this.played,
    required this.buffered,
    required this.activeColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const radius = Radius.circular(1.5);
    RRect bar(double fraction) => RRect.fromRectAndRadius(
          Rect.fromLTWH(0, 0, size.width * fraction.clamp(0.0, 1.0), size.height),
          radius,
        );

    canvas.drawRRect(bar(1), Paint()..color = Colors.white24);
    if (buffered > 0) {
      canvas.drawRRect(bar(buffered), Paint()..color = Colors.white70);
    }
    final activePaint = Paint()..color = activeColor;
    if (played > 0) {
      canvas.drawRRect(bar(played), activePaint);
    }
    canvas.drawCircle(
      Offset(size.width * played.clamp(0.0, 1.0), size.height / 2),
      5.5,
      activePaint,
    );
  }

  @override
  bool shouldRepaint(_MinimalSeekBarPainter old) =>
      old.played != played ||
      old.buffered != buffered ||
      old.activeColor != activeColor;
}

class _SeekToastPill extends StatelessWidget {
  final double deltaSeconds;
  final double targetSeconds;

  const _SeekToastPill({
    required this.deltaSeconds,
    required this.targetSeconds,
  });

  @override
  Widget build(BuildContext context) {
    final target = VideoPlayerOverlayMath.formatTimestamp(
      Duration(milliseconds: (targetSeconds * 1000).round()),
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.black54,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            deltaSeconds >= 0
                ? Icons.fast_forward_rounded
                : Icons.fast_rewind_rounded,
            color: Colors.white,
            size: 18,
          ),
          const SizedBox(width: 6),
          Text(
            VideoPlayerOverlayMath.formatSeekDelta(deltaSeconds),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w600,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: 6),
          Text(
            '($target)',
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 13,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
