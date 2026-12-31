import 'package:flutter/material.dart';
import 'package:mywatchlist/domain/models/constants.dart' show DisplayType, gotoPage;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/interest_stack_detail_screen.dart';
import 'package:mywatchlist/data/services/api/MAL/scrapper/anime_detailed_html.dart';
import 'package:mywatchlist/data/services/api/Tenrai/tenrai_stack_hydrator.dart';
import 'package:mywatchlist/ui/core/text/mal_content_linkifier.dart';
import 'package:mywatchlist/ui/features/reviews/widgets/user_link.dart';
import 'package:mywatchlist/ui/core/widgets/common/app_image.dart';
import 'package:mywatchlist/ui/core/widgets/common/share_builder.dart';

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
  final TenraiStackCoverHydrator? hydrator;

  const InterestStackContentList({
    super.key,
    required this.horizPadding,
    required this.interestStacks,
    this.shrinkWrap = false,
    this.padding,
    this.type = DisplayType.list_horiz,
    this.hydrator,
  });

  bool get isHoriz => type == DisplayType.list_horiz;

  @override
  Widget build(BuildContext context) {
    if (isHoriz) {
      return SizedBox(
        height: 246,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: padding ?? EdgeInsets.symmetric(horizontal: horizPadding),
          itemCount: interestStacks.length,
          separatorBuilder: (_, __) => const SizedBox(width: 14),
          itemBuilder: (context, index) => InterestStackCard(
            stack: interestStacks[index],
            isHoriz: true,
            hydrator: hydrator,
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
      itemBuilder: (context, index) => InterestStackCard(
        stack: interestStacks[index],
        isHoriz: false,
        hydrator: hydrator,
      ),
    );
  }
}

/// Interest Stack card:
/// - Horizontal (`isHoriz == true`, Details & Explore carousels): overlapping
///   horizontal fan of posters above a bold title and compact `user · N entries`
///   metadata row.
/// - Vertical (`isHoriz == false`, "View all" list): side-by-side layered cover,
///   title, clickable author, entries/restacks, date, and expandable description.
///
/// When [stack.imageUrls] is empty (as returned by Tenrai's stack list endpoints),
/// lazily hydrates up to 3 real entry posters from `GET /v1/stacks/{id}` via
/// [TenraiStackCoverHydrator] as the card mounts / scrolls into view.
class InterestStackCard extends StatefulWidget {
  final InterestStack stack;
  final bool isHoriz;
  final TenraiStackCoverHydrator? hydrator;

  const InterestStackCard({
    super.key,
    required this.stack,
    this.isHoriz = false,
    this.hydrator,
  });

  @override
  State<InterestStackCard> createState() => _InterestStackCardState();
}

class _InterestStackCardState extends State<InterestStackCard> {
  List<String>? _hydratedCovers;
  bool _hydrating = false;

  TenraiStackCoverHydrator get _hydrator =>
      widget.hydrator ?? TenraiStackCoverHydrator.instance;

  List<String> get _effectiveImages {
    final supplied = widget.stack.imageUrls;
    if (supplied != null && supplied.any((s) => s.trim().isNotEmpty)) {
      return supplied;
    }
    return _hydratedCovers ?? const <String>[];
  }

  @override
  void initState() {
    super.initState();
    _maybeHydrate();
  }

  @override
  void didUpdateWidget(covariant InterestStackCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.stack.url != widget.stack.url ||
        oldWidget.hydrator != widget.hydrator) {
      _hydratedCovers = null;
      _hydrating = false;
      _maybeHydrate();
    }
  }

  void _maybeHydrate() {
    final supplied = widget.stack.imageUrls;
    if (supplied != null && supplied.any((s) => s.trim().isNotEmpty)) return;
    final stackId = extractStackIdFromUrl(widget.stack.url);
    if (stackId == null) return;
    final cached = _hydrator.peekCovers(stackId);
    if (cached != null) {
      _hydratedCovers = cached;
      return;
    }
    _hydrating = true;
    _hydrator.hydrate(stackId).then((covers) {
      if (!mounted) return;
      if (extractStackIdFromUrl(widget.stack.url) != stackId) return;
      setState(() {
        _hydratedCovers = covers;
        _hydrating = false;
      });
    });
  }

  InterestStack get _stackWithCovers {
    final images = _effectiveImages;
    if (identical(images, widget.stack.imageUrls) || images.isEmpty) {
      return widget.stack;
    }
    return InterestStack(
      url: widget.stack.url,
      title: widget.stack.title,
      imageUrls: images,
      username: widget.stack.username,
      entries: widget.stack.entries,
      reStacks: widget.stack.reStacks,
      description: widget.stack.description,
      updatedAt: widget.stack.updatedAt,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.isHoriz) return _buildHorizontal(context);
    return _buildVertical(context);
  }

  Widget _buildHorizontal(BuildContext context) {
    final stack = widget.stack;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final radius = InterestStackContentList.radius;
    final username = stack.username?.trim();
    final hasUser = username != null && username.isNotEmpty;
    final linkable = hasUser && isLinkableUser(username);
    final entriesText = S.current.Social_Stack_Entries(stack.entries ?? 0);
    final metaStyle = theme.textTheme.bodySmall?.copyWith(
      fontSize: 11,
      fontWeight: FontWeight.w400,
      color: scheme.onSurfaceVariant,
    );

    return SizedBox(
      width: InterestStackPosterFan.defaultWidth,
      child: Material(
        borderRadius: radius,
        type: MaterialType.transparency,
        child: InkWell(
          onTap: () => gotoPage(
            context: context,
            newPage: InterestStackDetailScreen(stack: _stackWithCovers),
          ),
          borderRadius: radius,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              InterestStackPosterFan(
                images: _effectiveImages,
                placeholderLayers: _hydrating ? 3 : 1,
              ),
              const SizedBox(height: 10),
              Text(
                stack.title?.trim() ?? '',
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w400,
                  height: 1.25,
                ),
              ),
              const SizedBox(height: 5),
              Row(
                children: [
                  if (hasUser) ...[
                    Container(
                      width: 16,
                      height: 16,
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(5),
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        Icons.person_rounded,
                        size: 11,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(width: 5),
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
    final stack = widget.stack;
    final theme = Theme.of(context);
    final radius = InterestStackContentList.radius;
    final images = List<String>.from(_effectiveImages.reversed);
    final updatedAt = stack.updatedAt;
    final description = stack.description;
    final secondary = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 10),
      child: Material(
        borderRadius: radius,
        type: MaterialType.transparency,
        child: InkWell(
          onTap: () => gotoPage(context: context, newPage: InterestStackDetailScreen(stack: _stackWithCovers)),
          borderRadius: radius,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 112,
                height: 154,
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
/// posters are present), or [placeholderLayers] themed receding card backs while
/// covers are hydrating / absent.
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
  final int placeholderLayers;
  final double width;
  final double height;

  const InterestStackPosterFan({
    super.key,
    required this.images,
    this.placeholderLayers = 1,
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
    final shown = ordered.take(4).toList();
    final layerCount =
        shown.isEmpty ? placeholderLayers.clamp(1, 3) : shown.length;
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
    final isDark = scheme.brightness == Brightness.dark;
    // Frontmost card sits on the left (`index == 0`) with receding cards to the
    // right; cast a positive-X shadow so each front card visibly overlaps and
    // adds depth onto the next card behind it.
    final castsOntoNext = !isLast;
    final layerShadow = <BoxShadow>[
      if (castsOntoNext) ...[
        BoxShadow(
          color: Colors.black.withValues(alpha: isDark ? 0.42 : 0.22),
          blurRadius: 10,
          spreadRadius: -1,
          offset: const Offset(5, 2),
        ),
        BoxShadow(
          color: Colors.black.withValues(alpha: isDark ? 0.24 : 0.12),
          blurRadius: 4,
          offset: const Offset(2, 1),
        ),
      ] else
        BoxShadow(
          color: Colors.black.withValues(alpha: isDark ? 0.26 : 0.12),
          blurRadius: 6,
          offset: const Offset(2, 2),
        ),
    ];
    final Widget card = imageUrl != null
        ? DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: radius,
              boxShadow: layerShadow,
            ),
            child: DecoratedBox(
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
              boxShadow: layerShadow,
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
    final displayPreview =
        MalContentLinkifier.formatPlainTextForDisplay(widget.description);
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(text: displayPreview, style: style),
          maxLines: _collapsedLines,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout(maxWidth: constraints.maxWidth);
        final overflows = painter.didExceedMaxLines;
        painter.dispose();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AnimatedSize(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topLeft,
              child: LinkifiedUserText(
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

/// Decorative layered stack of posters: a rounded front cover with one stepped
/// receding layer peeking above the top edge. By default ([showBackImages] =
/// false) renders only the single front cover with a theme-adapted Mix-style
/// receding tab; set [showBackImages] = true on the stack detail page to
/// render up to 2 distinct cover images. Purely visual (non-interactive).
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
    const backCount = 1;
    const stepY = 6.0;
    const stepX = 7.0;
    const radius = BorderRadius.all(Radius.circular(10));
    final frontTop = backCount * stepY;
    final border = Border.all(
      color: scheme.surface,
      width: 1.5,
    );
    final isDark = scheme.brightness == Brightness.dark;
    final backLayerShadow = <BoxShadow>[
      BoxShadow(
        color: Colors.black.withValues(alpha: isDark ? 0.24 : 0.10),
        blurRadius: 5,
        offset: const Offset(0, 1),
      ),
    ];
    // Front cover sits below the peeking top tab; cast an upward-biased shadow
    // onto the receding card behind it plus a soft ambient drop shadow.
    final frontLayerShadow = <BoxShadow>[
      BoxShadow(
        color: Colors.black.withValues(alpha: isDark ? 0.40 : 0.20),
        blurRadius: 8,
        spreadRadius: -1,
        offset: const Offset(0, -3),
      ),
      BoxShadow(
        color: Colors.black.withValues(alpha: isDark ? 0.22 : 0.10),
        blurRadius: 5,
        offset: const Offset(0, 2),
      ),
    ];

    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        clipBehavior: Clip.none,
        children: [
          for (var depth = backCount; depth >= 1; depth--)
            Positioned(
              left: depth * stepX,
              right: depth * stepX,
              top: (backCount - depth) * stepY,
              bottom: depth * stepY,
              child: showBackImages && ordered.length > depth
                  ? DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: radius,
                        boxShadow: backLayerShadow,
                      ),
                      child: DecoratedBox(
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
                      ),
                    )
                  : DecoratedBox(
                      key: ValueKey('interest-stack-tab-$depth'),
                      decoration: BoxDecoration(
                        color: tabColorFor(scheme, depth: depth),
                        borderRadius: radius,
                        border: border,
                        boxShadow: backLayerShadow,
                      ),
                    ),
            ),
          Positioned(
            left: 0,
            right: 0,
            top: frontTop,
            bottom: 0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: radius,
                boxShadow: frontLayerShadow,
              ),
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
