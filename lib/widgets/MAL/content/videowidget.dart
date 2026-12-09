import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mywatchlist/services/theme_music/theme_player.dart';
import 'package:mywatchlist/widgets/common/theme_music/theme_cards.dart';
import 'package:mywatchlist/constants/constants.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_anime_videos.dart';
import 'package:mywatchlist/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/widgets/common/custombutton.dart';
import 'package:mywatchlist/widgets/common/media_cards.dart';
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

  /// AnimeThemes' openings and endings (the anime's playlist): playable cards instead of MAL's
  /// song names.
  final List<ThemeTrack>? tracks;

  /// Picture (usually the cover) shown on a video that has no thumbnail.
  final String? fallbackImageUrl;

  const VideosWidget({
    required this.horizPadding,
    this.videos,
    Key? key,
    this.openingSongs,
    this.endingSongs,
    this.fallbackImageUrl,
    this.tracks,
  }) : super(key: key);

  @override
  State<VideosWidget> createState() => _VideosWidgetState();
}

class _VideosWidgetState extends State<VideosWidget> {
  int pageIndex = 0;

  @override
  Widget build(BuildContext context) {
    final playlist = widget.tracks ?? const <ThemeTrack>[];
    final openings = [...playlist.where((t) => t.theme.isOpening)];
    final endings = [...playlist.where((t) => t.theme.isEnding)];
    final pages = <(String, Widget Function())>[
      if (!nullOrEmpty(widget.videos?.promo))
        (S.current.Promotional, () => promoWidget),
      if (!nullOrEmpty(widget.videos?.musicVideos))
        (S.current.Music_Videos, () => musicVidoeWidget),
      if (openings.isNotEmpty)
        (S.current.Opening_Songs, () => ThemeRow(tracks: openings, playlist: playlist, horizPadding: widget.horizPadding))
      else if (!nullOrEmpty(widget.openingSongs))
        (S.current.Opening_Songs, () => themesWidget(widget.openingSongs!)),
      if (endings.isNotEmpty)
        (S.current.Ending_Songs, () => ThemeRow(tracks: endings, playlist: playlist, horizPadding: widget.horizPadding))
      else if (!nullOrEmpty(widget.endingSongs))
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

  /// Pictures with a play button over them (#498); a long press copies the link.
  Widget videoTiles(List<VideoTile> tiles) => CardRow(
        count: tiles.length,
        horizPadding: widget.horizPadding,
        itemBuilder: (_, i) =>
            VideoCard(video: tiles[i], fallbackImageUrl: widget.fallbackImageUrl),
      );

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

/// Plays [url] in the built-in player when it is on ([embedded], MyAnimeList's
/// `allowYoutubePlayer` by default), else opens it with [outside] (YouTube, after a confirmation
/// by default). A video that cannot play here also goes to [outside].
Future<void> showYouTubeVideo({
  required String url,
  required BuildContext context,
  bool? embedded,
  Future<void> Function()? outside,
}) async {
  final videoId = YoutubePlayer.convertUrlToId(url);
  Future<void> openOutside() async {
    if (outside != null) {
      await outside();
    } else {
      launchURLWithConfirmation(url, context: context);
    }
  }

  // The embedded player is opt-in; otherwise open YouTube.
  if (videoId != null && (embedded ?? Preferences.general.allowYoutubePlayer)) {
    YoutubePlayerController _controller = YoutubePlayerController(
      initialVideoId: videoId,
      flags: const YoutubePlayerFlags(
        autoPlay: true,
        mute: false,
        enableCaption: true,
      ),
    );

    // A video its owner keeps off other sites (YouTube errors 101, 150, 152) never plays
    // here: close the player and offer YouTube instead of a spinner that never ends.
    var failed = false;
    BuildContext? dialogContext;
    void onPlayerChange() {
      if (failed || _controller.value.errorCode == 0) return;
      failed = true;
      final open = dialogContext;
      if (open != null && open.mounted) Navigator.of(open).pop();
    }

    _controller.addListener(onPlayerChange);
    await showDialog(
      context: context,
      builder: (context) {
        dialogContext = context;
        final aspectRatio = MediaQuery.of(context).size.aspectRatio;
        final closeButton = Positioned(
          right: 10,
          top: aspectRatio > 1 ? MediaQuery.of(context).size.height * 0.1 : 40,
          child: ShadowButton(
            padding: const EdgeInsets.all(10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Icon(Icons.close),
            onPressed: () => Navigator.of(context).pop(),
          ),
        );

        return AlertDialog(
          insetPadding: EdgeInsets.zero,
          contentPadding: EdgeInsets.zero,
          backgroundColor: Theme.of(context).colorScheme.scrim,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          content: Stack(
            children: [
              YoutubePlayer(
                controller: _controller,
                showVideoProgressIndicator: true,
                progressIndicatorColor: Theme.of(context).colorScheme.primary,
              ),
              closeButton,
            ],
          ),
        );
      },
    );

    _controller.removeListener(onPlayerChange);
    _controller.dispose();
    if (failed && context.mounted) await openOutside();
  } else {
    await openOutside();
  }
}
