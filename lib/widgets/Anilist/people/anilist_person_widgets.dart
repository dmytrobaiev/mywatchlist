import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_people_service.dart';
import 'package:mywatchlist/widgets/Anilist/cards/anilist_title_card.dart';
import 'package:mywatchlist/widgets/Anilist/people/anilist_people_ui.dart';
import 'package:mywatchlist/widgets/Anilist/social/anilist_html.dart';
import 'package:mywatchlist/widgets/Anilist/social/anilist_social_ui.dart' show anilistErrorText;
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/common/app_popup_menu.dart';
import 'package:mywatchlist/widgets/common/image_preview.dart';
import 'package:mywatchlist/widgets/loading/shimmercolor.dart';

// =============================================================================
// Paging
// =============================================================================

/// The pages of one list of a person page (appearances, voice roles, credits, titles).
/// [reload] starts again at page 1 with a new loader (a filter changed); an answer of an
/// older loader is dropped. [merge] joins a new page to the rows (grouping by title).
class AnilistPersonPager<T> extends ChangeNotifier {
  AnilistPersonPager(this._loader, {AnilistPeoplePage<T>? first, this.merge}) {
    if (first != null) {
      _items = merge?.call(<T>[], first.items) ?? first.items;
      _page = 1;
      _hasNext = first.hasNext;
    }
  }

  Future<AnilistPeoplePage<T>> Function(int page) _loader;
  final List<T> Function(List<T> existing, List<T> more)? merge;

  List<T> _items = const [];
  int _page = 0;
  bool _hasNext = true;
  bool _loading = false;
  Object? _error;
  int _generation = 0;
  bool _disposed = false;

  List<T> get items => _items;
  bool get hasNext => _hasNext;
  bool get loading => _loading;
  Object? get error => _error;

  /// Nothing more to load and nothing loaded.
  bool get isEmpty => _items.isEmpty && !_hasNext && !_loading && _error == null;

  /// The next page may be asked for now (the end of the list is near).
  bool get canLoadMore => _hasNext && !_loading && _error == null;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void reload(Future<AnilistPeoplePage<T>> Function(int page) loader) {
    _generation++;
    _loader = loader;
    _items = const [];
    _page = 0;
    _hasNext = true;
    _loading = false;
    _error = null;
    _notify();
    unawaited(loadMore());
  }

  /// Asks for the next page (again after an error).
  Future<void> loadMore() async {
    if (_loading || !_hasNext || _disposed) return;
    final generation = _generation;
    _loading = true;
    _error = null;
    _notify();
    try {
      final result = await _loader(_page + 1);
      if (_disposed || generation != _generation) return;
      _page++;
      _items = merge?.call(_items, result.items) ?? [..._items, ...result.items];
      _hasNext = result.hasNext && result.items.isNotEmpty;
    } catch (e) {
      if (_disposed || generation != _generation) return;
      _error = e;
    }
    _loading = false;
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// What a paged list shows after its rows: a spinner while the next page loads, Retry after a
/// failed one; the whole state (skeleton, error, "nothing found") when there is no row yet.
List<Widget> anilistPagerState(AnilistPersonPager<Object?> pager, {double rowHeight = 80}) {
  if (pager.items.isEmpty) {
    if (pager.error != null) {
      return [
        SliverToBoxAdapter(
          child: AnilistPersonMessage.error(error: pager.error!, onRetry: pager.loadMore),
        ),
      ];
    }
    if (pager.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: AnilistPersonMessage(icon: Icons.filter_alt_off_outlined, message: S.current.Alp_Nothing_Found),
        ),
      ];
    }
    return [SliverToBoxAdapter(child: AnilistRowsSkeleton(rowHeight: rowHeight))];
  }
  if (pager.error != null) {
    return [
      SliverToBoxAdapter(
        child: Center(
          child: TextButton.icon(
            onPressed: pager.loadMore,
            icon: const Icon(Icons.refresh, size: 18),
            label: Text(S.current.Alp_Retry),
          ),
        ),
      ),
    ];
  }
  if (pager.hasNext) {
    return const [
      SliverToBoxAdapter(
        child: SizedBox(height: 64, child: Center(child: CircularProgressIndicator())),
      ),
    ];
  }
  return const [];
}

// =============================================================================
// Page frame
// =============================================================================

/// The frame of the three AniList people pages (MAL's person page): a pinned app bar whose
/// title fades in once the name in the header scrolls under it, then [slivers]. [onNearEnd]
/// runs when the end of the content is close (the next page of the shown list).
class AnilistPersonFrame extends StatefulWidget {
  const AnilistPersonFrame({
    super.key,
    required this.title,
    required this.slivers,
    this.nameKey,
    this.actions = const [],
    this.onNearEnd,
  });

  final String title;
  final List<Widget> slivers;

  /// The key of the name in the header: the bar's title shows once it is hidden.
  final GlobalKey? nameKey;
  final List<Widget> actions;
  final VoidCallback? onNearEnd;

  @override
  State<AnilistPersonFrame> createState() => _AnilistPersonFrameState();
}

class _AnilistPersonFrameState extends State<AnilistPersonFrame> {
  final ScrollController _scroll = ScrollController();
  late final ValueNotifier<bool> _showTitle = ValueNotifier(widget.nameKey == null);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    _showTitle.dispose();
    super.dispose();
  }

  void _onScroll() {
    _checkEnd();
    final ctx = widget.nameKey?.currentContext;
    if (ctx == null) {
      if (_showTitle.value != (widget.nameKey == null)) _showTitle.value = widget.nameKey == null;
      return;
    }
    final box = ctx.findRenderObject() as RenderBox?;
    if (box == null || !box.attached || !box.hasSize) return;
    final bottom = box.localToGlobal(Offset(0, box.size.height)).dy;
    final show = bottom <= MediaQuery.paddingOf(context).top + kToolbarHeight;
    if (_showTitle.value != show) _showTitle.value = show;
  }

  void _checkEnd() {
    if (widget.onNearEnd == null || !_scroll.hasClients) return;
    final position = _scroll.position;
    if (position.maxScrollExtent - position.pixels < 600) widget.onNearEnd!();
  }

  @override
  Widget build(BuildContext context) {
    // A short list does not scroll: ask for the next page once it is laid out.
    if (widget.onNearEnd != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _checkEnd();
      });
    }
    return Scaffold(
      body: CustomScrollView(
        controller: _scroll,
        slivers: [
          SliverAppBar(
            pinned: true,
            title: ValueListenableBuilder<bool>(
              valueListenable: _showTitle,
              builder: (context, show, child) => AnimatedOpacity(
                opacity: show ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 180),
                child: child,
              ),
              child: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            actions: widget.actions,
          ),
          ...widget.slivers,
          const SliverPadding(padding: EdgeInsets.only(bottom: 32)),
        ],
      ),
    );
  }
}

/// The header: the round picture (tap to zoom), the name, [subtitles] and the favourites pill.
class AnilistPersonHeader extends StatelessWidget {
  const AnilistPersonHeader({
    super.key,
    required this.name,
    this.imageUrl,
    this.heroTag,
    this.nameKey,
    this.subtitles = const [],
    this.favourites,
    this.isFavourite = false,
    this.onFavourite,
  });

  final String name;

  /// No picture (a studio): the header is the name only.
  final String? imageUrl;
  final Object? heroTag;
  final GlobalKey? nameKey;
  final List<String> subtitles;
  final int? favourites;
  final bool isFavourite;

  /// Tapping the pill toggles the favourite too.
  final VoidCallback? onFavourite;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final url = imageUrl;
    return Column(
      children: [
        if (url != null)
          SizedBox(
            height: 220,
            child: Center(
              child: GestureDetector(
                onTap: () => zoomInImage(context, url, true, heroTag),
                child: Semantics(
                  image: true,
                  label: name,
                  child: Hero(
                    tag: heroTag ?? url,
                    child: ClipOval(
                      child: AppImage(
                        url: url,
                        width: 196,
                        height: 196,
                        fit: BoxFit.cover,
                        alignment: const Alignment(0, -0.6),
                        placeholderColor: scheme.surfaceContainerHighest,
                        errorWidget: (_) => const AnilistPersonPlaceholder(size: 196),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          )
        else
          const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Column(
            children: [
              Text(
                name,
                key: nameKey,
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
              for (final line in subtitles)
                if (line.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    line,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              if (favourites != null) ...[
                const SizedBox(height: 12),
                Material(
                  color: isFavourite ? scheme.errorContainer : scheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(10),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: onFavourite,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      child: Semantics(
                        label: S.current.Alp_Favourites_Count(favourites!),
                        excludeSemantics: true,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              isFavourite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                              size: 16,
                              color: isFavourite ? scheme.onErrorContainer : scheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              NumberFormat.decimalPattern().format(favourites),
                              style: theme.textTheme.labelLarge?.copyWith(
                                fontWeight: FontWeight.w600,
                                color: isFavourite ? scheme.onErrorContainer : null,
                              ),
                            ),
                          ],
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
    );
  }
}

/// MAL's About / Details switch under the header.
class AnilistPersonSwitch extends StatelessWidget {
  const AnilistPersonSwitch({super.key, required this.tab, required this.onChanged, this.labels});

  final int tab;
  final ValueChanged<int> onChanged;

  /// Defaults to About / Details.
  final List<String>? labels;

  @override
  Widget build(BuildContext context) {
    final names = labels ?? [S.current.Fch_About, S.current.Fch_Details];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: SegmentedButton<int>(
        showSelectedIcon: false,
        segments: [
          for (var i = 0; i < names.length; i++) ButtonSegment(value: i, label: Text(names[i])),
        ],
        selected: {tab},
        onSelectionChanged: (s) => onChanged(s.first),
      ),
    );
  }
}

/// Section title with an optional count and trailing buttons (the MAL person page's).
class AnilistSectionHeader extends StatelessWidget {
  const AnilistSectionHeader({
    super.key,
    required this.title,
    this.count,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(16, 20, 4, 4),
  });

  final String title;
  final int? count;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: padding,
      child: Row(
        children: [
          Expanded(
            child: Text.rich(
              TextSpan(
                text: title,
                children: [
                  if (count != null)
                    TextSpan(
                      text: '  ${NumberFormat.decimalPattern().format(count)}',
                      style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                ],
              ),
              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          if (trailing case final t?) t,
        ],
      ),
    );
  }
}

/// A chip of a filter row (the MAL full cast page's look).
class AnilistChoiceChip extends StatelessWidget {
  const AnilistChoiceChip({super.key, required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: FilterChip(
        selected: selected,
        label: Text(label),
        onSelected: (_) => onTap(),
        showCheckmark: false,
        selectedColor: scheme.primaryContainer,
        labelStyle: TextStyle(
          fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
          color: selected ? scheme.onPrimaryContainer : scheme.onSurface,
        ),
      ),
    );
  }
}

/// A horizontal row of chips.
class AnilistChipRow extends StatelessWidget {
  const AnilistChipRow({super.key, required this.children, this.padding = const EdgeInsets.fromLTRB(16, 4, 16, 0)});

  final List<Widget> children;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: padding,
        child: Row(children: children),
      );
}

/// The sort menu of a list.
class AnilistSortButton extends StatelessWidget {
  const AnilistSortButton({
    super.key,
    required this.sort,
    required this.onChanged,
    this.values = AnilistPeopleSort.values,
  });

  final AnilistPeopleSort sort;
  final ValueChanged<AnilistPeopleSort> onChanged;
  final List<AnilistPeopleSort> values;

  @override
  Widget build(BuildContext context) => AppPopupMenu<AnilistPeopleSort>(
        tooltip: S.current.Fch_Sort,
        icon: const Icon(Icons.sort),
        onSelected: onChanged,
        itemBuilder: (_) => [
          for (final s in values)
            AppMenuItem<AnilistPeopleSort>(value: s, label: anilistPeopleSortLabel(s), selected: s == sort),
        ],
      );
}

/// The list / grid switch of a list.
class AnilistViewButton extends StatelessWidget {
  const AnilistViewButton({super.key, required this.grid, required this.onChanged});

  final bool grid;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: grid ? S.current.Prefs_Display_List : S.current.Prefs_Display_Grid,
        icon: Icon(grid ? Icons.view_agenda_outlined : Icons.grid_view_rounded),
        onPressed: () => onChanged(!grid),
      );
}

// =============================================================================
// About
// =============================================================================

/// One fact of the About part: icon, label, value; a spoiler value shows after a tap.
class AnilistFactRow {
  const AnilistFactRow(this.icon, this.label, this.value, {this.spoiler = false});

  final IconData icon;
  final String label;
  final String value;
  final bool spoiler;
}

/// The facts of a person (Simkl's and MAL's icon rows).
class AnilistFacts extends StatelessWidget {
  const AnilistFacts({super.key, required this.rows});

  final List<AnilistFactRow> rows;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final row in rows)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(row.icon, size: 20, color: scheme.onSurfaceVariant),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(row.label, style: theme.textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant)),
                      const SizedBox(height: 2),
                      if (row.spoiler)
                        _SpoilerValue(row.value)
                      else
                        SelectableText(row.value, style: theme.textTheme.bodyMedium),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _SpoilerValue extends StatefulWidget {
  const _SpoilerValue(this.value);

  final String value;

  @override
  State<_SpoilerValue> createState() => _SpoilerValueState();
}

class _SpoilerValueState extends State<_SpoilerValue> {
  bool _shown = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_shown) return SelectableText(widget.value, style: theme.textTheme.bodyMedium);
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: ActionChip(
        visualDensity: VisualDensity.compact,
        avatar: const Icon(Icons.visibility_outlined, size: 16),
        label: Text(S.current.Show_Spoiler),
        onPressed: () => setState(() => _shown = true),
      ),
    );
  }
}

/// The names of a person: full, native, alternative, and the spoiler ones behind a tap.
class AnilistNames extends StatefulWidget {
  const AnilistNames({super.key, required this.names});

  final AnilistPersonNames names;

  @override
  State<AnilistNames> createState() => _AnilistNamesState();
}

class _AnilistNamesState extends State<AnilistNames> {
  bool _spoilers = false;

  @override
  Widget build(BuildContext context) {
    final names = widget.names;
    final alternative = [...names.alternative, if (_spoilers) ...names.spoiler];
    final rows = [
      if (names.full != null && names.full != names.display)
        AnilistFactRow(Icons.badge_outlined, S.current.Alpe_Full_Name, names.full!),
      if (names.native != null) AnilistFactRow(Icons.translate_rounded, S.current.Alpe_Native_Name, names.native!),
      if (alternative.isNotEmpty) AnilistFactRow(Icons.label_outline_rounded, S.current.Alp_Alt_Names, alternative.join(', ')),
    ];
    if (rows.isEmpty && names.spoiler.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnilistFacts(rows: rows),
        if (names.spoiler.isNotEmpty && !_spoilers)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: ActionChip(
                visualDensity: VisualDensity.compact,
                avatar: const Icon(Icons.visibility_outlined, size: 16),
                label: Text(S.current.Alp_Show_Spoiler_Names),
                onPressed: () => setState(() => _spoilers = true),
              ),
            ),
          ),
      ],
    );
  }
}

/// The description of a person under its title (AniList HTML, spoilers behind a tap); a
/// muted line when AniList has none.
class AnilistPersonDescription extends StatelessWidget {
  const AnilistPersonDescription({super.key, required this.html});

  final String? html;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final text = html;
    final style = theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant, height: 1.5);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(S.current.Alpe_Description, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        if (text == null || text.isEmpty)
          Text(S.current.Fch_No_About, style: style)
        else
          AnilistHtml(text, style: style),
      ],
    );
  }
}

/// The icon of a fact AniList writes in a description ("Height", "Affiliation"…).
IconData anilistFactIcon(String label) {
  final l = label.toLowerCase();
  if (l.contains('height') || l.contains('weight')) return Icons.straighten_rounded;
  if (l.contains('birth')) return Icons.cake_outlined;
  if (l.contains('age')) return Icons.hourglass_empty_rounded;
  if (l.contains('blood')) return Icons.bloodtype_outlined;
  if (l.contains('gender')) return Icons.wc_rounded;
  if (l.contains('affiliation') || l.contains('occupation') || l.contains('team')) return Icons.groups_outlined;
  if (l.contains('home') || l.contains('place') || l.contains('origin')) return Icons.place_outlined;
  return Icons.info_outline_rounded;
}

/// [facts] as rows, without the ones whose label is in [known] (already shown from AniList's
/// own fields).
List<AnilistFactRow> anilistDescriptionFactRows(List<AnilistFact> facts, {Set<String> known = const {}}) => [
      for (final f in facts)
        if (!known.contains(f.label.toLowerCase().replaceAll(' ', '')))
          AnilistFactRow(anilistFactIcon(f.label), f.label, f.value, spoiler: f.spoiler),
    ];

// =============================================================================
// Titles
// =============================================================================

/// "TV · 1998" of a title.
String anilistMediaMeta(AnilistPeopleMedia media) => [
      if (media.format != null) anilistFormatLabel(media.format!),
      if (media.year != null) '${media.year}',
    ].join(' · ');

/// A title without a cover.
class AnilistCoverPlaceholder extends StatelessWidget {
  const AnilistCoverPlaceholder({super.key, this.manga = false});

  final bool manga;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: Center(
        child: Icon(manga ? Icons.menu_book_outlined : Icons.movie_outlined, color: scheme.onSurfaceVariant),
      ),
    );
  }
}

/// A person without a picture.
class AnilistPersonPlaceholder extends StatelessWidget {
  const AnilistPersonPlaceholder({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: SizedBox.square(
        dimension: size,
        child: Icon(Icons.person_outline_rounded, size: size * 0.45, color: scheme.onSurfaceVariant),
      ),
    );
  }
}

/// The card of a title of a person page (grid cells): the shared AniList title card, with
/// its status / "+" corner, [subtitle] under the title (role, characters, year).
Widget anilistPeopleTitleCard({required AnilistPeopleMedia media, Key? key, String? subtitle, required VoidCallback onTap}) {
  final line = subtitle ?? anilistMediaMeta(media);
  return AnilistTitleCard.people(media, key: key, subtitle: line.isEmpty ? null : line, onTap: onTap);
}

/// The grid of poster cards (lazy).
Widget anilistPosterGrid<T>({
  required List<T> items,
  required Widget Function(BuildContext context, T item) itemBuilder,
}) =>
    SliverPadding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      sliver: SliverGrid.builder(
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 124, mainAxisExtent: 246, crossAxisSpacing: 4, mainAxisSpacing: 8),
        itemCount: items.length,
        itemBuilder: (context, i) => itemBuilder(context, items[i]),
      ),
    );

/// The list of cards (lazy).
Widget anilistCardList<T>({
  required List<T> items,
  required Widget Function(BuildContext context, T item) itemBuilder,
}) =>
    SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      sliver: SliverList.separated(
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (context, i) => itemBuilder(context, items[i]),
      ),
    );

/// A title as a list card (the MAL voice role card): cover with the status / "+" corner,
/// "YEAR · FORMAT" badge, title, [detail] (role), and [below] (the characters or voice actors).
class AnilistAppearanceTile extends StatelessWidget {
  const AnilistAppearanceTile({
    super.key,
    required this.media,
    required this.onTap,
    this.role,
    this.detail,
    this.below,
  });

  final AnilistPeopleMedia media;
  final VoidCallback onTap;

  /// The role pill above the title (Main, Supporting).
  final String? role;
  final String? detail;
  final Widget? below;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final meta = anilistMediaMeta(media);
    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 60,
                  height: 86,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      AppImage(
                        url: media.coverUrl,
                        width: 60,
                        height: 86,
                        fit: BoxFit.cover,
                        placeholderColor: scheme.surfaceContainerHighest,
                        errorWidget: (_) => AnilistCoverPlaceholder(manga: media.category == 'manga'),
                      ),
                      PositionedDirectional(
                        end: 0,
                        bottom: 0,
                        child: AnilistCardCorner(
                          title: AnilistCardTitle(
                            id: media.id,
                            category: media.category,
                            title: media.title,
                            coverUrl: media.coverUrl,
                            format: media.format,
                          ),
                          listStatus: media.listStatus,
                          size: 26,
                          radius: 5,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        if (role != null) _Pill(role!, strong: true),
                        if (meta.isNotEmpty) _Pill(meta.toUpperCase()),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      media.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    if (detail != null && detail!.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        detail!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                    if (below != null) ...[const SizedBox(height: 8), below!],
                  ],
                ),
              ),
              const SizedBox(width: 4),
              Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill(this.text, {this.strong = false});

  final String text;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: strong ? scheme.surfaceContainerHighest : scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        child: Text(
          text,
          style: theme.textTheme.labelSmall?.copyWith(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.5,
            color: strong ? scheme.onSurface : scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// A row of small round portraits with their name (the characters of a voice role, the voice
/// actors of an appearance).
class AnilistPeopleRow extends StatelessWidget {
  const AnilistPeopleRow({super.key, required this.people, required this.onTap, this.showLanguage = false});

  final List<AnilistPersonRef> people;
  final ValueChanged<AnilistPersonRef> onTap;
  final bool showLanguage;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Wrap(
      spacing: 10,
      runSpacing: 6,
      children: [
        for (final p in people)
          InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () => onTap(p),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 180),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ClipOval(
                    child: AppImage(
                      url: p.imageUrl,
                      width: 32,
                      height: 32,
                      fit: BoxFit.cover,
                      alignment: Alignment.topCenter,
                      placeholderColor: scheme.surfaceContainerHighest,
                      errorWidget: (_) => const AnilistPersonPlaceholder(size: 32),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelMedium),
                        if (showLanguage && p.language != null)
                          Text(
                            anilistLanguageLabel(p.language!),
                            maxLines: 1,
                            style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// A person as a round card (the MAL person page's horizontal rows): picture, name, [subtitle].
class AnilistPersonCard extends StatelessWidget {
  const AnilistPersonCard({super.key, required this.person, required this.onTap, this.subtitle});

  final AnilistPersonRef person;
  final VoidCallback onTap;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      button: true,
      label: person.name,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Column(
            children: [
              ClipOval(
                child: AppImage(
                  url: person.imageUrl,
                  width: 84,
                  height: 84,
                  fit: BoxFit.cover,
                  alignment: Alignment.topCenter,
                  placeholderColor: scheme.surfaceContainerHighest,
                  errorWidget: (_) => const AnilistPersonPlaceholder(size: 84),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                person.name,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium,
              ),
              if (subtitle != null && subtitle!.isNotEmpty)
                Text(
                  subtitle!,
                  maxLines: 1,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// States
// =============================================================================

/// An empty state ([onRetry] null) or an error with a Retry button.
class AnilistPersonMessage extends StatelessWidget {
  const AnilistPersonMessage({super.key, this.icon, required this.message, this.onRetry, this.height = 160});

  factory AnilistPersonMessage.error({Key? key, required Object error, required VoidCallback onRetry, double height = 160}) =>
      AnilistPersonMessage(
        key: key,
        icon: Icons.cloud_off_outlined,
        message: anilistErrorText(error),
        onRetry: onRetry,
        height: height,
      );

  final IconData? icon;
  final String message;
  final VoidCallback? onRetry;
  final double height;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final retry = onRetry;
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: height),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 36, color: retry != null ? scheme.error : scheme.onSurfaceVariant),
                const SizedBox(height: 10),
              ],
              Text(
                message,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
              ),
              if (retry != null) ...[
                const SizedBox(height: 10),
                FilledButton.tonalIcon(
                  onPressed: retry,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: Text(S.current.Alp_Retry),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Loading rows of a list.
class AnilistRowsSkeleton extends StatelessWidget {
  const AnilistRowsSkeleton({super.key, this.rowHeight = 80, this.count = 4});

  final double rowHeight;
  final int count;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurface;
    Widget box(double w, double h, double r) =>
        Container(width: w, height: h, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(r)));
    return ShimmerColor(
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Column(
          children: [
            for (var i = 0; i < count; i++)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    box(rowHeight * 0.7, rowHeight, 8),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [box(140, 14, 4), const SizedBox(height: 10), box(90, 12, 4)],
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

/// Loading look of a person page (the MAL person page's skeleton).
class AnilistPersonSkeleton extends StatelessWidget {
  const AnilistPersonSkeleton({super.key, this.picture = true});

  final bool picture;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurface;
    Widget bar(double w, double h) =>
        Container(width: w, height: h, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(6)));
    return ShimmerColor(
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (picture)
              SizedBox(
                height: 220,
                child: Center(
                  child: Container(
                    width: 196,
                    height: 196,
                    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                  ),
                ),
              )
            else
              const SizedBox(height: 16),
            const SizedBox(height: 4),
            Center(child: Column(children: [bar(190, 24), const SizedBox(height: 8), bar(110, 16)])),
            const SizedBox(height: 28),
            bar(double.infinity, 40),
            const SizedBox(height: 20),
            bar(double.infinity, 14),
            const SizedBox(height: 8),
            bar(double.infinity, 14),
            const SizedBox(height: 8),
            bar(220, 14),
          ],
        ),
      ),
    );
  }
}
