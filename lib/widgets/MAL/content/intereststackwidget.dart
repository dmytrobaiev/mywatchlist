import 'package:flutter/material.dart';
import 'package:mywatchlist/constants/constants.dart' show DisplayType, gotoPage;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/MAL/interest_stack_detail_screen.dart';
import 'package:mywatchlist/services/api/MAL/scrapper/anime_detailed_html.dart';
import 'package:mywatchlist/widgets/MAL/review/user_link.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/common/share_builder.dart';

/// Interest stacks as a horizontal strip (detail page) or a vertical list (stack screen,
/// "view all"): a fan of pictures, the title, the author (tap = quick user sheet), the
/// counts and, in the vertical layout, the date and the description.
class InterestStackContentList extends StatelessWidget {
  final DisplayType type;
  final double horizPadding;
  final List<InterestStack> interestStacks;
  static BorderRadius radius = BorderRadius.circular(12.0);
  final EdgeInsetsGeometry? padding;
  final bool shrinkWrap;

  /// Optional cover URL of the current detail page title; appended as a 3rd
  /// poster in horizontal fans when MAL only includes 2 posters and none of
  /// the stack's existing posters match [fallbackCoverUrl] or
  /// [fallbackExcludeUrls].
  final String? fallbackCoverUrl;

  /// Additional artwork URLs (e.g. alternate key visuals from MAL `pictures`)
  /// belonging to the same title as [fallbackCoverUrl]; if any stack poster
  /// matches one of these canonically, [fallbackCoverUrl] is skipped to avoid
  /// showing the same title twice.
  final List<String> fallbackExcludeUrls;

  const InterestStackContentList({
    super.key,
    required this.horizPadding,
    required this.interestStacks,
    this.shrinkWrap = false,
    this.padding,
    this.type = DisplayType.list_horiz,
    this.fallbackCoverUrl,
    this.fallbackExcludeUrls = const <String>[],
  });

  bool get isHoriz => type == DisplayType.list_horiz;

  @override
  Widget build(BuildContext context) {
    if (isHoriz) {
      return SizedBox(
        height: 242,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: padding ?? EdgeInsets.symmetric(horizontal: horizPadding),
          itemCount: interestStacks.length,
          separatorBuilder: (_, __) => const SizedBox(width: 14),
          itemBuilder: (context, index) => InterestStackCard(
            stack: interestStacks[index],
            isHoriz: true,
            fallbackCoverUrl: fallbackCoverUrl,
            fallbackExcludeUrls: fallbackExcludeUrls,
          ),
        ),
      );
    }
    return ListView.builder(
      scrollDirection: Axis.vertical,
      shrinkWrap: shrinkWrap,
      physics: shrinkWrap ? const NeverScrollableScrollPhysics() : null,
      padding: padding ?? const EdgeInsets.symmetric(vertical: 20, horizontal: 5),
      itemCount: interestStacks.length,
      itemBuilder: (context, index) =>
          InterestStackCard(stack: interestStacks[index], isHoriz: false),
    );
  }
}

/// Interest Stack card:
/// - Horizontal (`isHoriz == true`, Details & Explore carousels): overlapping
///   horizontal fan of posters above a bold title and compact `user · N entries`
///   metadata row.
/// - Vertical (`isHoriz == false`, "View all" list): side-by-side layered cover,
///   title, clickable author, entries/restacks, date, and expandable description.
class InterestStackCard extends StatelessWidget {
  final InterestStack stack;
  final bool isHoriz;
  final String? fallbackCoverUrl;
  final List<String> fallbackExcludeUrls;

  const InterestStackCard({
    super.key,
    required this.stack,
    this.isHoriz = false,
    this.fallbackCoverUrl,
    this.fallbackExcludeUrls = const <String>[],
  });

  @override
  Widget build(BuildContext context) {
    if (isHoriz) return _buildHorizontal(context);
    return _buildVertical(context);
  }

  Widget _buildHorizontal(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final radius = InterestStackContentList.radius;
    final username = stack.username?.trim();
    final hasUser = username != null && username.isNotEmpty;
    final linkable = hasUser && isLinkableUser(username);
    final entriesText = S.current.Social_Stack_Entries(stack.entries ?? 0);
    final metaStyle = theme.textTheme.bodySmall?.copyWith(
      fontSize: 12.5,
      color: scheme.onSurfaceVariant,
    );

    return SizedBox(
      width: InterestStackPosterFan.defaultWidth,
      child: Material(
        borderRadius: radius,
        type: MaterialType.transparency,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => gotoPage(
            context: context,
            newPage: InterestStackDetailScreen(stack: stack),
          ),
          borderRadius: radius,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              InterestStackPosterFan(
                images: stack.imageUrls ?? const <String>[],
                fallbackCoverUrl: fallbackCoverUrl,
                fallbackExcludeUrls: fallbackExcludeUrls,
              ),
              const SizedBox(height: 10),
              Text(
                stack.title?.trim() ?? '',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  height: 1.25,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  if (hasUser) ...[
                    Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        Icons.person_rounded,
                        size: 13,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: linkable
                          ? GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => openMalUser(context, username),
                              child: Text(
                                username,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: metaStyle,
                              ),
                            )
                          : Text(
                              username,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: metaStyle,
                            ),
                    ),
                    Text(' · ', style: metaStyle),
                  ],
                  Text(
                    entriesText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: metaStyle,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildVertical(BuildContext context) {
    final theme = Theme.of(context);
    final radius = InterestStackContentList.radius;
    final images = List<String>.from((stack.imageUrls ?? const <String>[]).reversed);
    final updatedAt = stack.updatedAt;
    final description = stack.description;
    final secondary = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 10),
      child: Material(
        borderRadius: radius,
        type: MaterialType.transparency,
        child: InkWell(
          onTap: () => gotoPage(context: context, newPage: InterestStackDetailScreen(stack: stack)),
          borderRadius: radius,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 112,
                height: 160,
                child: InterestStackPictures(images: images),
              ),
              const SizedBox(width: 15),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 10),
                    Text(
                      stack.title?.trim() ?? '',
                      maxLines: 5,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(fontSize: 16),
                    ),
                    InterestStackAuthor(username: stack.username),
                    const SizedBox(height: 8),
                    Text(S.current.Social_Stack_Entries(stack.entries ?? 0), style: secondary),
                    const SizedBox(height: 4),
                    Text(S.current.Social_Stack_Restacks(stack.reStacks ?? 0), style: secondary),
                    if (updatedAt != null && updatedAt.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(updatedAt, style: secondary),
                    ],
                    if (description != null && description.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      _StackCardDescription(description: description),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Overlapping horizontal fan of posters for Interest Stack carousel cards:
/// renders up to 4 distinct posters fanned left-to-right (frontmost on the left,
/// upright front stack with a playfully tilted trailing poster when 2 or more
/// posters are present), or a single upright placeholder when no images exist.
/// When fewer than 3 posters are present and [fallbackCoverUrl] does not match
/// any existing poster (canonically against [fallbackCoverUrl] and
/// [fallbackExcludeUrls]), [fallbackCoverUrl] is appended as a trailing poster.
class InterestStackPosterFan extends StatelessWidget {
  static const double defaultWidth = 228;
  static const double defaultHeight = 152;
  static const double _posterWidth = 102;
  static const double _trailingTiltRad = 0.085;

  static final RegExp _malImageKeyPattern = RegExp(
    r'/images/(anime|manga)/(\d+)/(\d+)[ltv]?(?:\.[a-z0-9]+)?$',
    caseSensitive: false,
  );

  /// Canonical identity key for poster deduplication.
  ///
  /// For MAL CDN anime/manga covers, strips resize prefixes (`/r/WxH/`),
  /// size suffixes (`l`/`t`/`v`), extensions (`.jpg`/`.webp`/etc.), and query
  /// parameters so every variant of the same artwork resolves to the same key.
  /// Non-MAL URLs fall back to their trimmed string.
  @visibleForTesting
  static String canonicalPosterKey(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return '';
    final uri = Uri.tryParse(trimmed);
    if (uri != null && uri.host.toLowerCase().contains('myanimelist')) {
      final match = _malImageKeyPattern.firstMatch(uri.path);
      if (match != null) {
        return 'images/${match.group(1)!.toLowerCase()}/${match.group(2)}/${match.group(3)}';
      }
    }
    return trimmed;
  }

  final List<String> images;
  final String? fallbackCoverUrl;
  final List<String> fallbackExcludeUrls;
  final double width;
  final double height;

  const InterestStackPosterFan({
    super.key,
    required this.images,
    this.fallbackCoverUrl,
    this.fallbackExcludeUrls = const <String>[],
    this.width = defaultWidth,
    this.height = defaultHeight,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final seenKeys = <String>{};
    final ordered = <String>[];
    for (final raw in images) {
      final url = raw.trim();
      if (url.isEmpty) continue;
      if (seenKeys.add(canonicalPosterKey(url))) {
        ordered.add(url);
      }
    }
    final extra = fallbackCoverUrl?.trim();
    if (ordered.length < 3 && extra != null && extra.isNotEmpty) {
      final excludeKeys = <String>{
        canonicalPosterKey(extra),
        for (final raw in fallbackExcludeUrls)
          if (raw.trim().isNotEmpty) canonicalPosterKey(raw),
      }..remove('');
      if (!seenKeys.any(excludeKeys.contains)) {
        ordered.add(extra);
      }
    }
    final shown = ordered.take(4).toList();
    final layerCount = shown.isEmpty ? 1 : shown.length;
    final stepX = layerCount == 4 ? 38.0 : layerCount == 2 ? 70.0 : 50.0;
    const radius = BorderRadius.all(Radius.circular(12));
    final border = Border.all(color: scheme.surface, width: 1.5);

    return IgnorePointer(
      child: SizedBox(
        width: width,
        height: height,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            for (var k = layerCount - 1; k >= 0; k--)
              _buildLayer(
                scheme: scheme,
                index: k,
                isLast: layerCount > 1 && k == layerCount - 1,
                stepX: stepX,
                imageUrl: k < shown.length ? shown[k] : null,
                radius: radius,
                border: border,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildLayer({
    required ColorScheme scheme,
    required int index,
    required bool isLast,
    required double stepX,
    required String? imageUrl,
    required BorderRadius radius,
    required Border border,
  }) {
    final left = isLast ? index * stepX - 2.0 : index * stepX;
    final Widget card = imageUrl != null
        ? DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: radius,
              border: border,
            ),
            child: ClipRRect(
              borderRadius: radius,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  AppImage(
                    url: imageUrl,
                    fit: BoxFit.cover,
                    placeholderColor: scheme.surfaceContainerHighest,
                  ),
                  if (index > 0)
                    ColoredBox(
                      color: scheme.scrim.withValues(
                        alpha: isLast ? 0.16 : 0.06 * index,
                      ),
                    ),
                ],
              ),
            ),
          )
        : DecoratedBox(
            key: ValueKey('interest-stack-fan-back-$index'),
            decoration: BoxDecoration(
              color: InterestStackPictures.tabColorFor(
                scheme,
                depth: index == 0 ? 1 : index.clamp(1, 2),
              ),
              borderRadius: radius,
              border: border,
            ),
            child: index == 0
                ? Center(
                    child: Icon(
                      Icons.collections_bookmark_outlined,
                      color: scheme.onSurfaceVariant,
                    ),
                  )
                : null,
          );

    return Positioned(
      left: left,
      width: _posterWidth,
      top: isLast ? 8.0 : 2.0,
      bottom: isLast ? 8.0 : 2.0,
      child: isLast
          ? Transform.rotate(
              key: const ValueKey('interest-stack-fan-last'),
              angle: _trailingTiltRad,
              alignment: Alignment.center,
              child: card,
            )
          : card,
    );
  }
}

class _StackCardDescription extends StatefulWidget {
  final String description;

  const _StackCardDescription({required this.description});

  @override
  State<_StackCardDescription> createState() => _StackCardDescriptionState();
}

class _StackCardDescriptionState extends State<_StackCardDescription> {
  static const int _collapsedLines = 3;
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodySmall;
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(text: widget.description, style: style),
          maxLines: _collapsedLines,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout(maxWidth: constraints.maxWidth);
        final overflows = painter.didExceedMaxLines;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AnimatedSize(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topLeft,
              child: Text(
                widget.description,
                maxLines: _expanded ? null : _collapsedLines,
                overflow: _expanded ? TextOverflow.visible : TextOverflow.ellipsis,
                style: style,
              ),
            ),
            if (overflows)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => _expanded = !_expanded),
                child: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _expanded
                            ? Icons.keyboard_arrow_up
                            : Icons.keyboard_arrow_down,
                        size: 18,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 2),
                      Text(
                        _expanded ? S.current.Social_Show_Less : S.current.Social_Show_More,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.primary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// "by {username}" under a stack title. A real user opens the quick user sheet; the
/// placeholder names MAL uses for deleted accounts are shown as plain text.
class InterestStackAuthor extends StatelessWidget {
  final String? username;
  final TextAlign align;

  const InterestStackAuthor({super.key, required this.username, this.align = TextAlign.start});

  @override
  Widget build(BuildContext context) {
    final name = username;
    if (name == null || name.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final linkable = isLinkableUser(name);
    final text = Text(
      S.current.Social_Stack_By(name),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: align,
      style: theme.textTheme.bodyMedium?.copyWith(
        color: linkable ? theme.colorScheme.primary : null,
      ),
    );
    if (!linkable) return Padding(padding: const EdgeInsets.only(top: 10), child: text);
    return Semantics(
      button: true,
      label: S.current.Social_Open_Profile(name),
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: () => openMalUser(context, name),
        child: Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: text),
      ),
    );
  }
}

/// Decorative layered stack of posters: a rounded front cover with two stepped
/// receding layers peeking above the top edge. By default ([showBackImages] =
/// false) renders only the single front cover with theme-adapted Mix-style
/// receding tabs; set [showBackImages] = true on the stack detail page to
/// render up to 3 distinct cover images. Purely visual (non-interactive).
class InterestStackPictures extends StatelessWidget {
  final List<String> images;
  final bool showBackImages;

  const InterestStackPictures({
    super.key,
    required this.images,
    this.showBackImages = false,
  });

  /// Theme-adapted Mix-style placeholder tab fill for receding [depth] (1 or 2).
  @visibleForTesting
  static Color tabColorFor(ColorScheme scheme, {required int depth}) {
    final isDark = scheme.brightness == Brightness.dark;
    if (depth == 1) {
      return Color.alphaBlend(
        scheme.onSurface.withValues(alpha: isDark ? 0.24 : 0.18),
        scheme.surfaceContainerHighest,
      );
    }
    return Color.alphaBlend(
      scheme.onSurface.withValues(alpha: isDark ? 0.13 : 0.09),
      scheme.surfaceContainerHigh,
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final clean = [
      for (final url in images)
        if (url.trim().isNotEmpty) url.trim(),
    ];
    if (clean.isEmpty) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Center(
          child: Icon(
            Icons.collections_bookmark_outlined,
            color: scheme.onSurfaceVariant,
          ),
        ),
      );
    }
    // Reversed input from `InterestStackCard` puts the primary cover last;
    // keep distinct URLs with the primary cover first and up to 2 receding
    // back layers. When fewer than 3 distinct images exist, render stepped
    // theme-adapted Mix-style tabs instead of duplicating the front artwork.
    final seen = <String>{};
    final ordered = [
      for (final url in clean.reversed)
        if (seen.add(url)) url,
    ];
    final front = ordered.first;
    const backCount = 2;
    const stepY = 5.0;
    const stepX = 8.0;
    const radius = BorderRadius.all(Radius.circular(10));
    final frontTop = backCount * stepY;
    final border = Border.all(
      color: scheme.surface,
      width: 1.5,
    );

    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          for (var depth = backCount; depth >= 1; depth--)
            Positioned(
              left: depth * stepX,
              right: depth * stepX,
              top: (backCount - depth) * stepY,
              bottom: depth * stepY,
              child: showBackImages && ordered.length > depth
                  ? DecoratedBox(
                      position: DecorationPosition.foreground,
                      decoration: BoxDecoration(
                        borderRadius: radius,
                        border: border,
                      ),
                      child: ClipRRect(
                        borderRadius: radius,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            AppImage(
                              url: ordered[depth],
                              fit: BoxFit.cover,
                              placeholderColor: scheme.surfaceContainerHighest,
                            ),
                            ColoredBox(
                              color: scheme.scrim.withValues(
                                alpha: depth == 1 ? 0.30 : 0.48,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : DecoratedBox(
                      key: ValueKey('interest-stack-tab-$depth'),
                      decoration: BoxDecoration(
                        color: tabColorFor(scheme, depth: depth),
                        borderRadius: radius,
                        border: border,
                      ),
                    ),
            ),
          Positioned(
            left: 0,
            right: 0,
            top: frontTop,
            bottom: 0,
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: radius,
                border: border,
              ),
              child: ClipRRect(
                borderRadius: radius,
                child: ColoredBox(
                  color: scheme.surfaceContainerLow,
                  child: AppImage(
                    url: front,
                    fit: BoxFit.cover,
                    placeholderColor: scheme.surfaceContainerLow,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Address of a stack page on MyAnimeList: the scraper may give a path (`/stacks/12`) or a
/// full address. Null without a usable address.
String? stackWebUrl(String? url) {
  if (url == null || url.trim().isEmpty) return null;
  final value = url.trim();
  if (value.startsWith('http')) return value;
  return 'https://myanimelist.net${value.startsWith('/') ? '' : '/'}$value';
}

/// Fields offered by the share builder for a stack: link, title, author, the first
/// [maxEntries] entry titles and the description. Empty values are left out.
List<ShareField> stackShareFields({
  String? url,
  String? title,
  String? author,
  List<String> entries = const [],
  String? description,
  int maxEntries = 30,
}) {
  final shown = entries.where((e) => e.trim().isNotEmpty).take(maxEntries).toList();
  return [
    if (url != null && url.isNotEmpty) ShareField(label: S.current.Url, value: url, labelled: false),
    if (title != null && title.trim().isNotEmpty) ShareField(label: S.current.Title, value: title.trim()),
    if (author != null && author.isNotEmpty) ShareField(label: S.current.Social_Stack_Share_Author, value: author),
    if (shown.isNotEmpty)
      ShareField(
        label: S.current.Social_Stack_Share_Entries,
        value: shown.map((e) => '- $e').join('\n'),
        selected: false,
      ),
    if (description != null && description.trim().isNotEmpty)
      ShareField(label: S.current.Social_Stack_Share_Description, value: description.trim(), selected: false),
  ];
}
