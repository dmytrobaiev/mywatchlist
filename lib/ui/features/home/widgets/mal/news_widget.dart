import 'package:flutter/material.dart';
import 'package:mywatchlist/domain/models/constants.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/featured_screen.dart';
import 'package:mywatchlist/ui/core/widgets/common/app_image.dart';
import 'package:mywatchlist/ui/core/widgets/common/avatar_widget.dart';
import 'package:mywatchlist/ui/core/widgets/common/image_preview.dart';

/// The horizontal row of news (or featured) articles of the home: a card per article with its
/// picture, title, start of the text and tags.
///
/// The picture also fills the card behind the text, washed out by a flat surface-coloured layer
/// (no `Opacity`, no clip per item: both force an offscreen layer on every scrolled frame).
class HomePageNewsWidget extends StatelessWidget {
  final List<Map<String, String>> featuredList;
  final String category;
  const HomePageNewsWidget(this.featuredList, {super.key, this.category = 'news'});

  static const double _radius = 12;
  static const double _cardWidth = 320;
  static const double _height = 250;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: _height,
      child: ListView.builder(
        padding: const EdgeInsets.only(left: 12, right: 15),
        itemCount: featuredList.length,
        scrollDirection: Axis.horizontal,
        itemExtent: _cardWidth,
        itemBuilder: (context, index) => _NewsCard(
          node: featuredList[index],
          category: category,
        ),
      ),
    );
  }
}

class _NewsCard extends StatelessWidget {
  final Map<String, String> node;
  final String category;

  const _NewsCard({required this.node, required this.category});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final imageUrl = node['imageUrl'] ?? '';
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          final id = int.tryParse(node['id'] ?? '');
          if (id != null) {
            gotoPage(
              context: context,
              newPage: FeaturedScreen(
                id: id,
                featureTitle: node['title'],
                imgUrl: imageUrl.isEmpty ? null : imageUrl,
                category: category,
              ),
            );
          }
        },
        child: Stack(
          children: [
            if (imageUrl.isNotEmpty)
              Positioned.fill(
                child: AppImage(
                  url: imageUrl,
                  width: HomePageNewsWidget._cardWidth,
                  height: HomePageNewsWidget._height,
                  fit: BoxFit.cover,
                ),
              ),
            if (imageUrl.isNotEmpty)
              Positioned.fill(
                child: ColoredBox(color: theme.cardColor.withValues(alpha: 0.9)),
              ),
            _NewsTile(node: node, imageUrl: imageUrl),
          ],
        ),
      ),
    );
  }
}

class _NewsTile extends StatelessWidget {
  final Map<String, String> node;
  final String imageUrl;

  const _NewsTile({required this.node, required this.imageUrl});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Row(
      children: [
        if (imageUrl.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 10),
            child: PreviewableImageHero(
              url: imageUrl,
              placeholderSize: const Size(120, 220),
              placeholderFit: BoxFit.cover,
              builder: (context, heroTag, openPreview) => Hero(
                tag: heroTag,
                child: Material(
                  type: MaterialType.transparency,
                  child: AvatarWidget(
                    height: 220,
                    width: 120,
                    url: imageUrl,
                    onTap: openPreview,
                    onLongPress: openPreview,
                    radius: BorderRadius.circular(HomePageNewsWidget._radius),
                    userRoundBorderforLoading: false,
                  ),
                ),
              ),
            ),
          ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 5),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  node['title'] ?? '',
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w400),
                  overflow: TextOverflow.ellipsis,
                  maxLines: 5,
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final style = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurface);
                      final lineHeight = (style?.fontSize ?? 12.0) *
                          (style?.height ?? 1.35) *
                          MediaQuery.textScalerOf(context).scale(1.0);
                      final maxLines = (constraints.maxHeight / lineHeight).floor().clamp(1, 20);
                      return Text(
                        node['text'] ?? '',
                        style: style,
                        maxLines: maxLines,
                        overflow: TextOverflow.ellipsis,
                      );
                    },
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  node['tags'] ?? '',
                  style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
