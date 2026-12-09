import 'package:flutter/material.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/constants/constants.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/MAL/character_screen.dart';
import 'package:mywatchlist/screens/MAL/contentdetailedscreen.dart';
import 'package:mywatchlist/screens/MAL/featured_screen.dart';
import 'package:mywatchlist/screens/forum/club_screen.dart';
import 'package:mywatchlist/screens/search/search_filters.dart';
import 'package:mywatchlist/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/services/api/MAL/scrapper/anime_detailed_html.dart' show InterestStack;
import 'package:mywatchlist/services/api/MAL/models/club/club_html.dart';
import 'package:mywatchlist/services/api/MAL/models/mal_user_search.dart';
import 'package:mywatchlist/services/api/MAL/scrapper/anime_news_featured.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/MAL/content/intereststackwidget.dart' show InterestStackCard;
import 'package:mywatchlist/widgets/MAL/home/animegridcard.dart'
    show userCountFormat, ratingFormat, showContentEditSheet;
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/common/dub_icon.dart';

/// Opens the detail screen of an anime or manga result.
void openMedia(BuildContext context, Anime item, String category) {
  gotoPage(
    context: context,
    newPage: ContentDetailedScreen(node: item, category: category),
  );
}

/// Icon of a category, for results that have no picture.
IconData iconForCategory(String category) {
  switch (category) {
    case SearchCategory.character:
      return Icons.face_rounded;
    case SearchCategory.person:
      return Icons.person_rounded;
    case SearchCategory.club:
      return Icons.groups_rounded;
    case SearchCategory.news:
      return Icons.newspaper_rounded;
    case SearchCategory.featured:
      return Icons.article_rounded;
    case SearchCategory.interestStack:
      return Icons.layers_rounded;
    case SearchCategory.user:
      return Icons.person_rounded;
    default:
      return Icons.search_rounded;
  }
}

/// A picture of a fixed size with rounded corners painted by its decoration (one clip-free box,
/// no `ClipRRect` per result), a flat placeholder and an icon when the picture is missing.
class SearchThumb extends StatelessWidget {
  final String? url;
  final double width;
  final double height;
  final double radius;
  final IconData icon;

  const SearchThumb({
    super.key,
    required this.url,
    required this.width,
    required this.height,
    this.radius = 8,
    this.icon = Icons.image_not_supported_outlined,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final borderRadius = BorderRadius.circular(radius);
    Widget flat(BuildContext context) => DecoratedBox(
          decoration: BoxDecoration(color: scheme.surfaceContainerHigh, borderRadius: borderRadius),
          child: SizedBox(
            width: width,
            height: height,
            child: Icon(icon, size: (width < height ? width : height) * 0.4, color: scheme.onSurfaceVariant),
          ),
        );
    if (url == null || url!.isEmpty) return flat(context);
    return AppImage(
      url: url,
      width: width,
      height: height,
      placeholder: (context) => DecoratedBox(
        decoration: BoxDecoration(color: scheme.surfaceContainerHigh, borderRadius: borderRadius),
        child: SizedBox(width: width, height: height),
      ),
      errorWidget: flat,
      imageBuilder: (context, provider) => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: borderRadius,
          image: DecorationImage(image: provider, fit: BoxFit.cover),
        ),
        child: SizedBox(width: width, height: height),
      ),
    );
  }
}

/// How much an anime / manga list row shows.
enum MediaTileSize { compact, comfortable, spacious }

/// An anime or manga result row adapted to Niro's search list card (#09):
/// rounded surface card, poster with bottom-left score overlay, title, type
/// pill + episodes/season line, members count, and a right circular status or
/// `+` quick-add button. Compact mode keeps a slim row for autocomplete.
class MediaTile extends StatelessWidget {
  final Anime item;
  final String category;
  final MediaTileSize size;

  /// Position in the result list (0 based): the `#rank` shown. Without it the title's own MAL
  /// rank is shown when there is one.
  final int? index;

  /// Optional widget overlaid on the cover thumbnail (e.g. a recommendation count badge).
  final Widget? thumbOverlay;

  /// Override whether the right-side quick-edit button is shown (defaults to `!compact`).
  final bool? showEdit;

  const MediaTile({
    super.key,
    required this.item,
    required this.category,
    this.size = MediaTileSize.comfortable,
    this.index,
    this.thumbOverlay,
    this.showEdit,
  });

  @override
  Widget build(BuildContext context) {
    final compact = size == MediaTileSize.compact;
    if (compact) return _buildCompact(context);
    return _buildCard(context);
  }

  Widget _buildCard(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = AppColors.of(context);
    final muted = scheme.onSurfaceVariant;
    final (double w, double h) = size == MediaTileSize.spacious
        ? (96.0, 134.0)
        : (84.0, 118.0);
    final isMedia = category == SearchCategory.anime || category == SearchCategory.manga;
    final editable = (showEdit ?? true) && isMedia;
    final length = _lengthText(item, category);
    final season = _seasonOrYear(item);
    final subParts = [
      if (length != null) length,
      if (season != null) season,
    ].join(', ');
    final mediaType = item.mediaType?.trim().toUpperCase();

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      child: Material(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => openMedia(context, item, category),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox(
                  width: w,
                  height: h,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      SearchThumb(url: item.imageUrl, width: w, height: h, radius: 10),
                      if (item.score > 0)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: Container(
                            decoration: BoxDecoration(
                              borderRadius: const BorderRadius.vertical(
                                bottom: Radius.circular(10),
                              ),
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Colors.transparent,
                                  Colors.black.withValues(alpha: 0.78),
                                ],
                              ),
                            ),
                            padding: const EdgeInsets.fromLTRB(6, 12, 6, 5),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.star_rounded, size: 13, color: Colors.white),
                                const SizedBox(width: 3),
                                Text(
                                  ratingFormat.format(item.score),
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      if (category == SearchCategory.anime)
                        PositionedDirectional(
                          top: 4,
                          end: 4,
                          child: DubStatusBadge(animeId: item.id, radius: 5),
                        ),
                      if (thumbOverlay != null) thumbOverlay!,
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: h),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              item.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (mediaType != null && mediaType.isNotEmpty)
                                  DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: colors.danger.color.withValues(alpha: 0.24),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 2,
                                      ),
                                      child: Text(
                                        mediaType,
                                        style: theme.textTheme.labelSmall?.copyWith(
                                          color: scheme.onSurface,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 11,
                                        ),
                                      ),
                                    ),
                                  ),
                                if (subParts.isNotEmpty)
                                  Text(
                                    subParts,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                                  ),
                              ],
                            ),
                            if (size == MediaTileSize.spacious &&
                                item.synopsis != null &&
                                item.synopsis!.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(
                                  item.synopsis!,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            if (item.members > 0) ...[
                              Icon(Icons.people_outline_rounded, size: 15, color: muted),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  userCountFormat.format(item.members),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                if (editable) ...[
                  const SizedBox(width: 8),
                  _MalStatusCircleButton(
                    item: item,
                    category: category,
                    size: 40,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCompact(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final length = _lengthText(item, category);
    final typeLine = [
      if (item.mediaType != null && item.mediaType!.isNotEmpty) item.mediaType!.toUpperCase(),
      if (length != null) length,
    ].join(' · ');

    return InkWell(
      onTap: () => openMedia(context, item, category),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SearchThumb(url: item.imageUrl, width: 40, height: 56),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall,
                  ),
                  if (typeLine.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      typeLine,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                  ],
                  if (item.score > 0 || item.members > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Row(
                        children: [
                          if (item.score > 0) ...[
                            Icon(Icons.star_rounded,
                                size: 14, color: AppColors.of(context).score.color),
                            const SizedBox(width: 2),
                            Text(ratingFormat.format(item.score),
                                style: theme.textTheme.labelSmall),
                            const SizedBox(width: 6),
                          ],
                          if (item.members > 0)
                            Text(
                              userCountFormat.format(item.members),
                              style: theme.textTheme.labelSmall?.copyWith(color: muted),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String? _seasonOrYear(Anime item) {
    final s = item.startSeason;
    if (s != null && s.season.isNotEmpty && s.year > 0) {
      final cap = s.season[0].toUpperCase() + s.season.substring(1).toLowerCase();
      return '$cap ${s.year}';
    }
    final raw = item.startDate?.trim();
    if (raw != null && raw.length >= 4) return raw.substring(0, 4);
    return null;
  }

  static String? _lengthText(Anime item, String category) {
    if (category == SearchCategory.manga) {
      if (item.numVolumes != null && item.numVolumes! > 0) {
        return S.current.Srch_Volumes_Short(item.numVolumes!);
      }
      return null;
    }
    if (item.numEpisodes != null && item.numEpisodes! > 0) {
      return S.current.Srch_Episodes_Short(item.numEpisodes!);
    }
    return null;
  }
}

/// Niro-style (#10) search grid card: cover with bottom gradient scrim carrying
/// score, members count and circular status / `+` quick-add button, plus bold
/// 2-line title and `TV | Season` caption underneath.
class SearchMediaGridCard extends StatelessWidget {
  final Anime item;
  final String category;

  const SearchMediaGridCard({
    super.key,
    required this.item,
    required this.category,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = scheme.onSurfaceVariant;
    final isMedia = category == SearchCategory.anime || category == SearchCategory.manga;
    final mediaType = item.mediaType?.trim().toUpperCase();
    final season = MediaTile._seasonOrYear(item);
    final caption = [
      if (mediaType != null && mediaType.isNotEmpty) mediaType,
      if (season != null) season,
    ].join(' | ');

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => openMedia(context, item, category),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  AppImage(
                    url: item.imageUrl,
                    fit: BoxFit.cover,
                    placeholderColor: scheme.surfaceContainerHighest,
                  ),
                  if (category == SearchCategory.anime)
                    PositionedDirectional(
                      top: 6,
                      end: 6,
                      child: DubStatusBadge(animeId: item.id, radius: 5),
                    ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.transparent,
                            Colors.black.withValues(alpha: 0.85),
                          ],
                        ),
                      ),
                      padding: const EdgeInsets.fromLTRB(8, 22, 8, 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (item.score > 0)
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.star_rounded,
                                          size: 14, color: Colors.white),
                                      const SizedBox(width: 3),
                                      Text(
                                        ratingFormat.format(item.score),
                                        style: theme.textTheme.labelMedium?.copyWith(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                if (item.members > 0) ...[
                                  const SizedBox(height: 2),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.people_outline_rounded,
                                        size: 12,
                                        color: Colors.white.withValues(alpha: 0.85),
                                      ),
                                      const SizedBox(width: 3),
                                      Flexible(
                                        child: Text(
                                          userCountFormat.format(item.members),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.labelSmall?.copyWith(
                                            color: Colors.white.withValues(alpha: 0.85),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                          if (isMedia)
                            _MalStatusCircleButton(
                              item: item,
                              category: category,
                              size: 34,
                              onDarkOverlay: true,
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            item.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          if (caption.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              caption,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(color: muted),
            ),
          ],
        ],
      ),
    );
  }
}

/// Circular status icon button (or `+` when not in the user's list) that opens
/// the Quick Edit sheet for MAL media results.
class _MalStatusCircleButton extends StatelessWidget {
  final Anime item;
  final String category;
  final double size;
  final bool onDarkOverlay;

  const _MalStatusCircleButton({
    required this.item,
    required this.category,
    this.size = 40,
    this.onDarkOverlay = false,
  });

  @override
  Widget build(BuildContext context) {
    final cacheCategory = category == SearchCategory.manga ? 'manga' : 'anime';
    return ValueListenableBuilder<CachedListStatus?>(
      valueListenable: ListStatusCache.instance.watch(item.id, category: cacheCategory),
      builder: (context, cached, _) {
        final status = cached?.status ?? item.myListStatus?.status;
        return SearchStatusCircleButton(
          status: status,
          size: size,
          onDarkOverlay: onDarkOverlay,
          onTap: () => showContentEditSheet(context, category, item),
        );
      },
    );
  }
}

/// Shared circular status indicator / `+` button for MAL and AniList search cards.
class SearchStatusCircleButton extends StatelessWidget {
  final String? status;
  final double size;
  final bool onDarkOverlay;
  final VoidCallback onTap;

  const SearchStatusCircleButton({
    super.key,
    required this.status,
    required this.onTap,
    this.size = 40,
    this.onDarkOverlay = false,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = AppColors.of(context);
    final norm = status?.toLowerCase();
    final (Color bg, Color fg, IconData icon) = switch (norm) {
      'watching' || 'reading' || 'current' || 'repeating' => (
          colors.watching.color,
          colors.watching.onColor,
          Icons.play_arrow_rounded,
        ),
      'completed' => (
          colors.completed.color,
          colors.completed.onColor,
          Icons.check_rounded,
        ),
      'plan_to_watch' || 'plan_to_read' || 'planning' => (
          colors.planned.color,
          colors.planned.onColor,
          Icons.bookmark_rounded,
        ),
      'on_hold' || 'paused' => (
          colors.onHold.color,
          colors.onHold.onColor,
          Icons.pause_rounded,
        ),
      'dropped' => (
          colors.dropped.color,
          colors.dropped.onColor,
          Icons.close_rounded,
        ),
      _ => (
          onDarkOverlay
              ? Colors.white.withValues(alpha: 0.22)
              : scheme.surfaceContainerHighest,
          onDarkOverlay ? Colors.white : scheme.onSurface,
          Icons.add_rounded,
        ),
    };

    return Tooltip(
      message: S.current.Edit,
      child: Material(
        color: bg,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: size,
            height: size,
            child: Icon(icon, size: size * 0.52, color: fg),
          ),
        ),
      ),
    );
  }
}

/// A row with a picture (or icon), a title, up to two secondary lines and a trailing widget; the
/// shape of every non anime / manga result.
class EntityTile extends StatelessWidget {
  final Widget leading;
  final double leadingHeight;
  final String title;
  final String? subtitle;
  final String? meta;
  final IconData? metaIcon;
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final int titleLines;

  const EntityTile({
    super.key,
    required this.leading,
    required this.leadingHeight,
    required this.title,
    this.subtitle,
    this.meta,
    this.metaIcon,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.titleLines = 2,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          children: [
            leading,
            const SizedBox(width: 12),
            Expanded(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: leadingHeight),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: titleLines,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall,
                    ),
                    if (subtitle != null && subtitle!.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(color: muted),
                      ),
                    ],
                    if (meta != null && meta!.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          if (metaIcon != null) ...[
                            Icon(metaIcon, size: 14, color: theme.colorScheme.primary),
                            const SizedBox(width: 4),
                          ],
                          Expanded(
                            child: Text(
                              meta!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.primary),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (trailing != null) trailing!,
          ],
        ),
      ),
    );
  }
}

/// A character or a person (Jikan result: the score field carries the number of favorites).
class PersonTile extends StatelessWidget {
  final Anime item;
  final bool isCharacter;

  const PersonTile({super.key, required this.item, required this.isCharacter});

  @override
  Widget build(BuildContext context) {
    return EntityTile(
      leading: SearchThumb(
        url: item.imageUrl,
        width: 64,
        height: 90,
        icon: isCharacter ? Icons.face_rounded : Icons.person_rounded,
      ),
      leadingHeight: 90,
      title: item.title,
      meta: item.members > 0 ? S.current.Srch_Favorites_Count(userCountFormat.format(item.members)) : null,
      metaIcon: Icons.favorite_rounded,
      onTap: () => gotoPage(
        context: context,
        newPage: CharacterScreen(
          id: item.id,
          category: isCharacter ? SearchCategory.character : SearchCategory.person,
        ),
      ),
    );
  }
}

/// A club, article or other result of the "all" view, which MyAnimeList gives as
/// the shared [Anime] shape (`status` carries the author, `startDate` the date).
class AllItemTile extends StatelessWidget {
  final Anime item;
  final String category;

  const AllItemTile({super.key, required this.item, required this.category});

  @override
  Widget build(BuildContext context) {
    final byLine = [
      if (item.status != null && item.status!.isNotEmpty) S.current.Srch_By(item.status!),
      if (item.startDate != null && item.startDate!.isNotEmpty) item.startDate!,
    ].join('  ·  ');
    final isClub = category == SearchCategory.club;
    return EntityTile(
      leading: SearchThumb(
        url: item.imageUrl,
        width: 80,
        height: 100,
        icon: iconForCategory(category),
      ),
      leadingHeight: 100,
      title: item.title,
      titleLines: 3,
      subtitle: isClub || byLine.isEmpty ? null : byLine,
      meta: isClub && item.members > 0 ? S.current.Srch_Members(userCountFormat.format(item.members)) : null,
      metaIcon: isClub ? Icons.people_rounded : null,
      onTap: () => _open(context),
    );
  }

  void _open(BuildContext context) {
    switch (category) {
      case SearchCategory.club:
        gotoPage(
          context: context,
          newPage: ClubScreen(
            clubHtml: ClubHtml(
              id: item.id,
              name: item.title,
              imgUrl: item.imageUrl.isNotEmpty ? item.imageUrl : null,
            ),
          ),
        );
      case SearchCategory.news:
      case SearchCategory.featured:
        gotoPage(
          context: context,
          newPage: FeaturedScreen(
            id: item.id,
            featureTitle: item.title,
            imgUrl: item.imageUrl,
            category: category,
          ),
        );
      case SearchCategory.anime:
      case SearchCategory.manga:
        openMedia(context, item, category);
    }
  }
}

/// A MyAnimeList user: a tap opens the profile, a long press the quick sheet.
class UserTile extends StatelessWidget {
  final MalUserNode user;

  const UserTile({super.key, required this.user});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return EntityTile(
      leading: SearchThumb(url: user.imageUrl, width: 48, height: 48, radius: 24, icon: Icons.person_rounded),
      leadingHeight: 48,
      title: user.username,
      subtitle: user.lastOnline,
      trailing: Icon(Icons.chevron_right_rounded, color: theme.colorScheme.onSurfaceVariant),
      onTap: () => openUserProfile(context, user.username),
      onLongPress: () => AppRoutes.openUserPop(context, tracker: AccountType.myanimelist, username: user.username),
    );
  }
}

/// Opens the MyAnimeList profile of [username]; search users are MyAnimeList users whatever the
/// active account is.
void openUserProfile(BuildContext context, String username) {
  AppRoutes.openUserProfile(context, tracker: AccountType.myanimelist, username: username);
}

/// A club from the club search (a map of the scraped fields).
class ClubTile extends StatelessWidget {
  final Map<String, dynamic> club;

  const ClubTile({super.key, required this.club});

  @override
  Widget build(BuildContext context) {
    final name = club['name'] as String? ?? '';
    final desc = club['desc'] as String? ?? '';
    final members = club['members'] as String? ?? '';
    final imgUrl = club['imgUrl'] as String?;
    final lastPostBy = club['lastPostBy'] as String?;
    final lastPostTime = club['lastPostTime'] as String?;
    final clubId = club['id'] as int?;
    final last = lastPostBy != null && lastPostTime != null ? '$lastPostBy · $lastPostTime' : null;
    return EntityTile(
      leading: SearchThumb(url: imgUrl, width: 70, height: 98, radius: 6, icon: Icons.groups_rounded),
      leadingHeight: 98,
      title: name,
      subtitle: desc.isEmpty ? null : desc,
      meta: [if (members.isNotEmpty) members, if (last != null) last].join('  ·  '),
      metaIcon: members.isNotEmpty ? Icons.people_rounded : null,
      onTap: clubId == null
          ? null
          : () => gotoPage(
                context: context,
                newPage: ClubScreen(
                  clubHtml: ClubHtml(id: clubId, name: name, imgUrl: imgUrl, desc: desc, members: members),
                ),
              ),
    );
  }
}

/// A news or featured article from the article search.
class ArticleTile extends StatelessWidget {
  final AnimeNewsOrFeaturedItem item;
  final bool isNews;
  final ValueChanged<String>? onTagTap;

  const ArticleTile({
    super.key,
    required this.item,
    required this.isNews,
    this.onTagTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tags = item.tags.isEmpty
        ? const <String>[]
        : item.tags.split(',').map((t) => t.trim()).where((t) => t.isNotEmpty).toList();
    return InkWell(
      onTap: () => gotoPage(
        context: context,
        newPage: FeaturedScreen(
          id: item.id,
          featureTitle: item.title,
          imgUrl: item.imageUrl,
          category: isNews ? SearchCategory.news : SearchCategory.featured,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SearchThumb(
              url: item.imageUrl,
              width: 100,
              height: 130,
              icon: isNews ? Icons.newspaper_rounded : Icons.article_rounded,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: SizedBox(
                height: 130,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall,
                    ),
                    if (item.text.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final style = theme.textTheme.bodySmall
                                ?.copyWith(color: scheme.onSurfaceVariant);
                            final lineHeight = (style?.fontSize ?? 12.0) *
                                (style?.height ?? 1.35) *
                                MediaQuery.textScalerOf(context).scale(1.0);
                            final maxLines =
                                (constraints.maxHeight / lineHeight)
                                    .floor()
                                    .clamp(1, 20);
                            return Text(
                              item.text,
                              maxLines: maxLines,
                              overflow: TextOverflow.ellipsis,
                              style: style,
                            );
                          },
                        ),
                      ),
                    ] else
                      const Spacer(),
                    if (tags.isNotEmpty)
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (var i = 0; i < (tags.length > 4 ? 4 : tags.length); i++) ...[
                              if (i > 0)
                                Text(
                                  '  ·  ',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: scheme.primary.withValues(alpha: 0.7),
                                  ),
                                ),
                              Material(
                                color: Colors.transparent,
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(4),
                                  onTap: onTagTap == null
                                      ? null
                                      : () => onTagTap!(tags[i]),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 2),
                                    child: Text(
                                      tags[i],
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.labelSmall?.copyWith(
                                        color: scheme.primary,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// An interest stack (a map of the scraped fields), matching Explore's card layout.
class StackTile extends StatelessWidget {
  final Map<String, dynamic> stack;

  const StackTile({super.key, required this.stack});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 7),
      child: InterestStackCard(
        stack: InterestStack.fromJson(stack),
        isHoriz: false,
      ),
    );
  }
}
