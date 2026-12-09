import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mywatchlist/constants/constants.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/loading/shimmercolor.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_anime_videos.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_json.dart' show jikanYoutubeId;
import 'package:mywatchlist/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/utils/web_launcher.dart' show openInBrowser;
import 'package:mywatchlist/widgets/common/custombutton.dart';
import 'package:youtube_player_flutter/youtube_player_flutter.dart';

class VideoTile {
  final String? title;
  final String? url;
  final String? imageUrl;
  final String? fallbackThumbnailUrl;
  final DateTime? publishedAt;
  final int? sortOrder;

  VideoTile(
    this.title,
    this.url,
    this.imageUrl, {
    this.fallbackThumbnailUrl,
    this.publishedAt,
    this.sortOrder,
  });

  static String? _clean(String? value) {
    final trimmed = value?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  /// Extract YouTube video ID from youtubeId, embed_url, or watch URL and build
  /// a VideoTile preferring uncropped 16:9 thumbnails (`maxresdefault` /
  /// `mqdefault`) with `hqdefault.jpg` fallback.
  static VideoTile fromTrailer(String? title, Trailer? trailer) {
    String? url = _clean(trailer?.url);
    String? imageUrl = _clean(trailer?.images?.maximumImageUrl) ??
        _clean(trailer?.images?.mediumImageUrl) ??
        _clean(trailer?.images?.largeImageUrl) ??
        _clean(trailer?.images?.imageUrl);

    final videoId = _clean(trailer?.youtubeId) ??
        _extractYoutubeId(trailer?.embedUrl) ??
        _extractYoutubeId(trailer?.url);

    String? hqThumb;
    if (videoId != null) {
      url ??= 'https://www.youtube.com/watch?v=$videoId';
      hqThumb = 'https://img.youtube.com/vi/$videoId/hqdefault.jpg';
      imageUrl ??= hqThumb;
    }

    final fallbackThumbnailUrl =
        (hqThumb != null && hqThumb != imageUrl) ? hqThumb : null;

    return VideoTile(
      title,
      url,
      imageUrl,
      fallbackThumbnailUrl: fallbackThumbnailUrl,
      publishedAt: trailer?.publishedAt,
    );
  }

  /// Orders video tiles from oldest to newest:
  /// - Uses [publishedAt] ascending when available (e.g. Tenrai promos/MVs).
  /// - Uses [sortOrder] ascending when available (e.g. episode `mal_id`).
  /// - Falls back to reversing the API's newest-first order when undated.
  @visibleForTesting
  static List<VideoTile> orderOldestFirst(List<VideoTile> tiles) {
    if (tiles.length <= 1) return tiles;
    final indexed = [
      for (var i = 0; i < tiles.length; i++) (tile: tiles[i], index: i),
    ];
    final hasDates = tiles.any((t) => t.publishedAt != null);
    if (hasDates) {
      indexed.sort((a, b) {
        final da = a.tile.publishedAt;
        final db = b.tile.publishedAt;
        if (da != null && db != null) {
          final cmp = da.compareTo(db);
          if (cmp != 0) return cmp;
          // Tie-break preserving oldest-first relative to API newest-first order.
          return b.index.compareTo(a.index);
        }
        if (da != null) return -1;
        if (db != null) return 1;
        return b.index.compareTo(a.index);
      });
      return [for (final e in indexed) e.tile];
    }
    final hasOrder = tiles.any((t) => t.sortOrder != null);
    if (hasOrder) {
      indexed.sort((a, b) {
        final oa = a.tile.sortOrder;
        final ob = b.tile.sortOrder;
        if (oa != null && ob != null) {
          final cmp = oa.compareTo(ob);
          if (cmp != 0) return cmp;
        } else if (oa != null) {
          return -1;
        } else if (ob != null) {
          return 1;
        }
        return b.index.compareTo(a.index);
      });
      return [for (final e in indexed) e.tile];
    }
    return tiles.reversed.toList();
  }

  /// Orders video tiles from newest to oldest (for Promos):
  /// - Uses [publishedAt] descending when available.
  /// - Falls back to [sortOrder] descending when present.
  /// - Preserves the API's newest-first order when undated.
  @visibleForTesting
  static List<VideoTile> orderNewestFirst(List<VideoTile> tiles) {
    if (tiles.length <= 1) return tiles;
    final hasDates = tiles.any((t) => t.publishedAt != null);
    final hasSort = tiles.any((t) => t.sortOrder != null);
    if (!hasDates && !hasSort) return List<VideoTile>.of(tiles);
    final indexed = [
      for (var i = 0; i < tiles.length; i++) (tile: tiles[i], index: i),
    ];
    indexed.sort((a, b) {
      if (hasDates) {
        final da = a.tile.publishedAt;
        final db = b.tile.publishedAt;
        if (da != null && db != null) {
          final cmp = db.compareTo(da);
          if (cmp != 0) return cmp;
          return a.index.compareTo(b.index);
        }
        if (da != null) return -1;
        if (db != null) return 1;
      }
      if (hasSort) {
        final sa = a.tile.sortOrder;
        final sb = b.tile.sortOrder;
        if (sa != null && sb != null) {
          final cmp = sb.compareTo(sa);
          if (cmp != 0) return cmp;
          return a.index.compareTo(b.index);
        }
        if (sa != null) return -1;
        if (sb != null) return 1;
      }
      return a.index.compareTo(b.index);
    });
    return [for (final e in indexed) e.tile];
  }

  static String? _extractYoutubeId(String? rawUrl) {
    final cleaned = _clean(rawUrl);
    if (cleaned == null) return null;
    return jikanYoutubeId(cleaned) ??
        RegExp(r'/embed/([a-zA-Z0-9_-]+)').firstMatch(cleaned)?.group(1);
  }
}

class VideosWidget extends StatefulWidget {
  static const double promoThumbHeight = 140.0;

  final AnimeVideos? videos;
  final double horizPadding;
  final List<ThemeSong>? openingSongs;
  final List<ThemeSong>? endingSongs;

  /// Picture (usually the cover) shown on a video that has no thumbnail.
  final String? fallbackImageUrl;

  const VideosWidget({
    required this.horizPadding,
    this.videos,
    super.key,
    this.openingSongs,
    this.endingSongs,
    this.fallbackImageUrl,
  });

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
    final raw = widget.videos!.promo
            ?.map((e) => VideoTile.fromTrailer(e.title, e.trailer))
            .toList() ??
        [];
    return videoTiles(VideoTile.orderNewestFirst(raw));
  }

  Widget get musicVidoeWidget {
    final raw = widget.videos?.musicVideos
            ?.map((e) => VideoTile.fromTrailer(e.title, e.video))
            .toList() ??
        [];
    return videoTiles(VideoTile.orderOldestFirst(raw));
  }

  Widget get episodesWidget {
    final raw = widget.videos!.episodes
            ?.map((e) => VideoTile(
                  '${e.episode}: ${e.title}',
                  e.url,
                  e.images?.jpg?.imageUrl,
                  sortOrder: e.malId,
                ))
            .toList() ??
        [];
    return videoTiles(VideoTile.orderOldestFirst(raw), false);
  }

  static bool _hasText(String? value) =>
      value != null && value.trim().isNotEmpty;

  /// Reverted compact thumbnail height for detail promo & media strips.
  static const double promoThumbHeight = 140.0;

  Widget videoTiles(List<VideoTile> tiles, [bool useYTIcon = true]) {
    final borderRadius = BorderRadius.circular(12);
    final surface = AppColors.of(context).shimmerBase;
    final screenWidth = MediaQuery.sizeOf(context).width;
    const thumbHeight = promoThumbHeight;
    final fallbackWidth = math.min(
      thumbHeight * 16 / 9,
      math.max(160.0, screenWidth - 30),
    );
    const titleBlockHeight = 30.0;
    return SizedBox(
      height: thumbHeight + titleBlockHeight + 16,
      child: ListView.separated(
        itemCount: tiles.length,
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
        scrollDirection: Axis.horizontal,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (_, i) {
          final tile = tiles[i];
          final imageUrl = _hasText(tile.imageUrl)
              ? tile.imageUrl
              : (_hasText(tile.fallbackThumbnailUrl)
                  ? tile.fallbackThumbnailUrl
                  : widget.fallbackImageUrl);
          final secondaryUrl = (_hasText(tile.fallbackThumbnailUrl) &&
                  tile.fallbackThumbnailUrl != imageUrl)
              ? tile.fallbackThumbnailUrl
              : (_hasText(widget.fallbackImageUrl) &&
                      widget.fallbackImageUrl != imageUrl)
                  ? widget.fallbackImageUrl
                  : null;
          final coverFallback = (_hasText(widget.fallbackImageUrl) &&
                  widget.fallbackImageUrl != imageUrl &&
                  widget.fallbackImageUrl != secondaryUrl)
              ? widget.fallbackImageUrl
              : null;
          return IntrinsicWidth(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: thumbHeight,
                  child: Stack(
                    children: [
                      _buildVideoThumbnail(
                        primaryUrl: imageUrl,
                        secondaryUrl: secondaryUrl,
                        coverFallback: coverFallback,
                        height: thumbHeight,
                        fallbackWidth: fallbackWidth,
                        borderRadius: borderRadius,
                        surface: surface,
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
                const SizedBox(height: 8),
                SizedBox(
                  height: titleBlockHeight - 8,
                  child: title(tile.title, textOverflow: TextOverflow.ellipsis),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildVideoThumbnail({
    required String? primaryUrl,
    required String? secondaryUrl,
    required String? coverFallback,
    required double height,
    required double fallbackWidth,
    required BorderRadius borderRadius,
    required Color surface,
  }) {
    Widget emptyBox() => SizedBox(
          width: fallbackWidth,
          height: height,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: surface,
              borderRadius: borderRadius,
            ),
          ),
        );

    Widget shimmerBox(BuildContext _) => SizedBox(
          width: fallbackWidth,
          height: height,
          child: ShimmerColor(
            DecoratedBox(
              decoration: BoxDecoration(
                color: surface,
                borderRadius: borderRadius,
              ),
            ),
          ),
        );

    Widget buildImage(String? url, Widget Function(BuildContext) onError) {
      if (!_hasText(url)) return emptyBox();
      return AppImage(
        url: url,
        height: height,
        fit: BoxFit.fitHeight,
        borderRadius: borderRadius,
        placeholder: shimmerBox,
        errorWidget: onError,
      );
    }

    return buildImage(
      primaryUrl,
      (_) => secondaryUrl != null
          ? buildImage(
              secondaryUrl,
              (_) => coverFallback != null
                  ? buildImage(coverFallback, (_) => emptyBox())
                  : emptyBox(),
            )
          : emptyBox(),
    );
  }

  Widget _videoInkWell(VideoTile tile, BorderRadius borderRadius, bool useYTIcon) {
    final url = tile.url;
    return InkWell(
      borderRadius: borderRadius,
      onTap: url == null ? null : () => showYouTubeVideo(url: url, context: context),
      child: Center(
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.56),
            shape: BoxShape.circle,
          ),
          child: const Icon(
            Icons.play_arrow_rounded,
            color: Colors.white,
            size: 28,
          ),
        ),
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
              'https://www.youtube.com/results?search_query=${Uri.encodeQueryComponent(songname ?? song.name ?? '')}',
              context: context);
        },
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(8.0),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.start,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const Icon(Icons.play_arrow_rounded, size: 18),
              const SizedBox(width: 10),
              Expanded(
                child: title(
                  song.name ?? '',
                  textOverflow: TextOverflow.fade,
                  selectable: false,
                ),
              ),
              ToolTipButton(
                onTap: () {
                  final name = song.name;
                  if (name != null && name.isNotEmpty) {
                    Clipboard.setData(ClipboardData(text: name));
                  }
                },
                padding: const EdgeInsets.symmetric(horizontal: 5),
                usePadding: true,
                message: S.current.Copy,
                child: const Icon(
                  Icons.copy,
                  size: 16,
                ),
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
    } catch (_) {
      // Missing or unmatched quotes in the song title; fall back to null.
    }
    return null;
  }
}

Timer? _orientationResetTimer;

void _cancelOrientationReset() {
  _orientationResetTimer?.cancel();
  _orientationResetTimer = null;
}

Future<void> _restorePortraitOrientation() async {
  _cancelOrientationReset();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  await SystemChrome.setPreferredOrientations(const [
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
  _orientationResetTimer = Timer(const Duration(milliseconds: 450), () {
    _orientationResetTimer = null;
    SystemChrome.setPreferredOrientations(const []);
  });
}

/// Pure helpers & tuning constants for the minimal embedded video overlay.
class VideoPlayerOverlayMath {
  VideoPlayerOverlayMath._();

  /// Minimum and maximum seconds spanned by a full player-width horizontal drag.
  static const double minSeekWidthSeconds = 90.0;
  static const double maxSeekWidthSeconds = 180.0;

  /// Fallback seconds spanned by a full player-width drag when duration is unknown.
  static const double seekWidthSeconds = minSeekWidthSeconds;

  /// Seconds jumped by a left/right double-tap.
  static const double doubleTapSeekSeconds = 10.0;

  /// Adaptive horizontal drag range: scales with video duration, clamped to
  /// [minSeekWidthSeconds]..[maxSeekWidthSeconds] (90 s – 180 s).
  static double effectiveSeekWidthSeconds(double durationSeconds) {
    if (durationSeconds <= 0) return minSeekWidthSeconds;
    return durationSeconds.clamp(minSeekWidthSeconds, maxSeekWidthSeconds).toDouble();
  }

  static double computeDragDelta({
    required double dx,
    required double width,
    double durationSeconds = 0,
  }) {
    if (width <= 0) return 0;
    return (dx / width) * effectiveSeekWidthSeconds(durationSeconds);
  }

  /// Whether a horizontal drag delta should trigger a seek (ignores `[00:00]`).
  static bool shouldCommitSeekDelta(double deltaSeconds) =>
      deltaSeconds.abs().round() > 0;

  /// Quantizes playback position to whole seconds so the seekbar dot steps cleanly
  /// once per second alongside the timestamp clock.
  static double quantizePlaybackSecond(double seconds) =>
      math.max(0.0, seconds.floorToDouble());

  /// Computes the clamped double-tap target so accumulating near the end
  /// (`< 10 s` remaining) always reaches [durationSeconds] (100%).
  static double computeDoubleTapTarget({
    required double currentSeconds,
    required double durationSeconds,
    required bool isRight,
    double step = doubleTapSeekSeconds,
  }) {
    if (durationSeconds <= 0) return math.max(0.0, currentSeconds);
    final delta = isRight ? step : -step;
    return (currentSeconds + delta).clamp(0.0, durationSeconds).toDouble();
  }

  /// Fixed sizing template so timestamp width stays completely static as digits tick.
  static String timestampTemplateFor(double durationSeconds) {
    if (durationSeconds >= 36000) return '88:88:88';
    if (durationSeconds >= 3600) return '8:88:88';
    return '88:88';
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

  /// Formats a seek delta in bracketed timestamp form (`[+00:50]`, `[-00:10]`, `[+1:05:00]`).
  static String formatBracketDelta(double deltaSeconds) {
    final abs = deltaSeconds.abs().round();
    final sign = deltaSeconds >= 0 ? '+' : '-';
    final ts = formatTimestamp(Duration(seconds: abs));
    return '[$sign$ts]';
  }

  /// Formats the upper-center swipe-to-seek hint (`01:26 [+00:50]`).
  static String formatSeekHint({
    required double targetSeconds,
    required double deltaSeconds,
  }) {
    final target = formatTimestamp(
      Duration(milliseconds: (targetSeconds * 1000).round()),
    );
    return '$target ${formatBracketDelta(deltaSeconds)}';
  }

  /// Accumulates rapid consecutive double-taps on the same side (`+10` → `+20` → `+30`),
  /// resetting when the user switches sides.
  static int accumulateDoubleTap({
    required int currentSeconds,
    required bool? currentIsRight,
    required bool tapIsRight,
    int step = 10,
  }) {
    final signedStep = tapIsRight ? step : -step;
    if (currentIsRight != null &&
        currentIsRight == tapIsRight &&
        currentSeconds != 0) {
      return currentSeconds + signedStep;
    }
    return signedStep;
  }

  /// Formats the side double-tap label (`+10`, `+20`, `-10`).
  static String formatSideDoubleTap(int accumulatedSeconds) {
    final sign = accumulatedSeconds >= 0 ? '+' : '-';
    return '$sign${accumulatedSeconds.abs()}';
  }
}

/// Extra CSS selectors injected into the WebView (one rule per element so an
/// unrecognized selector never invalidates the others) to hide all native
/// player chrome, top/bottom gradient shadows, and captions during playback,
/// pause, buffering, and seeking.
const Set<PlayerElement> _hiddenNativeChromeElements = {
  PlayerElement.custom(
    '.html5-video-player > :not(.html5-video-container):not(script):not(style)',
  ),
  PlayerElement.custom('.ytp-chrome-top'),
  PlayerElement.custom('.ytp-chrome-bottom'),
  PlayerElement.custom('.ytp-gradient-top'),
  PlayerElement.custom('.ytp-gradient-bottom'),
  PlayerElement.custom('.player-controls-background'),
  PlayerElement.custom('.player-controls-background-container'),
  PlayerElement.custom('.ytm-player-controls-background'),
  PlayerElement.custom('.ytwPlayerOverlayLayout'),
  PlayerElement.custom('.ytp-bezel'),
  PlayerElement.custom('.ytp-bezel-text-wrapper'),
  PlayerElement.custom('.ytp-cued-thumbnail-overlay'),
  PlayerElement.custom('.ytp-large-play-button'),
  PlayerElement.custom('.ytp-spinner'),
  PlayerElement.custom('.ytp-paid-content-overlay'),
  PlayerElement.custom('.ytp-show-cards-title'),
  PlayerElement.custom('.ytp-title'),
  PlayerElement.custom('.ytp-pause-overlay'),
  PlayerElement.custom('.ytp-pause-overlay-container'),
  PlayerElement.custom('.ytp-ce-element'),
  PlayerElement.custom('.ytp-endscreen-content'),
  PlayerElement.custom('.ytp-caption-window-container'),
  PlayerElement.custom('.caption-window'),
  PlayerElement.custom('.ytp-caption-segment'),
  PlayerElement.custom('.ytm-caption-window-container'),
  PlayerElement.custom('.ytm-player-controls'),
  PlayerElement.custom('.player-controls-top'),
  PlayerElement.custom('.player-controls-middle'),
  PlayerElement.custom('.player-controls-bottom'),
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
    var overlayMounted = false;
    BuildContext? dialogContext;
    BuildContext? playerContext;

    void popDialog() {
      final open = dialogContext;
      if (open != null && open.mounted) {
        Navigator.of(open).pop();
      }
    }

    void closeDialog() {
      final pCtx = playerContext;
      final fullScreen = (pCtx != null && pCtx.mounted)
          ? YoutubeFullScreen.maybeOf(pCtx, listen: false)
          : null;
      if (fullScreen != null && fullScreen.isFullScreen) {
        fullScreen.exit();
        WidgetsBinding.instance.addPostFrameCallback((_) => popDialog());
        return;
      }
      popDialog();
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
        enableCaption: false,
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
        barrierColor: Colors.black54,
        builder: (ctx) {
          dialogContext = ctx;
          return Dialog(
            backgroundColor: Colors.transparent,
            surfaceTintColor: Colors.transparent,
            insetPadding: EdgeInsets.zero,
            elevation: 0,
            shape: const RoundedRectangleBorder(),
            child: YoutubePlayer(
              controller: controller,
              aspectRatio: 16 / 9,
              autoPlayWhenVisible: false,
              backgroundColor: Colors.black,
              onFullScreenChanged: (isFullScreen) {
                if (isFullScreen) {
                  _cancelOrientationReset();
                  wasFullScreen = true;
                } else if (wasFullScreen) {
                  wasFullScreen = false;
                  unawaited(_restorePortraitOrientation());
                }
              },
              builder: (pCtx, player, ctrl) {
                playerContext = pCtx;
                overlayMounted = true;
                return MinimalVideoOverlay(
                  player: player,
                  controller: ctrl,
                  closeControllerOnDispose: true,
                  onOpenExternally: () {
                    openExternally = true;
                    closeDialog();
                  },
                  onClose: closeDialog,
                );
              },
            ),
          );
        },
      );
    } finally {
      await sub.cancel();
      if (!overlayMounted) {
        controller.close();
      }
      if (wasFullScreen) {
        await _restorePortraitOrientation();
      } else {
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      }
    }

    if (context.mounted) {
      if (openExternally) {
        unawaited(openInBrowser(context, url));
      } else if (failed) {
        launchURLWithConfirmation(url, context: context);
      }
    }
  } else {
    launchURLWithConfirmation(url, context: context);
  }
}

@visibleForTesting
class MinimalVideoOverlay extends StatefulWidget {
  final Widget player;
  final YoutubePlayerController controller;
  final VoidCallback onOpenExternally;
  final VoidCallback onClose;
  final bool closeControllerOnDispose;

  const MinimalVideoOverlay({
    super.key,
    required this.player,
    required this.controller,
    required this.onOpenExternally,
    required this.onClose,
    this.closeControllerOnDispose = false,
  });

  @override
  State<MinimalVideoOverlay> createState() => _MinimalVideoOverlayState();
}

class _MinimalVideoOverlayState extends State<MinimalVideoOverlay>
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

  // 1-second playback clock & seek-hold guard against stale iframe position ticks
  double _syncedPositionSeconds = 0;
  DateTime? _syncedAt;
  Timer? _positionTickTimer;
  double? _pendingSeekTarget;
  Timer? _pendingSeekTimer;

  // Seek bar scrubbing state
  bool _scrubbingBar = false;
  double _scrubSeconds = 0;
  Timer? _seekHoldTimer;

  // Horizontal drag seek hint state
  double? _dragDeltaSeconds;
  double _dragStartX = 0;
  double _dragStartSeconds = 0;
  double? _toastDeltaSeconds;
  double? _toastTargetSeconds;
  Timer? _toastTimer;

  // Side double-tap seek indicator state
  Offset? _lastDoubleTapPosition;
  int _doubleTapAccumulatedSeconds = 0;
  bool? _doubleTapSideIsRight;
  double? _doubleTapPreviewSeconds;
  Timer? _doubleTapTimer;

  bool get _isPlaying => _playerState == PlayerState.playing;
  bool get _isBuffering => _playerState == PlayerState.buffering;
  bool get _isEnded => _playerState == PlayerState.ended;
  bool get _isDoubleTapActive =>
      _doubleTapSideIsRight != null && _doubleTapAccumulatedSeconds != 0;

  @override
  void initState() {
    super.initState();
    _playerState = widget.controller.value.playerState;
    final initialPos = widget.controller.currentTime;
    _positionSeconds = VideoPlayerOverlayMath.quantizePlaybackSecond(initialPos);
    _anchorPosition(initialPos);
    _loadedFraction = widget.controller.videoLoadedFraction;
    _durationSeconds = _readDurationSeconds();

    _playPauseAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
      value: _isPlaying ? 1.0 : 0.0,
    );

    _valueSub = widget.controller.stream.listen(_onPlayerValue);
    _videoStateSub = widget.controller.videoStateStream.listen(_onVideoState);
    if (_isPlaying) {
      _startPositionTick();
      _scheduleAutoHide();
    }
  }

  double _readDurationSeconds() =>
      widget.controller.metadata.duration.inMilliseconds / 1000.0;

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
    _positionTickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      _onPositionTick();
    });
  }

  void _stopPositionTick() {
    _positionTickTimer?.cancel();
    _positionTickTimer = null;
  }

  void _onPositionTick() {
    if (!mounted ||
        !_isPlaying ||
        _scrubbingBar ||
        _pendingSeekTarget != null ||
        _dragDeltaSeconds != null) {
      return;
    }
    var raw = widget.controller.currentTime;
    if (raw <= 0 && _syncedPositionSeconds > 0 && _syncedAt != null) {
      final elapsed =
          DateTime.now().difference(_syncedAt!).inMilliseconds / 1000.0;
      raw = _syncedPositionSeconds + elapsed;
    }
    if (_durationSeconds > 0) {
      raw = raw.clamp(0.0, _durationSeconds);
    }
    final next = (_durationSeconds > 0 && raw >= _durationSeconds - 0.5)
        ? _durationSeconds
        : VideoPlayerOverlayMath.quantizePlaybackSecond(raw);
    final loaded = widget.controller.videoLoadedFraction.clamp(0.0, 1.0);
    if (next != _positionSeconds || (loaded - _loadedFraction).abs() >= 0.01) {
      setState(() {
        _positionSeconds = next;
        _loadedFraction = loaded;
      });
    }
  }

  void _onPlayerValue(YoutubePlayerValue value) {
    if (!mounted) return;
    final state = value.playerState;
    final duration = value.metaData.duration.inMilliseconds / 1000.0;
    final stateChanged = state != _playerState;
    if (duration > 0) _durationSeconds = duration;
    if (stateChanged) {
      _playerState = state;
      if (_isPlaying) {
        _playPauseAnim.forward();
        _startPositionTick();
        _scheduleAutoHide();
      } else {
        _playPauseAnim.reverse();
        _stopPositionTick();
        if (state == PlayerState.ended) {
          _hideTimer?.cancel();
          _pendingSeekTimer?.cancel();
          _pendingSeekTarget = null;
          _clearDoubleTapIndicator();
          if (_durationSeconds > 0) {
            _positionSeconds = _durationSeconds;
            _anchorPosition(_durationSeconds);
          }
          _controlsVisible = true;
        } else if (state == PlayerState.paused) {
          _hideTimer?.cancel();
          _controlsVisible = true;
        }
        // Intentionally do NOT force _controlsVisible = true on PlayerState.buffering:
        // double-tap and slide seeks buffer briefly and must not pop open the full overlay.
      }
    }
    if (stateChanged || duration > 0) setState(() {});
  }

  void _onVideoState(YoutubeVideoState state) {
    if (!mounted) return;
    final pos = state.position.inMilliseconds / 1000.0;
    final dur = _readDurationSeconds();
    final loaded = state.loadedFraction.clamp(0.0, 1.0);
    if (dur > 0) _durationSeconds = dur;

    if (_scrubbingBar) {
      if ((pos - _scrubSeconds).abs() < 1.0) {
        _seekHoldTimer?.cancel();
        _scrubbingBar = false;
        _anchorPosition(pos);
      } else {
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
        final quantized = nearEnd
            ? _durationSeconds
            : VideoPlayerOverlayMath.quantizePlaybackSecond(settled);
        setState(() {
          _positionSeconds = quantized;
          _loadedFraction = loaded;
        });
      }
      return;
    }

    _anchorPosition(pos);
    final loadedChanged = (loaded - _loadedFraction).abs() >= 0.02;
    _loadedFraction = loaded;
    if (!_isPlaying) {
      final snapped = (_durationSeconds > 0 && pos >= _durationSeconds - 0.5)
          ? _durationSeconds
          : VideoPlayerOverlayMath.quantizePlaybackSecond(pos);
      if (snapped != _positionSeconds || loadedChanged || dur > 0) {
        setState(() => _positionSeconds = snapped);
      }
    } else if (loadedChanged) {
      setState(() {});
    }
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

  void _replay() {
    _clearDoubleTapIndicator();
    _pendingSeekTimer?.cancel();
    _pendingSeekTarget = null;
    widget.controller.seekTo(seconds: 0, allowSeekAhead: true);
    widget.controller.playVideo();
    _anchorPosition(0);
    setState(() {
      _positionSeconds = 0;
      _scrubSeconds = 0;
    });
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

  void _clearDoubleTapIndicator() {
    _doubleTapTimer?.cancel();
    _doubleTapAccumulatedSeconds = 0;
    _doubleTapSideIsRight = null;
    _doubleTapPreviewSeconds = null;
  }

  void _onDoubleTap() {
    if (_isEnded) return;
    final pos = _lastDoubleTapPosition;
    if (pos == null) return;
    _stepDoubleTapAt(pos);
  }

  void _stepDoubleTapAt(Offset pos) {
    if (_isEnded) return;
    final width = context.size?.width ?? 0;
    if (width <= 0 || _durationSeconds <= 0) return;
    final isRight = pos.dx >= width / 2;
    final base =
        _doubleTapPreviewSeconds ?? (_scrubbingBar ? _scrubSeconds : _positionSeconds);
    final target = VideoPlayerOverlayMath.computeDoubleTapTarget(
      currentSeconds: base,
      durationSeconds: _durationSeconds,
      isRight: isRight,
    );
    widget.controller.seekTo(seconds: target, allowSeekAhead: true);

    _hideTimer?.cancel();
    _toastTimer?.cancel();
    _doubleTapTimer?.cancel();
    _anchorPosition(target);
    _holdPendingSeek(target);
    final accumulated = VideoPlayerOverlayMath.accumulateDoubleTap(
      currentSeconds: _doubleTapAccumulatedSeconds,
      currentIsRight: _doubleTapSideIsRight,
      tapIsRight: isRight,
      step: VideoPlayerOverlayMath.doubleTapSeekSeconds.round(),
    );
    setState(() {
      // Double-tap never shows the full controls overlay (only side indicator + preview bar).
      _controlsVisible = false;
      _toastDeltaSeconds = null;
      _toastTargetSeconds = null;
      _positionSeconds = target;
      _doubleTapAccumulatedSeconds = accumulated;
      _doubleTapSideIsRight = isRight;
      _doubleTapPreviewSeconds = target;
    });
    _doubleTapTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) {
        setState(_clearDoubleTapIndicator);
      }
    });
  }

  void _onHorizontalDragStart(DragStartDetails details) {
    if (_durationSeconds <= 0) return;
    _hideTimer?.cancel();
    _clearDoubleTapIndicator();
    _dragStartX = details.localPosition.dx;
    _dragStartSeconds = _positionSeconds;
    _dragDeltaSeconds = 0;
    _showSeekToast(0, _dragStartSeconds, persist: true);
  }

  void _onHorizontalDragUpdate(DragUpdateDetails details) {
    if (_dragDeltaSeconds == null) return;
    final width = context.size?.width ?? 1;
    final dx = details.localPosition.dx - _dragStartX;
    final delta = VideoPlayerOverlayMath.computeDragDelta(
      dx: dx,
      width: width,
      durationSeconds: _durationSeconds,
    );
    final target = (_dragStartSeconds + delta).clamp(0.0, _durationSeconds);
    _dragDeltaSeconds = target - _dragStartSeconds;
    _showSeekToast(_dragDeltaSeconds!, target, persist: true);
  }

  void _onHorizontalDragEnd(DragEndDetails _) {
    final delta = _dragDeltaSeconds;
    if (delta == null) return;
    final target = (_dragStartSeconds + delta).clamp(0.0, _durationSeconds);
    _dragDeltaSeconds = null;
    _toastTimer?.cancel();
    final commit = VideoPlayerOverlayMath.shouldCommitSeekDelta(delta);
    if (commit) {
      widget.controller.seekTo(seconds: target, allowSeekAhead: true);
      _anchorPosition(target);
      _holdPendingSeek(target);
    }
    setState(() {
      if (commit) _positionSeconds = target;
      // Hide hint & bottom preview immediately on release for all values (including 0s).
      _toastDeltaSeconds = null;
      _toastTargetSeconds = null;
    });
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
    final fullScreen = YoutubeFullScreen.maybeOf(context, listen: false);
    if (fullScreen == null) return;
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
    _doubleTapTimer?.cancel();
    _positionTickTimer?.cancel();
    _pendingSeekTimer?.cancel();
    _valueSub?.cancel();
    _videoStateSub?.cancel();
    _playPauseAnim.dispose();
    if (widget.closeControllerOnDispose) {
      widget.controller.close();
    }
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
    required bool interactive,
    required bool isFullScreen,
    required VoidCallback onToggleFullscreen,
  }) {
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
            FixedWidthTimestamp(
              text: VideoPlayerOverlayMath.formatTimestamp(
                Duration(milliseconds: (currentSeconds * 1000).round()),
              ),
              template: template,
              style: timeStyle,
              alignment: Alignment.centerRight,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: MinimalSeekBar(
                played: playedFraction,
                buffered: _loadedFraction,
                activeColor: activeColor,
                onScrubStart: interactive
                    ? (fraction) {
                        if (_durationSeconds <= 0) return;
                        _hideTimer?.cancel();
                        _seekHoldTimer?.cancel();
                        setState(() {
                          _scrubbingBar = true;
                          _scrubSeconds = fraction * _durationSeconds;
                        });
                      }
                    : (_) {},
                onScrubUpdate: interactive
                    ? (fraction) {
                        if (_durationSeconds <= 0) return;
                        setState(() {
                          _scrubbingBar = true;
                          _scrubSeconds = fraction * _durationSeconds;
                        });
                      }
                    : (_) {},
                onScrubEnd: interactive
                    ? (fraction) {
                        if (_durationSeconds <= 0) return;
                        final target = fraction * _durationSeconds;
                        widget.controller
                            .seekTo(seconds: target, allowSeekAhead: true);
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
                      }
                    : (_) {},
                onScrubCancel: interactive
                    ? () {
                        if (!mounted) return;
                        setState(() => _scrubbingBar = false);
                        _scheduleAutoHide();
                      }
                    : null,
              ),
            ),
            const SizedBox(width: 8),
            FixedWidthTimestamp(
              text: VideoPlayerOverlayMath.formatTimestamp(
                Duration(milliseconds: (_durationSeconds * 1000).round()),
              ),
              template: template,
              style: timeStyle.copyWith(color: Colors.white70),
              alignment: Alignment.centerLeft,
            ),
            const SizedBox(width: 2),
            Visibility(
              visible: interactive,
              maintainSize: true,
              maintainAnimation: true,
              maintainState: true,
              child: IgnorePointer(
                ignoring: !interactive,
                child: IconButton(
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
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fullScreen = YoutubeFullScreen.maybeOf(context);
    final isFullScreen = fullScreen?.isFullScreen ?? false;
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

    final previewSeconds = _toastTargetSeconds ?? _doubleTapPreviewSeconds;
    final showPreviewBar =
        !_controlsVisible && previewSeconds != null && _durationSeconds > 0;
    final previewFraction = showPreviewBar
        ? (previewSeconds / _durationSeconds).clamp(0.0, 1.0)
        : 0.0;

    final overlay = Stack(
      fit: StackFit.expand,
      children: [
        widget.player,
        GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: (_isDoubleTapActive && !_isEnded) ? null : _toggleControls,
          onTapUp: (_isDoubleTapActive && !_isEnded)
              ? (d) => _stepDoubleTapAt(d.localPosition)
              : null,
          onDoubleTapDown: (_isDoubleTapActive || _isEnded)
              ? null
              : (d) => _lastDoubleTapPosition = d.localPosition,
          onDoubleTap: (_isDoubleTapActive || _isEnded) ? null : _onDoubleTap,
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
                // Center single play/pause or replay button
                if (!_isBuffering)
                  Center(
                    child: Material(
                      color: Colors.black45,
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: _isEnded ? _replay : _togglePlayPause,
                        child: _isEnded
                            ? Tooltip(
                                message: S.current.Video_Replay,
                                child: const SizedBox.square(
                                  dimension: 52,
                                  child: Center(
                                    child: Icon(
                                      Icons.replay_rounded,
                                      color: Colors.white,
                                      size: 32,
                                    ),
                                  ),
                                ),
                              )
                            : SizedBox.square(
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
                // Bottom single-row timestamp + seekbar + fullscreen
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
                    interactive: true,
                    isFullScreen: isFullScreen,
                    onToggleFullscreen: () {
                      fullScreen?.toggle();
                      _scheduleAutoHide();
                    },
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
            child: Align(
              alignment: const Alignment(0, -0.58),
              child: _SeekHintText(
                deltaSeconds: _toastDeltaSeconds!,
                targetSeconds: _toastTargetSeconds!,
              ),
            ),
          ),
        if (!_isEnded &&
            _doubleTapSideIsRight != null &&
            _doubleTapAccumulatedSeconds != 0)
          IgnorePointer(
            child: Align(
              alignment: Alignment(_doubleTapSideIsRight! ? 0.62 : -0.62, 0),
              child: _SideSeekIndicator(
                accumulatedSeconds: _doubleTapAccumulatedSeconds,
                isRight: _doubleTapSideIsRight!,
              ),
            ),
          ),
        if (showPreviewBar)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: IgnorePointer(
              child: _buildBottomSeekBar(
                currentSeconds: previewSeconds,
                playedFraction: previewFraction,
                timeStyle: timeStyle,
                activeColor: theme.colorScheme.primary,
                leftPad: leftPad,
                rightPad: rightPad,
                bottomPad: bottomPad,
                interactive: false,
                isFullScreen: isFullScreen,
                onToggleFullscreen: () {},
              ),
            ),
          ),
      ],
    );

    // In vertical (non-fullscreen) view, constrain the overlay strictly to 16:9
    // so all controls stay inside the video frame with zero vertical black bars.
    if (!isFullScreen) {
      return AspectRatio(aspectRatio: 16 / 9, child: overlay);
    }
    return overlay;
  }
}

/// Interactive seekbar that updates visuals on finger-down/drag without firing
/// premature seek commands until tap-up or drag-end.
@visibleForTesting
class MinimalSeekBar extends StatefulWidget {
  final double played;
  final double buffered;
  final Color activeColor;
  final ValueChanged<double> onScrubStart;
  final ValueChanged<double> onScrubUpdate;
  final ValueChanged<double> onScrubEnd;
  final VoidCallback? onScrubCancel;

  const MinimalSeekBar({
    super.key,
    required this.played,
    required this.buffered,
    required this.activeColor,
    required this.onScrubStart,
    required this.onScrubUpdate,
    required this.onScrubEnd,
    this.onScrubCancel,
  });

  @override
  State<MinimalSeekBar> createState() => _MinimalSeekBarState();
}

class _MinimalSeekBarState extends State<MinimalSeekBar> {
  double? _activeFraction;

  double _fraction(double dx, double width) =>
      width <= 0 ? 0.0 : (dx / width).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) {
            final f = _fraction(d.localPosition.dx, width);
            _activeFraction = null;
            widget.onScrubStart(f);
            widget.onScrubEnd(f);
          },
          onHorizontalDragDown: (d) {
            final f = _fraction(d.localPosition.dx, width);
            _activeFraction = f;
            widget.onScrubStart(f);
          },
          onHorizontalDragStart: (d) {
            final f = _fraction(d.localPosition.dx, width);
            _activeFraction = f;
            widget.onScrubUpdate(f);
          },
          onHorizontalDragUpdate: (d) {
            final f = _fraction(d.localPosition.dx, width);
            _activeFraction = f;
            widget.onScrubUpdate(f);
          },
          onHorizontalDragEnd: (_) {
            final f = _activeFraction ?? widget.played;
            _activeFraction = null;
            widget.onScrubEnd(f);
          },
          onHorizontalDragCancel: () {
            if (_activeFraction != null) {
              _activeFraction = null;
              widget.onScrubCancel?.call();
            }
          },
          child: SizedBox(
            height: 28,
            child: Center(
              child: CustomPaint(
                size: const Size(double.infinity, 3),
                painter: _MinimalSeekBarPainter(
                  played: _activeFraction ?? widget.played,
                  buffered: widget.buffered,
                  activeColor: widget.activeColor,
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

const List<Shadow> _overlayTextShadows = [
  Shadow(color: Color(0xCC000000), blurRadius: 8, offset: Offset(0, 1)),
  Shadow(color: Color(0x99000000), blurRadius: 3, offset: Offset(0, 0)),
];

class _SeekHintText extends StatelessWidget {
  final double deltaSeconds;
  final double targetSeconds;

  const _SeekHintText({
    required this.deltaSeconds,
    required this.targetSeconds,
  });

  @override
  Widget build(BuildContext context) {
    return Text(
      VideoPlayerOverlayMath.formatSeekHint(
        targetSeconds: targetSeconds,
        deltaSeconds: deltaSeconds,
      ),
      style: const TextStyle(
        color: Colors.white,
        fontSize: 22,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.3,
        fontFeatures: [FontFeature.tabularFigures()],
        shadows: _overlayTextShadows,
      ),
    );
  }
}

class _SideSeekIndicator extends StatelessWidget {
  final int accumulatedSeconds;
  final bool isRight;

  const _SideSeekIndicator({
    required this.accumulatedSeconds,
    required this.isRight,
  });

  @override
  Widget build(BuildContext context) {
    final label = Text(
      VideoPlayerOverlayMath.formatSideDoubleTap(accumulatedSeconds),
      style: const TextStyle(
        color: Colors.white,
        fontSize: 20,
        fontWeight: FontWeight.w500,
        fontFeatures: [FontFeature.tabularFigures()],
        shadows: _overlayTextShadows,
      ),
    );
    final chevron = Icon(
      isRight ? Icons.chevron_right_rounded : Icons.chevron_left_rounded,
      color: Colors.white,
      size: 26,
      shadows: _overlayTextShadows,
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: isRight
          ? [label, const SizedBox(width: 14), chevron]
          : [chevron, const SizedBox(width: 14), label],
    );
  }
}

/// Timestamp label whose horizontal width stays locked to [template] (e.g.
/// `'88:88'` or `'8:88:88'`) across font families and system text scale so the
/// adjacent [MinimalSeekBar] never shifts width as digits change.
@visibleForTesting
class FixedWidthTimestamp extends StatelessWidget {
  final String text;
  final String template;
  final TextStyle style;
  final Alignment alignment;

  const FixedWidthTimestamp({
    super.key,
    required this.text,
    required this.template,
    required this.style,
    this.alignment = Alignment.centerRight,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: alignment,
      children: [
        Visibility(
          visible: false,
          maintainSize: true,
          maintainAnimation: true,
          maintainState: true,
          child: Text(
            template,
            maxLines: 1,
            softWrap: false,
            style: style,
          ),
        ),
        Text(
          text,
          maxLines: 1,
          softWrap: false,
          style: style,
        ),
      ],
    );
  }
}
