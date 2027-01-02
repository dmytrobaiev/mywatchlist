import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_data.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_host.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_sections.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_widgets.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_media_detail.dart';
import 'package:mywatchlist/widgets/Anilist/media/anilist_media_format.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';

/// Media: where to watch (AniList's streaming links, in their own icons and colours), the
/// trailer, then the other links (official site, social accounts).
AnilistDetailSection? anilistMediaSection(AnilistDetailData data, AnilistDetailHost host) {
  final d = data.detail;
  if (d == null) return null;
  final streaming = [for (final l in d.links) if (l.streaming) l];
  final other = [for (final l in d.links) if (!l.streaming) l];
  final trailer = d.trailer;
  if (streaming.isEmpty && other.isEmpty && trailer == null) return null;
  return AnilistDetailSection(
    AnilistSectionType.media,
    Builder(builder: (context) {
      final theme = Theme.of(context);
      const inset = anilistDetailPadding + 10;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (streaming.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: inset),
              child: Text(S.current.Amp_Where_To_Watch, style: theme.textTheme.titleSmall),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: AnilistSiteTile.height,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: inset - 4),
                itemCount: streaming.length,
                separatorBuilder: (_, __) => const SizedBox(width: 4),
                itemBuilder: (context, i) =>
                    AnilistSiteTile(link: streaming[i], onTap: () => host.openUrl(streaming[i].url)),
              ),
            ),
            const SizedBox(height: 14),
          ],
          if (trailer != null) ...[
            AnilistCardRow(
              count: 1,
              itemBuilder: (context, _) => AnilistVideoCard(
                thumbnail: trailer.thumbnail,
                title: S.current.Amp_Trailer,
                subtitle: trailer.site == 'dailymotion' ? 'Dailymotion' : 'YouTube',
                url: trailer.url,
                onTap: () => host.playTrailer(trailer),
              ),
            ),
            const SizedBox(height: 8),
          ],
          if (other.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: inset),
              child: Text(S.current.Amp_Links, style: theme.textTheme.titleSmall),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: inset),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final l in other) AnilistLinkChip(link: l, onTap: () => host.openUrl(l.url)),
                ],
              ),
            ),
          ],
        ],
      );
    }),
  );
}

/// The square of a site: its AniList icon on its brand colour, else its first letter.
class AnilistSiteIcon extends StatelessWidget {
  final AnilistExternalLink link;
  final double size;
  final double radius;

  const AnilistSiteIcon({super.key, required this.link, this.size = 52, this.radius = 14});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = AnilistMediaFormat.hexColor(link.color);
    final name = link.site.trim();
    final letter = Center(
      child: Text(
        name.isEmpty ? '?' : String.fromCharCode(name.runes.first).toUpperCase(),
        style: TextStyle(
          fontSize: size * .42,
          fontWeight: FontWeight.w700,
          color: color == null ? scheme.onSecondaryContainer : Colors.white,
        ),
      ),
    );
    final icon = link.icon;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: color ?? scheme.secondaryContainer, borderRadius: BorderRadius.circular(radius)),
      padding: EdgeInsets.all(size * .22),
      child: icon == null
          ? letter
          : AppImage(
              url: icon,
              fit: BoxFit.contain,
              placeholderColor: Colors.transparent,
              semanticLabel: link.site,
              errorWidget: (_) => letter,
            ),
    );
  }
}

/// One site of Where to watch: its square, its name (and language) under it.
class AnilistSiteTile extends StatelessWidget {
  static const double _logo = 52;
  static const double width = 76;
  static const double height = _logo + 8 + 34;

  final AnilistExternalLink link;
  final VoidCallback onTap;

  const AnilistSiteTile({super.key, required this.link, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = link.language == null ? link.site : '${link.site} (${link.language})';
    return SizedBox(
      width: width,
      child: Tooltip(
        message: label,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: Column(
              children: [
                AnilistSiteIcon(link: link, size: _logo),
                const SizedBox(height: 6),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(height: 1.2),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A link chip: the site's small square and its name (and language).
class AnilistLinkChip extends StatelessWidget {
  final AnilistExternalLink link;
  final VoidCallback onTap;

  const AnilistLinkChip({super.key, required this.link, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ActionChip(
      visualDensity: VisualDensity.compact,
      backgroundColor: scheme.secondaryContainer,
      side: BorderSide.none,
      avatar: AnilistSiteIcon(link: link, size: 20, radius: 5),
      label: Text(link.language == null ? link.site : '${link.site} · ${link.language}'),
      labelStyle: TextStyle(color: scheme.onSecondaryContainer, fontSize: 13),
      onPressed: onTap,
    );
  }
}

/// A video card: picture with the play button, the title under it. Tap plays it; a long press
/// copies the link (the MAL page's video card).
class AnilistVideoCard extends StatelessWidget {
  final String? thumbnail;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;
  final String url;

  const AnilistVideoCard({
    super.key,
    required this.thumbnail,
    required this.title,
    required this.onTap,
    required this.url,
    this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      width: anilistMediaCardWidth,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        onLongPress: () => Clipboard.setData(ClipboardData(text: url)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(alignment: Alignment.center, children: [
              AnilistWidePicture(url: thumbnail),
              DecoratedBox(
                decoration: BoxDecoration(color: Colors.black.withValues(alpha: .55), shape: BoxShape.circle),
                child: const Padding(
                  padding: EdgeInsets.all(8),
                  child: Icon(Icons.play_arrow_rounded, size: 36, color: Colors.white),
                ),
              ),
            ]),
            const SizedBox(height: 8),
            Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
            if (subtitle != null)
              Text(subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}
