import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mywatchlist/ui/features/detail/widgets/mal/videowidget.dart';
import 'package:mywatchlist/ui/core/widgets/common/app_image.dart';

/// Width of a card in the episode and video rows; pictures are 16:9.
const double mediaCardWidth = 220;
const double mediaPictureHeight = mediaCardWidth * 9 / 16;
const _radius = BorderRadius.all(Radius.circular(8));

/// A 16:9 picture. Without one, [fallbackUrl] (the anime's cover, framed on its top and
/// darkened so it does not pass for a still), else a plain block with the episode number.
class EpisodePicture extends StatelessWidget {
  final String? url;
  final String? fallbackUrl;

  /// Shown on the plain block; null for a video.
  final int? number;
  final double width;
  final double height;
  final bool loading;

  const EpisodePicture({
    super.key,
    required this.url,
    required this.number,
    required this.width,
    required this.height,
    this.fallbackUrl,
    this.loading = false,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (loading) {
      return SizedBox(
        width: width,
        height: height,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest,
            borderRadius: _radius,
          ),
        ),
      );
    }
    final plain = DecoratedBox(
      decoration: BoxDecoration(color: scheme.surfaceContainerHighest, borderRadius: _radius),
      child: number == null
          ? const SizedBox.shrink()
          : Center(
        child: Text('$number',
            style: Theme.of(context)
                .textTheme
                .headlineSmall
                ?.copyWith(color: scheme.onSurfaceVariant)),
      ),
    );
    final cover = (fallbackUrl ?? '').isEmpty
        ? plain
        : Stack(fit: StackFit.expand, children: [
            AppImage(
              url: fallbackUrl,
              width: width,
              height: height,
              alignment: const Alignment(0, -0.6),
              borderRadius: _radius,
              placeholderColor: scheme.surfaceContainerHighest,
              errorWidget: (_) => plain,
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: .35),
                borderRadius: _radius,
              ),
            ),
          ]);
    return SizedBox(
      width: width,
      height: height,
      child: url == null
          ? cover
          : AppImage(
              url: url,
              width: width,
              height: height,
              borderRadius: _radius,
              placeholderColor: scheme.surfaceContainerHighest,
              errorWidget: (_) => cover,
            ),
    );
  }
}

/// A video of the row: its picture with a play button over it, the title under it.
/// Tap plays it; a long press copies its link.
class VideoCard extends StatelessWidget {
  final VideoTile video;
  final String? fallbackImageUrl;

  const VideoCard({super.key, required this.video, this.fallbackImageUrl});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final url = video.url;
    final image = (video.imageUrl ?? '').isNotEmpty
        ? video.imageUrl
        : (video.fallbackThumbnailUrl ?? fallbackImageUrl);
    final fallback = (video.fallbackThumbnailUrl ?? '').isNotEmpty &&
            video.fallbackThumbnailUrl != image
        ? video.fallbackThumbnailUrl
        : fallbackImageUrl;
    return SizedBox(
      width: mediaCardWidth,
      child: InkWell(
        borderRadius: _radius,
        onTap: url == null ? null : () => showYouTubeVideo(url: url, context: context),
        onLongPress: url == null ? null : () => Clipboard.setData(ClipboardData(text: url)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(alignment: Alignment.center, children: [
              EpisodePicture(
                url: image,
                fallbackUrl: fallback,
                number: null,
                width: mediaCardWidth,
                height: mediaPictureHeight,
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: .55),
                  shape: BoxShape.circle,
                ),
                child: const Padding(
                  padding: EdgeInsets.all(8),
                  child: Icon(Icons.play_arrow_rounded, size: 36, color: Colors.white),
                ),
              ),
            ]),
            const SizedBox(height: 8),
            Text(video.title ?? '',
                maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
          ],
        ),
      ),
    );
  }
}

/// A horizontal row of cards (episodes or videos).
class CardRow extends StatelessWidget {
  final int count;
  final Widget Function(BuildContext, int) itemBuilder;
  final double horizPadding;

  const CardRow({
    super.key,
    required this.count,
    required this.itemBuilder,
    required this.horizPadding,
  });

  @override
  Widget build(BuildContext context) => SizedBox(
        height: mediaPictureHeight + 72,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.symmetric(horizontal: horizPadding),
          itemCount: count,
          separatorBuilder: (_, __) => const SizedBox(width: 12),
          itemBuilder: itemBuilder,
        ),
      );
}
