import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/widgets/Anilist/social/anilist_links.dart' show openAnilistUser;
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/common/avatar_widget.dart';
import 'package:mywatchlist/widgets/loading/shimmercolor.dart';

/// The building blocks of the AniList forum, activity, review and inbox screens, in the look
/// of MyAnimeList's forum (round avatars, flat rows, centred messages), for AniList users:
/// an avatar opens the AniList profile, never a MyAnimeList one.

/// A round user picture, the kaomoji placeholder while it loads or without a picture. With
/// [tappable], a tap opens the AniList profile of [username].
class AnilistAvatar extends StatelessWidget {
  const AnilistAvatar({super.key, required this.username, this.url, this.size = 40, this.tappable = true});

  final String? username;
  final String? url;
  final double size;
  final bool tappable;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const placeholder = PersonPlaceholder(radius: BorderRadius.zero);
    final circle = SizedBox(
      width: size,
      height: size,
      child: ClipOval(
        child: ColoredBox(
          color: scheme.surfaceContainerHighest,
          child: AppImage.isNoPicture(url)
              ? placeholder
              : AppImage(
                  url: url,
                  width: size,
                  height: size,
                  person: true,
                  errorWidget: (_) => placeholder,
                  placeholder: (_) => placeholder,
                ),
        ),
      ),
    );
    final name = username?.trim() ?? '';
    if (!tappable || name.isEmpty) return circle;
    return Semantics(
      button: true,
      label: name,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => openAnilistUser(context, name),
        child: circle,
      ),
    );
  }
}

/// A centred icon, title and optional text and Retry button; scrollable so a pull to refresh
/// still works over it.
class AnilistMessage extends StatelessWidget {
  const AnilistMessage({
    super.key,
    required this.icon,
    required this.title,
    this.body,
    this.onRetry,
    this.scrollable = true,
  });

  final IconData icon;
  final String title;
  final String? body;
  final VoidCallback? onRetry;
  final bool scrollable;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 48, color: scheme.onSurfaceVariant),
          const SizedBox(height: 16),
          Text(title, textAlign: TextAlign.center, style: theme.textTheme.titleMedium?.copyWith(color: scheme.onSurface)),
          if (body != null) ...[
            const SizedBox(height: 8),
            Text(body!,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
          ],
          if (onRetry != null) ...[
            const SizedBox(height: 20),
            FilledButton.tonalIcon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: Text(S.current.Fc_Retry),
            ),
          ],
        ],
      ),
    );
    if (!scrollable) return Center(child: content);
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.hasBoundedHeight ? constraints.maxHeight : 0),
          child: Center(child: content),
        ),
      ),
    );
  }
}

/// Placeholder rows while a list loads (a few rows in a column, never a long list).
class AnilistSkeleton extends StatelessWidget {
  const AnilistSkeleton({
    super.key,
    this.count = 6,
    this.rowHeight = 64,
    this.round = false,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
  });

  final int count;
  final double rowHeight;

  /// A round picture slot on the left (people), else plain bars.
  final bool round;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final shape = Theme.of(context).colorScheme.surfaceContainerHighest;
    Widget bar(double height, {double? width}) => Container(
          height: height,
          width: width,
          decoration: BoxDecoration(color: shape, borderRadius: BorderRadius.circular(6)),
        );
    // Clipped, never overflowing, when the rows are taller than the room left.
    return ShimmerColor(
      SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        padding: padding,
        child: Column(
          children: [
            for (var i = 0; i < count; i++)
              SizedBox(
                height: rowHeight,
                child: Row(
                  children: [
                    if (round) ...[
                      Container(width: 40, height: 40, decoration: BoxDecoration(color: shape, shape: BoxShape.circle)),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [bar(14), const SizedBox(height: 8), bar(10, width: 140)],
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
}

/// A small icon and text pill (views, replies…).
class AnilistStatChip extends StatelessWidget {
  const AnilistStatChip({super.key, required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(color: scheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: scheme.onSurfaceVariant),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
