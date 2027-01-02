import 'package:flutter/material.dart';
import 'package:mywatchlist/widgets/music/music_widgets.dart';

// The cards of the music home's rows: a square picture with one or two lines under it.

/// The width of a card of a horizontal row.
const double musicCardSize = 132;

/// A horizontal row of [children] cards.
class MusicCardRow extends StatelessWidget {
  const MusicCardRow({super.key, required this.children, this.height = musicCardSize + 56});

  final List<Widget> children;
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: height,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: children.length,
          separatorBuilder: (_, __) => const SizedBox(width: 12),
          itemBuilder: (_, i) => children[i],
        ),
      );
}

/// A picture (or [art] in its place), a title and an optional subtitle; [round] for artists.
class MusicCard extends StatelessWidget {
  const MusicCard({
    super.key,
    required this.title,
    this.subtitle,
    this.cover,
    this.icon,
    this.art,
    this.round = false,
    required this.onTap,
  });

  final String title;
  final String? subtitle;
  final String? cover;
  final IconData? icon;

  /// Drawn instead of [cover] (the liked songs' heart, the new playlist's plus).
  final Widget? art;
  final bool round;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const size = musicCardSize;
    final radius = round ? size / 2 : 12.0;
    return SizedBox(
      width: size,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Column(
          crossAxisAlignment: round ? CrossAxisAlignment.center : CrossAxisAlignment.start,
          children: [
            art ??
                MusicCover(url: cover, size: size, radius: radius, icon: icon),
            const SizedBox(height: 8),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: round ? TextAlign.center : TextAlign.start,
              style: theme.textTheme.titleSmall,
            ),
            if (subtitle case final sub? when sub.isNotEmpty)
              Text(
                sub,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: round ? TextAlign.center : TextAlign.start,
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
          ],
        ),
      ),
    );
  }
}

/// A colored square with an icon: the art of the liked songs and new playlist cards.
class MusicIconArt extends StatelessWidget {
  const MusicIconArt({super.key, required this.icon, this.filled = false});

  final IconData icon;

  /// Primary colors (liked songs) instead of an outlined square (new playlist).
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: musicCardSize,
      height: musicCardSize,
      decoration: BoxDecoration(
        color: filled ? scheme.primaryContainer : scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
        border: filled ? null : Border.all(color: scheme.outlineVariant),
      ),
      child: Icon(icon, size: 44, color: filled ? scheme.onPrimaryContainer : scheme.onSurfaceVariant),
    );
  }
}

/// A section title with a widget at its end (the "play all" of "From your list").
class MusicSectionHeader extends StatelessWidget {
  const MusicSectionHeader({super.key, required this.title, this.action});

  final String title;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 20, 8, 6),
        child: Row(
          children: [
            Expanded(child: Text(title, style: Theme.of(context).textTheme.titleLarge)),
            if (action case final a?) a,
          ],
        ),
      );
}
