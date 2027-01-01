import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_people_service.dart';
import 'package:mywatchlist/utils/web_launcher.dart';
import 'package:mywatchlist/widgets/Kitsu/cards/kitsu_title_card.dart';
import 'package:mywatchlist/widgets/Kitsu/people/kitsu_people_ui.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/common/app_popup_menu.dart';
import 'package:mywatchlist/widgets/common/image_preview.dart';
import 'package:mywatchlist/widgets/loading/shimmercolor.dart';

// =============================================================================
// Paging
// =============================================================================

/// The rows of one long list of a people page (appearances, voice roles, credits): the first
/// page comes with the page, the next ones from [_loader] after the last cursor. [merge] joins
/// the nodes of a page to the rows (grouping by title).
class KitsuPeoplePager<T, N> extends ChangeNotifier {
  KitsuPeoplePager(this._loader, {required KitsuPeopleChunk<N> first, required this.merge}) {
    _items = merge(<T>[], first.items);
    _hasNext = first.hasNext;
    _cursor = first.endCursor;
  }

  final Future<KitsuPeopleChunk<N>> Function(String cursor) _loader;
  final List<T> Function(List<T> existing, List<N> more) merge;

  List<T> _items = const [];
  String? _cursor;
  bool _hasNext = false;
  bool _loading = false;
  Object? _error;
  bool _disposed = false;

  List<T> get items => _items;
  bool get hasNext => _hasNext;
  bool get loading => _loading;
  Object? get error => _error;

  /// The next page may be asked for now (the end of the list is near).
  bool get canLoadMore => _hasNext && !_loading && _error == null;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Asks for the next page (again after an error).
  Future<void> loadMore() async {
    final cursor = _cursor;
    if (_loading || !_hasNext || _disposed || cursor == null) return;
    _loading = true;
    _error = null;
    _notify();
    try {
      final chunk = await _loader(cursor);
      if (_disposed) return;
      _items = merge(_items, chunk.items);
      _cursor = chunk.endCursor;
      _hasNext = chunk.hasNext && chunk.items.isNotEmpty;
    } catch (e) {
      if (_disposed) return;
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

/// What a list shows after its rows: a spinner while the next page loads, Retry after a
/// failed one; "nothing found" when the filters leave no row.
List<Widget> kitsuPagerState({required bool empty, KitsuPeoplePager<Object?, Object?>? pager}) {
  if (pager != null && pager.error != null) {
    return [
      SliverToBoxAdapter(
        child: Center(
          child: TextButton.icon(
            onPressed: pager.loadMore,
            icon: const Icon(Icons.refresh, size: 18),
            label: Text(S.current.Kpe_Retry),
          ),
        ),
      ),
    ];
  }
  if (pager != null && pager.hasNext) {
    return const [
      SliverToBoxAdapter(
        child: SizedBox(height: 64, child: Center(child: CircularProgressIndicator())),
      ),
    ];
  }
  if (empty) {
    return [
      SliverToBoxAdapter(
        child: KitsuPersonMessage(icon: Icons.filter_alt_off_outlined, message: S.current.Kpe_Nothing_Found),
      ),
    ];
  }
  return const [];
}

// =============================================================================
// Page frame
// =============================================================================

/// The frame of the three Kitsu people pages (MyAnimeList's person page): a pinned app bar whose
/// title fades in once the name in the header scrolls under it, then [slivers]. [onNearEnd]
/// runs when the end of the content is close (the next page of the shown list).
class KitsuPersonFrame extends StatefulWidget {
  const KitsuPersonFrame({
    super.key,
    required this.title,
    required this.slivers,
    this.nameKey,
    this.actions = const [],
    this.onNearEnd,
    this.onRefresh,
  });

  final String title;
  final List<Widget> slivers;

  /// The key of the name in the header: the bar's title shows once it is hidden.
  final GlobalKey? nameKey;
  final List<Widget> actions;
  final VoidCallback? onNearEnd;

  /// Pull to refresh (reads Kitsu again, past the cache).
  final Future<void> Function()? onRefresh;

  @override
  State<KitsuPersonFrame> createState() => _KitsuPersonFrameState();
}

class _KitsuPersonFrameState extends State<KitsuPersonFrame> {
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
    final scroll = CustomScrollView(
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
    );
    final refresh = widget.onRefresh;
    return Scaffold(
      body: refresh == null ? scroll : RefreshIndicator(onRefresh: refresh, child: scroll),
    );
  }
}

/// The header: the round picture (tap to zoom), the name and [subtitles] (Kitsu counts no
/// favourites of a character or a person: the heart of the app bar toggles it).
class KitsuPersonHeader extends StatelessWidget {
  const KitsuPersonHeader({
    super.key,
    required this.name,
    this.imageUrl,
    this.heroTag,
    this.nameKey,
    this.subtitles = const [],
  });

  final String name;

  /// No picture (a studio): the header is the name only.
  final String? imageUrl;
  final Object? heroTag;
  final GlobalKey? nameKey;
  final List<String> subtitles;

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
                        errorWidget: (_) => const KitsuPersonPlaceholder(size: 196),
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
            ],
          ),
        ),
      ],
    );
  }
}

/// MyAnimeList's About / Details switch under the header.
class KitsuPersonSwitch extends StatelessWidget {
  const KitsuPersonSwitch({super.key, required this.tab, required this.onChanged, this.labels});

  final int tab;
  final ValueChanged<int> onChanged;

  /// Defaults to About / Details.
  final List<String>? labels;

  @override
  Widget build(BuildContext context) {
    final names = labels ?? [S.current.Kpe_About, S.current.Kpe_Details];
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

/// Section title with an optional count and trailing buttons (MyAnimeList's person page).
class KitsuSectionHeader extends StatelessWidget {
  const KitsuSectionHeader({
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

/// A chip of a filter row (MyAnimeList's full cast page look).
class KitsuChoiceChip extends StatelessWidget {
  const KitsuChoiceChip({super.key, required this.label, required this.selected, required this.onTap});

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
class KitsuChipRow extends StatelessWidget {
  const KitsuChipRow({super.key, required this.children, this.padding = const EdgeInsets.fromLTRB(16, 4, 16, 0)});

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
class KitsuSortButton extends StatelessWidget {
  const KitsuSortButton({
    super.key,
    required this.sort,
    required this.onChanged,
    this.values = KitsuPeopleSort.values,
  });

  final KitsuPeopleSort sort;
  final ValueChanged<KitsuPeopleSort> onChanged;
  final List<KitsuPeopleSort> values;

  @override
  Widget build(BuildContext context) => AppPopupMenu<KitsuPeopleSort>(
        tooltip: S.current.Kpe_Sort,
        icon: const Icon(Icons.sort),
        onSelected: onChanged,
        itemBuilder: (_) => [
          for (final s in values)
            AppMenuItem<KitsuPeopleSort>(value: s, label: kitsuPeopleSortLabel(s), selected: s == sort),
        ],
      );
}

/// The list / grid switch of a list.
class KitsuViewButton extends StatelessWidget {
  const KitsuViewButton({super.key, required this.grid, required this.onChanged});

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
class KitsuFactRow {
  const KitsuFactRow(this.icon, this.label, this.value, {this.spoiler = false});

  final IconData icon;
  final String label;
  final String value;
  final bool spoiler;
}

/// The facts of a person (MyAnimeList's icon rows).
class KitsuFacts extends StatelessWidget {
  const KitsuFacts({super.key, required this.rows});

  final List<KitsuFactRow> rows;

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

/// The names of a character or a person: the original and romanized forms, the name in each
/// language Kitsu has, the other names.
class KitsuNames extends StatelessWidget {
  const KitsuNames({super.key, required this.names});

  final KitsuPeopleNames names;

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    final rows = [
      if (names.original != null) KitsuFactRow(Icons.translate_rounded, s.Kpe_Native_Name, names.original!),
      if (names.romanized != null) KitsuFactRow(Icons.abc_rounded, s.Kpe_Romanized_Name, names.romanized!),
      for (final e in names.localized.entries)
        KitsuFactRow(Icons.language_rounded, s.Kpe_Name_In(kitsuLocaleLabel(e.key)), e.value),
      if (names.alternatives.isNotEmpty)
        KitsuFactRow(Icons.label_outline_rounded, s.Kpe_Alt_Names, names.alternatives.join(', ')),
    ];
    return rows.isEmpty ? const SizedBox.shrink() : KitsuFacts(rows: rows);
  }
}

/// Kitsu's description as HTML: a plain text keeps its line breaks, `<span class="spoiler">`
/// stays hidden until tapped.
String kitsuDescriptionHtml(String text) {
  final t = text.trim();
  if (RegExp(r'<(p|br|span|div|b|i|em|strong|a|ul|ol|li)\b', caseSensitive: false).hasMatch(t)) return t;
  return t.replaceAll(RegExp(r'\r?\n'), '<br>');
}

/// The description of a character or a person under its title; a muted line when Kitsu has none.
class KitsuPersonDescription extends StatelessWidget {
  const KitsuPersonDescription({super.key, required this.text});

  final String? text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final text = this.text;
    final style = theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant, height: 1.5);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(S.current.Kpe_Description, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        if (text == null || text.trim().isEmpty)
          Text(S.current.Kpe_No_About, style: style)
        else
          KitsuDescriptionHtml(html: kitsuDescriptionHtml(text), style: style),
      ],
    );
  }
}

/// [html] with Kitsu's spoilers behind a tap.
class KitsuDescriptionHtml extends StatelessWidget {
  const KitsuDescriptionHtml({super.key, required this.html, this.style});

  final String html;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => HtmlWidget(
        html,
        textStyle: style,
        onTapUrl: (url) {
          openLink(context, url);
          return true;
        },
        customWidgetBuilder: (element) {
          if (!element.classes.contains('spoiler')) return null;
          return InlineCustomWidget(
            child: _SpoilerHtml(child: KitsuDescriptionHtml(html: element.innerHtml, style: style)),
          );
        },
      );
}

class _SpoilerHtml extends StatefulWidget {
  const _SpoilerHtml({required this.child});

  final Widget child;

  @override
  State<_SpoilerHtml> createState() => _SpoilerHtmlState();
}

class _SpoilerHtmlState extends State<_SpoilerHtml> {
  bool _shown = false;

  @override
  Widget build(BuildContext context) {
    if (_shown) return widget.child;
    return ActionChip(
      visualDensity: VisualDensity.compact,
      avatar: const Icon(Icons.visibility_outlined, size: 16),
      label: Text(S.current.Show_Spoiler),
      onPressed: () => setState(() => _shown = true),
    );
  }
}

// =============================================================================
// Titles
// =============================================================================

/// The [KitsuCardTitle] of a title of a people page (the status / "+" corner and the edit sheet).
KitsuCardTitle kitsuPeopleCardTitle(KitsuPeopleMedia media) => KitsuCardTitle(
      id: media.intId,
      category: media.category,
      title: media.title,
      posterUrl: media.posterUrl,
      subtype: media.subtype,
      total: media.total,
    );

/// The card of a title of a people page (grid cells): the shared Kitsu title card, with its
/// status / "+" corner, [subtitle] under the title (role, characters, year).
Widget kitsuPeopleTitleCard({required KitsuPeopleMedia media, Key? key, String? subtitle, required VoidCallback onTap}) {
  final line = subtitle ?? kitsuPeopleMediaMeta(media);
  return KitsuTitleCard(
    key: key,
    title: kitsuPeopleCardTitle(media),
    score: media.score,
    popularity: media.members,
    subtitle: line.isEmpty ? null : line,
    layout: KitsuTitleCardLayout.comfortable,
    onTap: onTap,
  );
}

/// A title without a cover.
class KitsuCoverPlaceholder extends StatelessWidget {
  const KitsuCoverPlaceholder({super.key, this.manga = false});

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
class KitsuPersonPlaceholder extends StatelessWidget {
  const KitsuPersonPlaceholder({super.key, required this.size});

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

/// The grid of poster cards (lazy).
Widget kitsuPosterGrid<T>({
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
Widget kitsuCardList<T>({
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

/// A title as a list card (MyAnimeList's voice role card): cover with the status / "+" corner,
/// "YEAR · FORMAT" badge, title, [detail] (role), and [below] (the characters or voice actors).
class KitsuAppearanceTile extends StatelessWidget {
  const KitsuAppearanceTile({
    super.key,
    required this.media,
    required this.onTap,
    this.role,
    this.detail,
    this.below,
  });

  final KitsuPeopleMedia media;
  final VoidCallback onTap;

  /// The role pill above the title (Main, Supporting).
  final String? role;
  final String? detail;
  final Widget? below;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final meta = kitsuPeopleMediaMeta(media);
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
                        url: media.posterUrl,
                        width: 60,
                        height: 86,
                        fit: BoxFit.cover,
                        placeholderColor: scheme.surfaceContainerHighest,
                        errorWidget: (_) => KitsuCoverPlaceholder(manga: !media.isAnime),
                      ),
                      PositionedDirectional(
                        end: 0,
                        bottom: 0,
                        child: KitsuCardCorner(
                          title: kitsuPeopleCardTitle(media),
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
class KitsuPeopleRow extends StatelessWidget {
  const KitsuPeopleRow({super.key, required this.people, required this.onTap, this.showLanguage = false});

  final List<KitsuPeopleRef> people;
  final ValueChanged<KitsuPeopleRef> onTap;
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
                      errorWidget: (_) => const KitsuPersonPlaceholder(size: 32),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelMedium),
                        if (showLanguage && p.locale != null)
                          Text(
                            kitsuLocaleLabel(p.locale!),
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

/// A person as a round card (MyAnimeList's person page rows): picture, name, [subtitle].
class KitsuPersonCard extends StatelessWidget {
  const KitsuPersonCard({super.key, required this.person, required this.onTap, this.subtitle});

  final KitsuPeopleRef person;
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
                  errorWidget: (_) => const KitsuPersonPlaceholder(size: 84),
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
class KitsuPersonMessage extends StatelessWidget {
  const KitsuPersonMessage({super.key, this.icon, required this.message, this.onRetry, this.height = 160});

  factory KitsuPersonMessage.error({Key? key, required Object error, required VoidCallback onRetry, double height = 160}) =>
      KitsuPersonMessage(
        key: key,
        icon: Icons.cloud_off_outlined,
        message: kitsuPeopleErrorText(error),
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
                  label: Text(S.current.Kpe_Retry),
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
class KitsuRowsSkeleton extends StatelessWidget {
  const KitsuRowsSkeleton({super.key, this.rowHeight = 80, this.count = 4});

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

/// Loading look of a person page (MyAnimeList's person page skeleton).
class KitsuPersonSkeleton extends StatelessWidget {
  const KitsuPersonSkeleton({super.key, this.picture = true});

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
