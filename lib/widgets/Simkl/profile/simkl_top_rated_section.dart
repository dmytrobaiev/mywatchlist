import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/widgets/Simkl/profile/simkl_profile_data.dart';
import 'package:mywatchlist/widgets/Simkl/profile/simkl_profile_states.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_catalogue.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_media_widgets.dart' show openSimklTitle;
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

/// The Top rated tab, laid out like MAL's Favorites: one shelf per catalogue of the titles
/// the user rated 9 or 10 (Simkl has no favorites).
class SimklTopRatedSection extends StatelessWidget {
  final SimklProfileData data;
  final String storageKey;

  const SimklTopRatedSection({super.key, required this.data, required this.storageKey});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final shelves = data.topRatedByKind;
    if (shelves.isEmpty) {
      return SimklProfileTabScroll(
        storageKey: storageKey,
        slivers: [simklTabFill(SimklProfileMessage(icon: Icons.favorite_border, title: s.Skpf_Top_Empty))],
      );
    }
    final kinds = shelves.keys.toList();
    return SimklProfileTabScroll(
      storageKey: storageKey,
      slivers: [
        SliverList.builder(
          itemCount: kinds.length,
          itemBuilder: (context, i) => _Shelf(title: simklKindLabel(kinds[i]), items: shelves[kinds[i]]!),
        ),
      ],
    );
  }
}

class _Shelf extends StatelessWidget {
  final String title;
  final List<ListEntryView> items;

  static const double _cardWidth = 100;
  static const double _imageHeight = 142;

  const _Shelf({required this.title, required this.items});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 10),
          child: Row(
            children: [
              Text(title, style: theme.textTheme.titleMedium),
              const SizedBox(width: 8),
              Text(
                '${items.length}',
                style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
        SizedBox(
          height: _imageHeight + 48,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemCount: items.length,
            itemBuilder: (context, i) {
              final e = items[i];
              return SizedBox(
                width: _cardWidth + 8,
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => openSimklTitle(
                    context,
                    simklId: e.id,
                    kind: SimklKind.ofCategory(e.category),
                    title: e.title,
                    posterUrl: e.imageUrl,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Stack(
                          children: [
                            AppImage(
                              url: e.imageUrl,
                              width: _cardWidth,
                              height: _imageHeight,
                              borderRadius: BorderRadius.circular(10),
                              placeholderColor: theme.colorScheme.surfaceContainerHighest,
                            ),
                            PositionedDirectional(top: 6, start: 6, child: _ScoreChip(score: e.score)),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(e.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelMedium),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _ScoreChip extends StatelessWidget {
  final int score;

  const _ScoreChip({required this.score});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(color: cs.surface.withValues(alpha: 0.9), borderRadius: BorderRadius.circular(8)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Text('★ $score', style: Theme.of(context).textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700)),
      ),
    );
  }
}
