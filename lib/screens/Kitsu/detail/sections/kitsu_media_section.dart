import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_data.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_host.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_sections.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_widgets.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_media_cards.dart' show KitsuTrailerCard;

/// Media: the trailer (Kitsu's YouTube id), then where to watch (Kitsu's streaming links with
/// the streamer's name and the subtitle and dub languages).
KitsuDetailSection? kitsuMediaSection(KitsuDetailData data, KitsuDetailHost host) {
  final d = data.detail;
  if (d == null) return null;
  final trailer = d.youtubeTrailerVideoId;
  final streaming = d.streamingLinks;
  if (streaming.isEmpty && trailer == null) return null;
  return KitsuDetailSection(
    KitsuSectionType.media,
    Builder(builder: (context) {
      final theme = Theme.of(context);
      const inset = kitsuDetailPadding + 10;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (trailer != null) ...[
            KitsuCardRow(
              count: 1,
              itemBuilder: (context, _) => KitsuVideoCard(
                thumbnail: KitsuTrailerCard.thumbnail(trailer),
                title: S.current.Amp_Trailer,
                subtitle: 'YouTube',
                url: 'https://www.youtube.com/watch?v=$trailer',
                onTap: () => host.playTrailer(trailer),
              ),
            ),
            const SizedBox(height: 8),
          ],
          if (streaming.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: inset),
              child: Text(S.current.Kmp_Where_To_Watch, style: theme.textTheme.titleSmall),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: MediaQuery.textScalerOf(context).scale(KitsuStreamerTile.height - KitsuStreamerTile.logo) +
                  KitsuStreamerTile.logo,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: inset - 4),
                itemCount: streaming.length,
                separatorBuilder: (_, __) => const SizedBox(width: 4),
                itemBuilder: (context, i) =>
                    KitsuStreamerTile(link: streaming[i], onTap: () => host.openUrl(streaming[i].url)),
              ),
            ),
          ],
        ],
      );
    }),
  );
}

/// "Subs en, fr · Dubs ja" of a streaming link; empty when Kitsu lists neither.
String kitsuStreamingLanguages(KitsuStreamingLink link) {
  final s = S.current;
  return [
    if (link.subs.isNotEmpty) '${s.Kmp_Subs} ${link.subs.join(', ')}',
    if (link.dubs.isNotEmpty) '${s.Kmp_Dubs} ${link.dubs.join(', ')}',
  ].join(' · ');
}

/// The square of a streamer: its first letter on its brand colour (Kitsu has no logos).
class KitsuStreamerIcon extends StatelessWidget {
  final String site;
  final double size;
  final double radius;

  const KitsuStreamerIcon({super.key, required this.site, this.size = 52, this.radius = 14});

  static const Map<String, Color> _brands = {
    'crunchyroll': Color(0xFFF47521),
    'netflix': Color(0xFFE50914),
    'hulu': Color(0xFF1CE783),
    'hidive': Color(0xFF00AEEF),
    'funimation': Color(0xFF5B0BB5),
    'amazon': Color(0xFF00A8E1),
    'prime video': Color(0xFF00A8E1),
    'disney': Color(0xFF113CCF),
    'viz': Color(0xFFE3032C),
    'tubi': Color(0xFFFA382F),
    'youtube': Color(0xFFFF0000),
    'bilibili': Color(0xFF00A1D6),
  };

  static Color? brand(String site) {
    final key = site.toLowerCase();
    for (final e in _brands.entries) {
      if (key.contains(e.key)) return e.value;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = brand(site);
    final name = site.trim();
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: color ?? scheme.secondaryContainer, borderRadius: BorderRadius.circular(radius)),
      alignment: Alignment.center,
      child: Text(
        name.isEmpty ? '?' : String.fromCharCode(name.runes.first).toUpperCase(),
        style: TextStyle(
          fontSize: size * .42,
          fontWeight: FontWeight.w700,
          color: color == null ? scheme.onSecondaryContainer : Colors.white,
        ),
      ),
    );
  }
}

/// One streamer of Where to watch: its square, its name and the languages under it.
class KitsuStreamerTile extends StatelessWidget {
  static const double logo = 52;
  static const double width = 92;
  static const double height = logo + 8 + 44;

  final KitsuStreamingLink link;
  final VoidCallback onTap;

  const KitsuStreamerTile({super.key, required this.link, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final languages = kitsuStreamingLanguages(link);
    final regions = link.regions.join(', ');
    return SizedBox(
      width: width,
      child: Tooltip(
        message: [link.site, if (languages.isNotEmpty) languages, if (regions.isNotEmpty) regions].join('\n'),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: Column(
              children: [
                KitsuStreamerIcon(site: link.site, size: logo),
                const SizedBox(height: 6),
                Text(
                  link.site,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(height: 1.2, fontWeight: FontWeight.w600),
                ),
                if (languages.isNotEmpty)
                  Text(
                    languages,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall
                        ?.copyWith(height: 1.2, fontSize: 10, color: theme.colorScheme.onSurfaceVariant),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A video card: picture with the play button, the title under it. Tap plays it; a long press
/// copies the link (the MAL page's video card).
class KitsuVideoCard extends StatelessWidget {
  final String? thumbnail;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;
  final String url;

  const KitsuVideoCard({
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
      width: kitsuMediaCardWidth,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        onLongPress: () => Clipboard.setData(ClipboardData(text: url)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(alignment: Alignment.center, children: [
              KitsuWidePicture(url: thumbnail),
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
