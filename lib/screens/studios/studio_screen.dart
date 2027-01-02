import 'dart:async';
import 'dart:ui' as ui show ImageByteFormat;

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/material.dart';
import 'package:mywatchlist/widgets/common/app_popup_menu.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle, Uint8List;
import 'package:mywatchlist/constants/constants.dart' show DisplaySubType, DisplayType, gotoPage;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/search/general_search_screen.dart';
import 'package:mywatchlist/screens/search/search_tiles.dart' show openMedia;
import 'package:mywatchlist/screens/seasonal/seasonal_data.dart' show entryFromAnime;
import 'package:mywatchlist/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/services/api/MAL/scrapper/studio_page.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/utils/web_launcher.dart';
import 'package:mywatchlist/widgets/MAL/home/animegridcard.dart'
    show quickAddToDefaultList, showContentEditSheet;
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/common/image_preview.dart';
import 'package:mywatchlist/screens/studios/studio_filters.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/widgets/common/list_sort_filter.dart';
import 'package:mywatchlist/widgets/user/list/cards/entry_cards.dart';
import 'package:mywatchlist/widgets/user/list/cards/entry_parts.dart';
import 'package:mywatchlist/widgets/user/list/user_list_tab.dart'
    show listGridDelegate, listGridPadding;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mywatchlist/widgets/user/list/list_query.dart';

/// The page of one studio (MyAnimeList's producer page): its logo in big over a blurred copy,
/// its facts, its description and its links, then every anime of the studio under a bar that
/// stays pinned once scrolled to (kind tabs and sort). The anime cards show the user's own
/// list status. [name] and [logo] draw the header before the page answers.
class StudioScreen extends StatefulWidget {
  const StudioScreen(
      {super.key, required this.id, required this.name, this.logo});

  final int id;
  final String name;
  final String? logo;

  @override
  State<StudioScreen> createState() => _StudioScreenState();
}

/// The letter drawn in place of a missing logo. A deep link without a slug gives an
/// empty name until the page answers.
String studioInitial(String name) =>
    name.isEmpty ? '?' : name.characters.first.toUpperCase();

/// How the studio's anime are laid out.
enum StudioAnimeDisplay { grid3, grid2, list }

/// Computes the average relative luminance (0..1) of the top [topFraction]
/// region of RGBA pixels (`width` x `height`), composited over [backdrop].
@visibleForTesting
double studioTopLuminance(
  Uint8List rgba,
  int width,
  int height, {
  double topFraction = 0.28,
  Color backdrop = Colors.white,
}) {
  if (width <= 0 || height <= 0 || rgba.length < width * height * 4) {
    return backdrop.computeLuminance();
  }
  final rows = (height * topFraction).ceil().clamp(1, height);
  final stepX = width > 64 ? width ~/ 64 : 1;
  final stepY = rows > 24 ? rows ~/ 24 : 1;
  final bgR = backdrop.r * 255.0;
  final bgG = backdrop.g * 255.0;
  final bgB = backdrop.b * 255.0;
  var sum = 0.0;
  var count = 0;
  for (var y = 0; y < rows; y += stepY) {
    for (var x = 0; x < width; x += stepX) {
      final i = (y * width + x) * 4;
      final a = rgba[i + 3] / 255.0;
      final r = rgba[i] * a + bgR * (1 - a);
      final g = rgba[i + 1] * a + bgG * (1 - a);
      final b = rgba[i + 2] * a + bgB * (1 - a);
      sum += Color.fromARGB(255, r.round(), g.round(), b.round()).computeLuminance();
      count++;
    }
  }
  return count == 0 ? backdrop.computeLuminance() : sum / count;
}

class _StudioScreenState extends State<StudioScreen> {
  late Future<StudioPage> _page = StudioPages.of(widget.id);
  StudioAnimeType? _type;
  ListViewSettings _settings = StudioFilters.initial;
  bool _aboutOpen = false;
  StudioAnimeDisplay _display = StudioAnimeDisplay.grid3;
  bool _collapsed = false;
  bool _lightHeaderBg = true;
  String? _sampledLogoUrl;
  ImageStream? _logoStream;
  ImageStreamListener? _logoListener;

  static const String _displayKey = 'studio_anime_display_v1';

  @override
  void initState() {
    super.initState();
    _loadDisplay();
  }

  @override
  void dispose() {
    _detachLogoStream();
    super.dispose();
  }

  void _detachLogoStream() {
    if (_logoStream != null && _logoListener != null) {
      _logoStream!.removeListener(_logoListener!);
    }
    _logoStream = null;
    _logoListener = null;
  }

  void _scheduleSampleLogo(String? url) {
    if (url == null || url.isEmpty) {
      if (_sampledLogoUrl != null) {
        _sampledLogoUrl = null;
        _detachLogoStream();
        if (!_lightHeaderBg) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && !_lightHeaderBg) setState(() => _lightHeaderBg = true);
          });
        }
      }
      return;
    }
    if (url == _sampledLogoUrl) return;
    _sampledLogoUrl = url;
    _detachLogoStream();
    final provider = AppImage.provider(
      url,
      logicalWidth: 120,
      logicalHeight: 120,
      devicePixelRatio: 1,
    );
    final stream = provider.resolve(ImageConfiguration.empty);
    final listener = ImageStreamListener(
      (info, _) async {
        try {
          final data = await info.image.toByteData(format: ui.ImageByteFormat.rawRgba);
          if (data == null || !mounted || _sampledLogoUrl != url) return;
          final lum = studioTopLuminance(
            data.buffer.asUint8List(),
            info.image.width,
            info.image.height,
          );
          final isLight = lum >= 0.5;
          if (isLight != _lightHeaderBg) {
            setState(() => _lightHeaderBg = isLight);
          }
        } catch (_) {}
      },
      onError: (_, __) {},
    );
    _logoStream = stream;
    _logoListener = listener;
    stream.addListener(listener);
  }

  Future<void> _loadDisplay() async {
    try {
      final saved =
          (await SharedPreferences.getInstance()).getString(_displayKey);
      final display =
          StudioAnimeDisplay.values.where((d) => d.name == saved).firstOrNull;
      if (display != null && mounted) setState(() => _display = display);
    } catch (_) {}
  }

  Future<void> _setDisplay(StudioAnimeDisplay display) async {
    setState(() => _display = display);
    try {
      await (await SharedPreferences.getInstance())
          .setString(_displayKey, display.name);
    } catch (_) {}
  }

  /// The logo takes the screen's width (a square), at most 55 % of its height.
  double _headerHeight(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return size.width < size.height * 0.55 ? size.width : size.height * 0.55;
  }

  bool _onScroll(ScrollNotification n) {
    if (n.depth != 0) return false;
    final collapsed =
        n.metrics.pixels > _headerHeight(context) - kToolbarHeight * 2;
    if (collapsed != _collapsed) setState(() => _collapsed = collapsed);
    return false;
  }

  void _retry() => setState(() => _page = StudioPages.of(widget.id));

  void _openInSearch() => gotoPage(
        context: context,
        newPage: GeneralSearchScreen.byStudio(id: widget.id, name: widget.name),
      );

  /// The user's list status of an anime (null = not on the list), or null while the list is
  /// unknown: the My list filter then stays hidden.
  String? Function(int id)? get _statusOf => ListStatusCache.instance.isLoaded
      ? (id) => ListStatusCache.instance.statusOf(id)
      : null;

  List<StudioAnime> _visible(List<StudioAnime> all) => StudioFilters.apply(
        [for (final a in all) if (_type == null || a.type == _type) a],
        _settings,
        statusOf: _statusOf,
      );

  Future<void> _openSheet(List<StudioAnime> anime) async {
    final picked = await showListSortFilterSheet(
      context,
      settings: _settings,
      options: ListSortFilterOptions(
        sorts: StudioFilters.sorts,
        facets: StudioFilters.facets(anime, statusOf: _statusOf),
        displayTypes: const [],
        matchCount: (f) => StudioFilters.apply(
          [for (final a in anime) if (_type == null || a.type == _type) a],
          _settings.copyWith(filter: f),
          statusOf: _statusOf,
        ).length,
      ),
    );
    if (picked != null && mounted) setState(() => _settings = picked);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: FutureBuilder<StudioPage>(
        future: _page,
        builder: (context, snapshot) {
          final page = snapshot.data;
          final logo = page?.logo ?? widget.logo;
          _scheduleSampleLogo(logo);
          final expandedIconColor = _lightHeaderBg ? Colors.black87 : Colors.white;
          return NotificationListener<ScrollNotification>(
            onNotification: _onScroll,
            child: CustomScrollView(
              slivers: [
                SliverAppBar(
                  pinned: true,
                  expandedHeight: _headerHeight(context),
                  systemOverlayStyle: _collapsed
                      ? null
                      : (_lightHeaderBg
                          ? SystemUiOverlayStyle.dark
                          : SystemUiOverlayStyle.light),
                  iconTheme: _collapsed ? null : IconThemeData(color: expandedIconColor),
                  actionsIconTheme: _collapsed ? null : IconThemeData(color: expandedIconColor),
                  // The name shows once the logo has scrolled away.
                  title: AnimatedOpacity(
                    opacity: _collapsed ? 1 : 0,
                    duration: const Duration(milliseconds: 180),
                    child: Text(page?.name ?? widget.name),
                  ),
                  actions: [
                    IconButton(
                      tooltip: S.current.Stp_In_Search,
                      icon: const Icon(Icons.manage_search_rounded),
                      onPressed: _openInSearch,
                    ),
                  ],
                  flexibleSpace: FlexibleSpaceBar(
                    collapseMode: CollapseMode.pin,
                    background:
                        _Header(name: page?.name ?? widget.name, logo: logo),
                  ),
                ),
                if (snapshot.hasError)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: _Failed(onRetry: _retry),
                  )
                else if (page == null)
                  const SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(child: CircularProgressIndicator()),
                  )
                else ...[
                  SliverToBoxAdapter(child: _details(context, page)),
                  SliverPersistentHeader(
                    pinned: true,
                    delegate: _AnimeBar(
                      // The titles kept by the kind and the filters.
                      count: _visible(page.anime).length,
                      types: {for (final a in page.anime) a.type},
                      selected: _type,
                      sortLabel: StudioFilters.sorts
                          .firstWhere((o) => o.key == _settings.sortKey,
                              orElse: () => StudioFilters.sorts.first)
                          .label,
                      filterCount: activeListFilter(_settings.filter).activeCount,
                      display: _display,
                      onType: (t) => setState(() => _type = t),
                      onSortFilter: () => _openSheet(page.anime),
                      onDisplay: _setDisplay,
                    ),
                  ),
                  _display == StudioAnimeDisplay.list
                      ? _list(context, _visible(page.anime))
                      : _grid(context, _visible(page.anime),
                          columns:
                              _display == StudioAnimeDisplay.grid2 ? 2 : 3),
                  const SliverToBoxAdapter(child: SizedBox(height: 32)),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _details(BuildContext context, StudioPage page) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    String label(String mal) => switch (mal) {
          'Synonyms' => s.Stp_Fact_Synonyms,
          'Japanese' => s.Stp_Fact_Japanese,
          'Established' => s.Stp_Fact_Established,
          'Member Favorites' => s.Stp_Fact_Favorites,
          _ => mal,
        };
    final about = page.about;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (page.facts.isNotEmpty)
            Wrap(
              spacing: 24,
              runSpacing: 10,
              children: [
                for (final fact in page.facts)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(label(fact.label),
                          style: theme.textTheme.labelSmall
                              ?.copyWith(color: scheme.onSurfaceVariant)),
                      Text(fact.value, style: theme.textTheme.titleSmall),
                    ],
                  ),
              ],
            ),
          if (about != null && about.isNotEmpty) ...[
            const SizedBox(height: 16),
            LayoutBuilder(
              builder: (context, constraints) {
                final textStyle = theme.textTheme.bodyMedium;
                final painter = TextPainter(
                  text: TextSpan(text: about, style: textStyle),
                  maxLines: 5,
                  textDirection: Directionality.of(context),
                )..layout(maxWidth: constraints.maxWidth);
                final overflows = painter.didExceedMaxLines;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AnimatedSize(
                      duration: const Duration(milliseconds: 220),
                      curve: const Cubic(0.23, 1, 0.32, 1),
                      alignment: Alignment.topCenter,
                      child: Text(
                        about,
                        maxLines: _aboutOpen ? null : 5,
                        overflow: _aboutOpen
                            ? TextOverflow.visible
                            : TextOverflow.ellipsis,
                        style: textStyle,
                      ),
                    ),
                    if (overflows || _aboutOpen)
                      TextButton(
                        onPressed: () =>
                            setState(() => _aboutOpen = !_aboutOpen),
                        child: Text(
                            _aboutOpen ? s.Stp_Show_Less : s.Stp_Show_More),
                      ),
                  ],
                );
              },
            ),
          ],
          if (page.links.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(s.Stp_Links, style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            _StudioLinks(links: page.links),
          ],
        ],
      ),
    );
  }

  Anime _node(StudioAnime a) => Anime(
        id: a.id,
        title: a.title,
        imageUrl: a.imageUrl ?? '',
        score: a.score ?? 0,
        members: a.members,
        mediaType: switch (a.type) {
          StudioAnimeType.tv => 'tv',
          StudioAnimeType.ona => 'ona',
          StudioAnimeType.ova => 'ova',
          StudioAnimeType.movie => 'movie',
          StudioAnimeType.other => null,
        },
      );

  Widget _entryCard(
    BuildContext context,
    StudioAnime a, {
    required bool grid,
    required DisplaySubType subType,
  }) {
    final node = _node(a);
    final actions = EntryActions(
      onOpen: (_) => openMedia(context, node, 'anime'),
      onEdit: (_) => showContentEditSheet(context, 'anime', node),
      onQuickAdd: (_) => unawaited(quickAddToDefaultList(context, 'anime', node)),
      onStep: null,
      canStep: (_) => false,
      busy: _studioNoBusy,
    );
    final style = EntryCardStyle.fromPreferences(
      Preferences.general,
      showStatus: true,
      showDashWhenNoScore: true,
    );
    return ValueListenableBuilder<CachedListStatus?>(
      key: ValueKey('studio:${a.id}'),
      valueListenable: ListStatusCache.instance.watch(a.id, category: 'anime'),
      builder: (context, _, __) {
        final entry = entryFromAnime(node, category: 'anime');
        final now = DateTime.now();
        return grid
            ? EntryGridCard(
                entry: entry,
                subType: subType,
                actions: actions,
                style: style,
                now: now,
              )
            : EntryListTile(
                entry: entry,
                subType: subType,
                actions: actions,
                style: style,
                now: now,
                locale: Localizations.localeOf(context).toString(),
              );
      },
    );
  }

  Widget _list(BuildContext context, List<StudioAnime> anime) {
    if (anime.isEmpty) return _empty();
    return SliverFixedExtentList.builder(
      itemExtent: listRowExtent(DisplaySubType.comfortable),
      itemCount: anime.length,
      itemBuilder: (context, i) => _entryCard(
        context,
        anime[i],
        grid: false,
        subType: DisplaySubType.comfortable,
      ),
    );
  }

  Widget _empty() => SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Center(child: Text(S.current.Stp_Empty)),
        ),
      );

  Widget _grid(BuildContext context, List<StudioAnime> anime,
      {required int columns}) {
    if (anime.isEmpty) return _empty();
    final display = ListDisplay(
      type: DisplayType.grid,
      subType: DisplaySubType.comfortable,
      gridColumns: columns,
    );
    return SliverPadding(
      padding: listGridPadding(DisplaySubType.comfortable),
      sliver: SliverGrid.builder(
        gridDelegate: listGridDelegate(
          display,
          textScaler: MediaQuery.textScalerOf(context),
        ),
        itemCount: anime.length,
        itemBuilder: (context, i) => _entryCard(
          context,
          anime[i],
          grid: true,
          subType: DisplaySubType.comfortable,
        ),
      ),
    );
  }
}

final ValueNotifier<Set<int>> _studioNoBusy = ValueNotifier(const {});

/// The logo across the full header (edge-to-edge so dark logos don't get a white
/// border behind light toolbar icons). A tap opens the logo in full-screen preview.
class _Header extends StatelessWidget {
  const _Header({required this.name, this.logo});

  final String name;
  final String? logo;

  @override
  Widget build(BuildContext context) {
    final url = logo;
    final top = MediaQuery.paddingOf(context).top + kToolbarHeight;
    return PreviewableImageHero(
      url: url,
      showButtons: false,
      placeholderFit: BoxFit.cover,
      builder: (context, heroTag, openPreview) => GestureDetector(
        onTap: openPreview,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const ColoredBox(color: Colors.white),
            if (url == null)
              Padding(
                padding: EdgeInsets.fromLTRB(16, top * 0.6, 16, 16),
                child: Center(
                  child: Text(
                    studioInitial(name),
                    style: const TextStyle(fontSize: 96, color: Colors.black38),
                  ),
                ),
              )
            else
              Hero(
                tag: heroTag,
                child: Semantics(
                  image: true,
                  label: name,
                  child: AppImage(url: url, fit: BoxFit.cover),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The studio's links as the anime page draws its media links: a row of round buttons, the
/// name in the tooltip.
class _StudioLinks extends StatelessWidget {
  const _StudioLinks({required this.links});

  final List<StudioLink> links;

  static IconData _icon(String url) {
    final host = Uri.tryParse(url)?.host ?? '';
    if (host.contains('youtube')) return Icons.smart_display_rounded;
    if (host.contains('twitter') || host.contains('x.com'))
      return Icons.alternate_email_rounded;
    if (host.contains('facebook')) return Icons.facebook_rounded;
    if (host.contains('instagram')) return Icons.camera_alt_outlined;
    if (host.contains('tiktok')) return Icons.music_note_rounded;
    return Icons.language_rounded;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: 48,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: links.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (context, i) {
          final link = links[i];
          return Tooltip(
            message: link.label,
            child: Semantics(
              button: true,
              label: link.label,
              excludeSemantics: true,
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => openLink(context, link.url),
                child: CircleAvatar(
                  radius: 22,
                  backgroundColor: scheme.surfaceContainerHigh,
                  child: Icon(_icon(link.url), color: scheme.onSurface),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The pinned bar over the anime: the count, the kind tabs and the sort.
class _AnimeBar extends SliverPersistentHeaderDelegate {
  _AnimeBar({
    required this.count,
    required this.types,
    required this.selected,
    required this.sortLabel,
    required this.filterCount,
    required this.display,
    required this.onType,
    required this.onSortFilter,
    required this.onDisplay,
  });

  final int count;
  final Set<StudioAnimeType> types;
  final StudioAnimeType? selected;
  final String sortLabel;
  final int filterCount;
  final StudioAnimeDisplay display;
  final ValueChanged<StudioAnimeType?> onType;
  final VoidCallback onSortFilter;
  final ValueChanged<StudioAnimeDisplay> onDisplay;

  static const double _height = 104;

  @override
  double get minExtent => _height;

  @override
  double get maxExtent => _height;

  @override
  bool shouldRebuild(_AnimeBar old) =>
      old.count != count ||
      old.selected != selected ||
      old.sortLabel != sortLabel ||
      old.filterCount != filterCount ||
      old.display != display ||
      !setEquals(old.types, types);

  static IconData _displayIcon(StudioAnimeDisplay d) => switch (d) {
        StudioAnimeDisplay.grid3 => Icons.apps_rounded,
        StudioAnimeDisplay.grid2 => Icons.grid_view_rounded,
        StudioAnimeDisplay.list => Icons.view_list_rounded,
      };

  static String _displayLabel(StudioAnimeDisplay d) => switch (d) {
        StudioAnimeDisplay.grid3 => S.current.Sdv_Grid_3,
        StudioAnimeDisplay.grid2 => S.current.Sdv_Grid_2,
        StudioAnimeDisplay.list => S.current.Sdv_List,
      };

  static String _typeLabel(StudioAnimeType t) => switch (t) {
        StudioAnimeType.tv => S.current.Stp_Tv,
        StudioAnimeType.ona => S.current.Stp_Ona,
        StudioAnimeType.ova => S.current.Stp_Ova,
        StudioAnimeType.movie => S.current.Stp_Movie,
        StudioAnimeType.other => S.current.Stp_Other,
      };

  @override
  Widget build(
      BuildContext context, double shrinkOffset, bool overlapsContent) {
    final theme = Theme.of(context);
    final s = S.of(context);
    return Material(
      color: theme.scaffoldBackgroundColor,
      elevation: overlapsContent ? 2 : 0,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 4, 0),
            child: Row(
              children: [
                Expanded(
                    child: Text(s.Stp_Anime_Title(count),
                        style: theme.textTheme.titleMedium)),
                AppPopupMenu<StudioAnimeDisplay>(
                  key: const ValueKey('studio-display'),
                  tooltip: s.Sdv_Display,
                  onSelected: onDisplay,
                  icon: Icon(_displayIcon(display), size: 20),
                  itemBuilder: (_) => [
                    for (final d in StudioAnimeDisplay.values)
                      AppMenuItem(
                        value: d,
                        icon: _displayIcon(d),
                        label: _displayLabel(d),
                        selected: d == display,
                      ),
                  ],
                ),
                // My List's Sort / Filter sheet; the count of active filters on the icon.
                TextButton.icon(
                  key: const ValueKey('studio-sort'),
                  onPressed: onSortFilter,
                  icon: Badge(
                    isLabelVisible: filterCount > 0,
                    label: Text('$filterCount'),
                    child: Icon(
                      filterCount > 0
                          ? Icons.filter_alt_rounded
                          : Icons.filter_alt_outlined,
                      size: 18,
                    ),
                  ),
                  label: Text(sortLabel, style: theme.textTheme.labelLarge),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                _chip(s.Stp_All, selected == null, () => onType(null)),
                for (final t in StudioAnimeType.values)
                  if (types.contains(t))
                    _chip(_typeLabel(t), selected == t, () => onType(t)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _chip(String label, bool on, VoidCallback onTap) => Padding(
        padding: const EdgeInsetsDirectional.only(end: 8),
        child: ChoiceChip(
            label: Text(label), selected: on, onSelected: (_) => onTap()),
      );
}

class _Failed extends StatelessWidget {
  const _Failed({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.cloud_off_rounded, size: 40),
          const SizedBox(height: 12),
          Text(s.Stp_Failed, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          FilledButton.tonal(onPressed: onRetry, child: Text(s.Stp_Retry)),
        ],
      ),
    );
  }
}
