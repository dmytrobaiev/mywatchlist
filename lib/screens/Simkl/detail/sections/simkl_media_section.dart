import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Simkl/detail/simkl_detail_data.dart';
import 'package:mywatchlist/screens/Simkl/detail/simkl_detail_host.dart';
import 'package:mywatchlist/screens/Simkl/detail/simkl_detail_sections.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_detail_models.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_title.dart';
import 'package:mywatchlist/widgets/Simkl/detail/simkl_detail_widgets.dart';
import 'package:mywatchlist/widgets/Simkl/media/simkl_media_sections.dart' show SimklChips;
import 'package:mywatchlist/widgets/common/app_image.dart';

/// A video of the Media row, from TMDB or Simkl's trailers.
@immutable
class SimklVideo {
  final String url;
  final String? thumbnail;
  final String title;
  final String? kind;
  final String key;

  const SimklVideo({required this.url, required this.key, required this.title, this.thumbnail, this.kind});
}

// TMDB's videos of a parsed title, ranked once.
final _tmdbVideos = Expando<List<SimklVideo>>();

List<SimklVideo> _rankTmdbVideos(SimklTmdbTitle tm) {
  int rank(SimklTmdbVideo v) => (v.type == 'Trailer' ? 0 : (v.type == 'Teaser' ? 1 : 2)) * 2 + (v.official ? 0 : 1);
  final sorted = [...tm.videos]..sort((a, b) => rank(a).compareTo(rank(b)));
  return [
    for (final v in sorted)
      SimklVideo(url: v.url, key: v.key, title: v.name, thumbnail: v.thumbnail, kind: v.type.isEmpty ? null : v.type),
  ];
}

/// Videos of the title: for an anime Simkl's trailers first, else TMDB's (trailers and official
/// ones first), without the same YouTube video twice.
List<SimklVideo> simklVideos(SimklDetailData data) {
  final simkl = [
    for (final t in data.title?.trailers ?? const <SimklTrailer>[])
      SimklVideo(url: t.url, key: t.youtubeId, title: t.name ?? S.current.Smp_Trailers, thumbnail: t.thumbnail),
  ];
  final tm = data.tmdb;
  final tmdb = tm == null ? const <SimklVideo>[] : _tmdbVideos[tm] ??= _rankTmdbVideos(tm);
  final ordered = data.isAnime ? [...simkl, ...tmdb] : [...tmdb, ...simkl];
  final seen = <String>{};
  return [for (final v in ordered) if (seen.add(v.key)) v].take(30).toList();
}

/// Media: where to watch in the user's country (TMDB's JustWatch data), simkl.com's links, then
/// the videos.
SimklDetailSection? simklMediaSection(SimklDetailData data, SimklDetailHost host) {
  if (!data.hasContent) return null;
  final videos = simklVideos(data);
  final region = data.tmdb?.providersIn(data.country);
  final links = data.page?.links ?? const <SimklLink>[];
  if (videos.isEmpty && region == null && links.isEmpty) return null;
  return SimklDetailSection(
    SimklSectionType.media,
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (region != null) SimklWhereToWatch(region: region, onOpen: host.openUrl),
        if (links.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(simklDetailPadding + 10, 4, simklDetailPadding + 10, 16),
            child: SimklChips([for (final l in links) l.name], onTap: (i) => host.openUrl(links[i].url)),
          ),
        if (videos.isNotEmpty)
          SimklCardRow(
            count: videos.length,
            itemBuilder: (context, i) => SimklVideoCard(
              thumbnail: videos[i].thumbnail,
              title: videos[i].title,
              subtitle: videos[i].kind,
              url: videos[i].url,
              onTap: () => host.playVideo(videos[i].url),
            ),
          ),
      ],
    ),
  );
}

/// Where to watch: per kind of offer, a row of the services' logos with their names under them
/// (the MAL page's platform tiles), scrolling sideways; the JustWatch credit. A tap on a service
/// opens TMDB's page of the offers (which links to the services).
class SimklWhereToWatch extends StatelessWidget {
  final SimklTmdbWatchRegion region;
  final void Function(String url, {bool external}) onOpen;

  const SimklWhereToWatch({super.key, required this.region, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final groups = <(String, List<SimklTmdbProvider>)>[
      (s.Skd_Stream, region.stream),
      (s.Skd_Free, region.free),
      (s.Skd_Ads, region.ads),
      (s.Skd_Rent, region.rent),
      (s.Skd_Buy, region.buy),
    ];
    final link = region.link;
    const inset = simklDetailPadding + 10;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: inset),
            child: Text(s.Skd_Where_To_Watch, style: theme.textTheme.titleSmall),
          ),
          const SizedBox(height: 8),
          for (final (label, providers) in groups)
            if (providers.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: inset),
                child: Text(label, style: theme.textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant)),
              ),
              const SizedBox(height: 6),
              SizedBox(
                height: SimklProviderTile.height,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: inset - 4),
                  itemCount: providers.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 4),
                  itemBuilder: (context, i) => SimklProviderTile(
                    provider: providers[i],
                    onTap: link == null ? null : () => onOpen(link),
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ],
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: inset),
            child: Row(
              children: [
                Expanded(
                  child: Text(s.Skd_JustWatch,
                      style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
                ),
                if (link != null)
                  TextButton(
                    style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                    onPressed: () => onOpen(link),
                    child: Text(s.Skd_All_Offers),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One service of Where to watch: its TMDB logo in a rounded square (a letter tile without
/// one), its name under it.
class SimklProviderTile extends StatelessWidget {
  static const double logoSize = 52;
  static const double width = 76;
  static const double height = logoSize + 8 + 34;

  final SimklTmdbProvider provider;
  final VoidCallback? onTap;

  const SimklProviderTile({super.key, required this.provider, this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final radius = BorderRadius.circular(14);
    final letter = SimklProviderLetter(provider.name, size: logoSize, radius: radius);
    final url = provider.logoUrl;
    return SizedBox(
      width: width,
      child: Tooltip(
        message: provider.name,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: Column(
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.6)),
                  ),
                  child: url == null
                      ? letter
                      : AppImage(
                          url: url,
                          width: logoSize,
                          height: logoSize,
                          borderRadius: radius,
                          placeholderColor: scheme.surfaceContainerHighest,
                          errorWidget: (_) => letter,
                          semanticLabel: provider.name,
                        ),
                ),
                const SizedBox(height: 6),
                Text(
                  provider.name,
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

/// The first letter of a service without a logo, in a rounded square.
class SimklProviderLetter extends StatelessWidget {
  final String name;
  final double size;
  final BorderRadius radius;

  const SimklProviderLetter(this.name, {super.key, required this.size, required this.radius});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final trimmed = name.trim();
    final letter = trimmed.isEmpty ? '?' : String.fromCharCode(trimmed.runes.first).toUpperCase();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: scheme.secondaryContainer, borderRadius: radius),
      child: Text(
        letter,
        style: Theme.of(context).textTheme.titleLarge?.copyWith(
              color: scheme.onSecondaryContainer,
              fontWeight: FontWeight.w700,
            ),
      ),
    );
  }
}

/// The pictures of the gallery: TMDB's posters, backdrops and logos; Simkl's poster and fanart
/// without TMDB.
({List<String> thumbs, List<String> originals}) simklPictures(SimklDetailData data) {
  final tm = data.tmdb?.pictures;
  if (tm != null && tm.thumbs.isNotEmpty) return tm;
  final thumbs = <String>[];
  final originals = <String>[];
  for (final u in [data.title?.posterUrl, data.title?.fanartUrl]) {
    if (u == null) continue;
    thumbs.add(u);
    originals.add(u);
  }
  return (thumbs: thumbs, originals: originals);
}

SimklDetailSection? simklPicturesSection(SimklDetailData data, SimklDetailHost host) {
  if (!data.hasContent) return null;
  final pictures = simklPictures(data);
  if (pictures.thumbs.isEmpty) return null;
  return SimklDetailSection(
    SimklSectionType.pictures,
    SimklPictureStrip(thumbnails: pictures.thumbs, originals: pictures.originals),
  );
}
