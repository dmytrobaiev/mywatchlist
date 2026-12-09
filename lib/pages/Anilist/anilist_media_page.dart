import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mywatchlist/cache/bookmarks.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_actions.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_write.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_media_detail.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_social_service.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/utils/web_launcher.dart' show openLink;
import 'package:mywatchlist/widgets/Anilist/list/anilist_entry_editor.dart';
import 'package:mywatchlist/widgets/Anilist/media/anilist_media_cards.dart';
import 'package:mywatchlist/widgets/Anilist/media/anilist_media_entry.dart';
import 'package:mywatchlist/widgets/Anilist/media/anilist_media_header.dart';
import 'package:mywatchlist/widgets/Anilist/media/anilist_media_overview.dart';
import 'package:mywatchlist/widgets/Anilist/media/anilist_media_tabs.dart';
import 'package:mywatchlist/widgets/Anilist/media/anilist_recommend_sheet.dart';
import 'package:mywatchlist/widgets/Anilist/search/anilist_labels.dart';
import 'package:mywatchlist/widgets/Anilist/social/anilist_social_ui.dart' show runAnilistWrite, requireAnilistSignIn;
import 'package:mywatchlist/widgets/bookmarks/bookmark_button.dart';
import 'package:mywatchlist/widgets/common/app_bar_menu.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:share_plus/share_plus.dart';

/// Opens the AniList title page of AniList id [id]; [title] and [coverUrl] show while it
/// loads (the card that was tapped).
Future<void> openAnilistMediaPage(
  BuildContext context, {
  required int id,
  String? title,
  String? coverUrl,
}) =>
    AppRoutes.push<void>(context, AnilistMediaPage(id: id, title: title, coverUrl: coverUrl));

/// The native AniList title page, AniList's own layout (AniHyou, Otraku, anilist.co; see the
/// AniList part of `docs/tracker-ui-references.md`), never the MyAnimeList one: banner, cover
/// and title, label rail, % scores, rankings, the user's entry with +1, "Continue watching",
/// synopsis and genres, then the tabs Overview, Characters, Staff, Relations, Stats, Social
/// and Reviews under a pinned bar.
///
/// One request reads the page (`AnilistMediaDetailService`); the Characters, Staff and
/// recommendation lists page on when their tab is shown. Writes (list entry, favourite,
/// recommendation vote or new recommendation) only happen on the viewer's tap.
class AnilistMediaPage extends StatefulWidget {
  const AnilistMediaPage({
    super.key,
    required this.id,
    this.title,
    this.coverUrl,
    this.service,
    this.actions,
    this.social,
    this.write,
    this.lists,
    this.editor,
    this.clock,
  });

  final int id;
  final String? title;
  final String? coverUrl;

  /// Test hooks; the shared instances otherwise.
  final AnilistMediaDetailService? service;
  final AnilistActions? actions;
  final AnilistSocialService? social;
  final AnilistListWrite? write;
  final AnilistListService? lists;
  final Future<AnilistEditResult?> Function(BuildContext context, AnilistEditTarget target)? editor;
  final DateTime Function()? clock;

  @override
  State<AnilistMediaPage> createState() => AnilistMediaPageState();
}

enum _Phase { loading, ready, failed, notFound }

@visibleForTesting
class AnilistMediaPageState extends State<AnilistMediaPage> with SingleTickerProviderStateMixin {
  late final AnilistMediaDetailService _service = widget.service ?? AnilistMediaDetailService.instance;
  AnilistActions get _actions => widget.actions ?? AnilistActions.instance;
  AnilistSocialService get _social => widget.social ?? AnilistSocialService(signedIn: _service.signedIn);
  AnilistListWrite get _write => widget.write ?? AnilistListWrite.instance;

  late final TabController _tabs = TabController(length: AnilistMediaTab.values.length, vsync: this);
  AnilistMediaTab _tab = AnilistMediaTab.overview;

  _Phase _phase = _Phase.loading;
  AnilistMediaDetail? _detail;
  bool _stepping = false;

  /// Height of the banner at the top of the page; the cover overlaps its bottom edge.
  static const double _bannerHeight = 200;

  /// 0 over the banner, 1 once it scrolled under the top bar (the bar turns opaque).
  double _barOpacity = 0;

  /// The tab bar scrolled under the top bar: the top bar shows the tabs itself.
  bool _tabsUnderBar = false;
  bool _fabExtended = true;
  final GlobalKey _tabBarKey = GlobalKey();

  String _language = 'JAPANESE';
  AnilistPager<AnilistCastEdge>? _characters;
  AnilistPager<AnilistStaffEdge>? _staff;
  AnilistPager<AnilistRecommendation>? _recommendations;

  AnilistMediaDetail? get detail => _detail;

  @override
  void initState() {
    super.initState();
    _detail = _service.peek(widget.id);
    if (_detail != null) _phase = _Phase.ready;
    _tabs.addListener(_onTab);
    _load();
  }

  @override
  void dispose() {
    _tabs.removeListener(_onTab);
    _tabs.dispose();
    _characters?.dispose();
    _staff?.dispose();
    _recommendations?.dispose();
    super.dispose();
  }

  void _onTab() {
    final tab = AnilistMediaTab.values[_tabs.index];
    if (tab != _tab) setState(() => _tab = tab);
    _pagerOf(tab)?.loadMore();
  }

  void _show(AnilistMediaTab tab) => _tabs.animateTo(tab.index);

  AnilistPager<Object?>? _pagerOf(AnilistMediaTab tab) {
    final id = widget.id;
    switch (tab) {
      case AnilistMediaTab.characters:
        return _characters ??= AnilistPager((page) => _service.characters(id, page: page, language: _language));
      case AnilistMediaTab.staff:
        return _staff ??= AnilistPager((page) => _service.staff(id, page: page));
      case AnilistMediaTab.relations:
        return _recommendations ??= AnilistPager((page) => _service.recommendations(id, page: page));
      default:
        return null;
    }
  }

  Future<void> _load({bool force = false}) async {
    try {
      final found = await _service.detail(widget.id, force: force);
      if (!mounted) return;
      if (found == null) {
        if (_detail == null) setState(() => _phase = _Phase.notFound);
        return;
      }
      setState(() {
        _detail = found;
        _phase = _Phase.ready;
      });
    } catch (_) {
      if (mounted && _detail == null) setState(() => _phase = _Phase.failed);
    }
  }

  void _update(AnilistMediaDetail next) {
    _service.keep(next);
    setState(() => _detail = next);
  }

  void _snack(String text) => ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  // ------------------------------------------------------------------ writes (on tap only)

  Future<void> _toggleFavourite() async {
    final d = _detail;
    if (d == null) return;
    final done = await runAnilistWrite<bool>(context, () async {
      await _actions.toggleFavourite(d.isAnime ? AnilistFavouriteKind.anime : AnilistFavouriteKind.manga, d.id);
      return true;
    }, service: _social);
    if (done != true || !mounted) return;
    final now = _detail!;
    _update(now.copyWith(
      isFavourite: !now.isFavourite,
      favourites: (now.favourites + (now.isFavourite ? -1 : 1)).clamp(0, 1 << 31).toInt(),
    ));
  }

  Future<void> _edit() async {
    final d = _detail;
    if (d == null || !requireAnilistSignIn(context, service: _social)) return;
    final result = await editAnilistTitleEntry(
      context,
      AnilistEditTarget.of(d),
      write: _write,
      lists: widget.lists,
      editor: widget.editor,
    );
    if (!mounted || result == null) return;
    switch (result) {
      case AnilistEditSaved(detail: final saved):
        _update(_detail!.copyWith(entry: saved));
      case AnilistEditRemoved():
        _update(_detail!.copyWith(clearEntry: true));
    }
  }

  Future<void> _plusOne() async {
    final d = _detail;
    final entry = d?.entry;
    if (d == null || entry == null || _stepping) return;
    setState(() => _stepping = true);
    final input = anilistPlusOne(entry, total: d.total, today: (widget.clock ?? DateTime.now)());
    final saved = await runAnilistWrite(context, () => _write.save(input), service: _social);
    if (!mounted) return;
    setState(() => _stepping = false);
    if (saved == null) return;
    (widget.lists ?? AnilistListService.instance).invalidate(d.category);
    _update(_detail!.copyWith(entry: entry.merge(saved)));
  }

  Future<void> _vote(AnilistRecommendation r, AnilistRecommendationVote vote) async {
    final d = _detail;
    if (d == null) return;
    final done = await runAnilistWrite<bool>(context, () async {
      await _social.rateRecommendation(d.id, r.media.id, vote);
      return true;
    }, service: _social);
    if (done != true || !mounted) return;
    final voted = r.voted(vote);
    _update(_detail!.copyWith(recommendations: [
      for (final x in _detail!.recommendations) x.media.id == r.media.id ? voted : x,
    ]));
    final pager = _recommendations;
    if (pager != null) {
      for (final x in [...pager.items]) {
        if (x.media.id == r.media.id) pager.replace(x, x.voted(vote));
      }
    }
  }

  Future<void> _recommend() async {
    final d = _detail;
    if (d == null || !requireAnilistSignIn(context, service: _social)) return;
    final picked = await pickAnilistRecommendation(context, category: d.category, excludeId: d.id, service: _service);
    if (picked == null || !mounted) return;
    final done = await runAnilistWrite<bool>(context, () async {
      await _social.rateRecommendation(d.id, picked.id, AnilistRecommendationVote.up);
      return true;
    }, service: _social);
    if (done != true || !mounted) return;
    _snack(S.current.Amp_Recommend_Done);
    setState(() {
      _recommendations?.dispose();
      _recommendations = null;
    });
    unawaited(_pagerOf(AnilistMediaTab.relations)?.loadMore());
  }

  void _setLanguage(String language) {
    setState(() {
      _language = language;
      _characters?.dispose();
      _characters = null;
    });
    _pagerOf(AnilistMediaTab.characters)?.loadMore();
  }

  // ------------------------------------------------------------------ menu

  Future<void> _menu(String action) async {
    final d = _detail;
    final url = d?.siteUrl ?? 'https://anilist.co/anime/${widget.id}';
    switch (action) {
      case 'share':
        await Share.share(url);
      case 'anilist':
        await openLink(context, url, confirm: false);
      case 'mal':
        if (d?.malId != null) await AppRoutes.openContent(context, id: d!.malId!, category: d.category);
      case 'copy':
        await Clipboard.setData(ClipboardData(text: d?.title ?? widget.title ?? ''));
        if (!mounted) return;
        _snack(S.current.Amp_Copied);
    }
  }

  // ------------------------------------------------------------------ build

  bool _nearEnd(ScrollNotification n) {
    if (n.metrics.axis != Axis.vertical || n.depth != 0) return false;
    if (n.metrics.extentAfter < 600) unawaited(_pagerOf(_tab)?.loadMore());
    final barHeight = MediaQuery.paddingOf(context).top + kToolbarHeight;
    final scrollRange = _bannerHeight - barHeight;
    final opacity = scrollRange <= 0
        ? 1.0
        : (n.metrics.pixels / scrollRange).clamp(0.0, 1.0);
    final box = _tabBarKey.currentContext?.findRenderObject() as RenderBox?;
    final under = box != null && box.attached && box.localToGlobal(Offset.zero).dy <= barHeight;
    final pixels = n.metrics.pixels;
    final nextExtended = _fabExtended ? pixels <= 56 : pixels <= 24;
    if (opacity != _barOpacity || under != _tabsUnderBar || nextExtended != _fabExtended) {
      setState(() {
        _barOpacity = opacity;
        _tabsUnderBar = under;
        _fabExtended = nextExtended;
      });
    }
    return false;
  }

  TabBar _tabBar(S s) => TabBar(
        controller: _tabs,
        isScrollable: true,
        tabAlignment: TabAlignment.start,
        tabs: [
          for (final t in AnilistMediaTab.values) Tab(text: _tabLabel(s, t)),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final d = _detail;
    final scheme = Theme.of(context).colorScheme;
    final name = d?.title ?? widget.title ?? '';
    final buttonStyle = IconButton.styleFrom(
      backgroundColor: scheme.surface.withValues(alpha: 0.72),
      foregroundColor: scheme.onSurface,
    );
    final barHeight = MediaQuery.paddingOf(context).top + kToolbarHeight;
    // Over the page, not a sliver: a pinned app bar would paint over the cover that
    // overlaps the banner. It turns opaque once the banner scrolled under it.
    final topBar = Material(
      color: scheme.surface.withValues(alpha: _barOpacity),
      elevation: _tabsUnderBar ? 2 : 0,
      child: SafeArea(
        bottom: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: kToolbarHeight,
              child: Row(
                children: [
                  const SizedBox(width: 4),
                  IconButton(
                    style: buttonStyle,
                    tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                    icon: const BackButtonIcon(),
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: AnimatedOpacity(
                      opacity: _barOpacity >= 1 ? 1 : 0,
                      duration: const Duration(milliseconds: 150),
                      child: Text(name,
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleLarge),
                    ),
                  ),
                  if (d != null)
                    BookmarkButton(
                      tracker: AccountType.anilist.name,
                      kind: d.isAnime ? BookmarkKind.anime : BookmarkKind.manga,
                      id: d.id,
                      title: name,
                      imageUrl: d.coverLargeUrl ?? d.coverUrl ?? widget.coverUrl,
                      subtitle: _anilistBookmarkSubtitle(d),
                      malId: d.malId,
                      style: buttonStyle,
                    ),
                  if (d != null)
                    IconButton(
                      style: buttonStyle,
                      tooltip: d.isFavourite ? s.Alp_Remove_Favourite : s.Alp_Add_Favourite,
                      icon: Icon(d.isFavourite ? Icons.favorite : Icons.favorite_border,
                          color: d.isFavourite ? scheme.error : null),
                      onPressed: _toggleFavourite,
                    ),
                  AppBarMenu(
                    icon: Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: scheme.surface.withValues(alpha: 0.72),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(Icons.more_vert_rounded, color: scheme.onSurface),
                    ),
                    onShare: () => unawaited(_menu('share')),
                    items: [
                      AppBarMenuItem(
                        label: s.Amp_Open_Anilist,
                        icon: Icons.open_in_new_rounded,
                        onTap: () => unawaited(_menu('anilist')),
                      ),
                      if (d?.malId != null)
                        AppBarMenuItem(
                          label: s.Amp_Open_Mal,
                          icon: Icons.launch_rounded,
                          onTap: () => unawaited(_menu('mal')),
                        ),
                      AppBarMenuItem(
                        label: s.Amp_Copy_Title,
                        icon: Icons.copy_rounded,
                        onTap: () => unawaited(_menu('copy')),
                      ),
                    ],
                  ),
                  const SizedBox(width: 4),
                ],
              ),
            ),
            if (_tabsUnderBar && d != null) Align(alignment: AlignmentDirectional.centerStart, child: _tabBar(s)),
          ],
        ),
      ),
    );
    final banner = SizedBox(
      height: _bannerHeight,
      child: AnilistMediaBanner(
          bannerUrl: d?.bannerUrl, coverUrl: d?.coverLargeUrl ?? d?.coverUrl, coverColor: d?.coverColor),
    );
    final statusRole = AppColors.of(context).statusOf(d?.entry?.status);
    final statusIcon = switch (d?.entry?.status) {
      'CURRENT' || 'REPEATING' => Icons.play_arrow_rounded,
      'COMPLETED' => Icons.check_rounded,
      'PLANNING' => Icons.bookmark_rounded,
      'PAUSED' => Icons.pause_rounded,
      'DROPPED' => Icons.close_rounded,
      _ => Icons.add_rounded,
    };
    return Scaffold(
      floatingActionButton: d == null
          ? null
          : FloatingActionButton.extended(
              onPressed: _edit,
              isExtended: _fabExtended,
              shape: const StadiumBorder(),
              backgroundColor: statusRole?.color,
              foregroundColor: statusRole?.onColor,
              icon: Icon(statusIcon),
              label: Text(
                d.entry?.status == null
                    ? s.Amp_Add_To_List
                    : AnilistLabels.listStatus(d.entry!.status!, anime: d.isAnime),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
      body: Stack(
        children: [
          RefreshIndicator(
            edgeOffset: barHeight,
            onRefresh: () => _load(force: true),
            child: NotificationListener<ScrollNotification>(
              onNotification: _nearEnd,
              child: CustomScrollView(
                slivers: [
                  ...switch (_phase) {
                    _Phase.ready => _body(context, d!, banner),
                    _Phase.loading => [
                        SliverToBoxAdapter(child: banner),
                        SliverToBoxAdapter(child: _Placeholder(title: name, coverUrl: widget.coverUrl)),
                        const SliverToBoxAdapter(
                            child: Padding(
                                padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))),
                      ],
                    _Phase.failed => [
                        SliverToBoxAdapter(child: SizedBox(height: barHeight)),
                        SliverToBoxAdapter(
                          child: AnilistTabMessage(
                            text: s.Amp_Load_Failed,
                            onRetry: () {
                              setState(() => _phase = _Phase.loading);
                              _load(force: true);
                            },
                          ),
                        ),
                      ],
                    _Phase.notFound => [
                        SliverToBoxAdapter(child: SizedBox(height: barHeight)),
                        SliverToBoxAdapter(child: AnilistTabMessage(text: s.Amp_Not_Found)),
                      ],
                  },
                ],
              ),
            ),
          ),
          Positioned(top: 0, left: 0, right: 0, child: topBar),
        ],
      ),
    );
  }

  List<Widget> _body(BuildContext context, AnilistMediaDetail d, Widget banner) {
    final s = S.of(context);
    final scheme = Theme.of(context).colorScheme;
    final continueEpisode = d.continueEpisode;
    return [
      SliverToBoxAdapter(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Banner and header in one box: the cover overlapping the banner paints over it.
            banner,
            AnilistMediaHeader(detail: d),
            if (d.entry != null) AnilistMyEntryCard(detail: d, onEdit: _edit, onPlusOne: _plusOne, busy: _stepping),
            if (continueEpisode != null) AnilistContinueCard(episode: continueEpisode),
            if (d.description != null) AnilistSynopsis(html: d.description!),
            if (d.genres.isNotEmpty) AnilistGenreChips(detail: d),
            const SizedBox(height: 8),
          ],
        ),
      ),
      SliverToBoxAdapter(
        child: ColoredBox(
          color: scheme.surface,
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: KeyedSubtree(key: _tabBarKey, child: _tabBar(s)),
          ),
        ),
      ),
      ..._tabSlivers(context, d),
    ];
  }

  static String _tabLabel(S s, AnilistMediaTab t) => switch (t) {
        AnilistMediaTab.overview => s.Amp_Tab_Overview,
        AnilistMediaTab.characters => s.Characters,
        AnilistMediaTab.staff => s.Staff,
        AnilistMediaTab.relations => s.Amp_Tab_Relations,
        AnilistMediaTab.stats => s.Stats,
        AnilistMediaTab.social => s.Amp_Tab_Social,
        AnilistMediaTab.reviews => s.Reviews,
      };

  List<Widget> _tabSlivers(BuildContext context, AnilistMediaDetail d) {
    final s = S.of(context);
    switch (_tab) {
      case AnilistMediaTab.overview:
        return [AnilistOverview(detail: d, onVote: _vote, onShowTab: _show)];
      case AnilistMediaTab.characters:
        final pager = _pagerOf(AnilistMediaTab.characters) as AnilistPager<AnilistCastEdge>;
        return [
          if (d.isAnime) SliverToBoxAdapter(child: AnilistLanguageBar(language: _language, onChanged: _setLanguage)),
          AnilistPagerSliver<AnilistCastEdge>(
            key: ValueKey('characters-$_language'),
            pager: pager,
            empty: s.Amp_No_Characters,
            itemBuilder: (_, e) => AnilistCastCard(edge: e),
          ),
        ];
      case AnilistMediaTab.staff:
        return [
          AnilistPagerSliver<AnilistStaffEdge>(
            pager: _pagerOf(AnilistMediaTab.staff) as AnilistPager<AnilistStaffEdge>,
            empty: s.Amp_No_Staff,
            itemBuilder: (_, e) => AnilistStaffCard(edge: e),
          ),
        ];
      case AnilistMediaTab.relations:
        return anilistRelationsSlivers(
          context,
          detail: d,
          recommendations: _pagerOf(AnilistMediaTab.relations) as AnilistPager<AnilistRecommendation>,
          onVote: _vote,
          onRecommend: _recommend,
        );
      case AnilistMediaTab.stats:
        return [SliverToBoxAdapter(child: AnilistStatsTab(detail: d))];
      case AnilistMediaTab.social:
        return [SliverToBoxAdapter(child: AnilistSocialTab(detail: d, signedIn: _service.signedIn))];
      case AnilistMediaTab.reviews:
        return [SliverToBoxAdapter(child: AnilistReviewsTab(detail: d))];
    }
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({required this.title, this.coverUrl});

  final String title;
  final String? coverUrl;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppImage(
            url: coverUrl,
            width: AnilistMediaHeader.coverWidth,
            height: AnilistMediaHeader.coverHeight,
            borderRadius: BorderRadius.circular(10),
            placeholderColor: scheme.surfaceContainerHighest,
          ),
          const SizedBox(width: 14),
          Expanded(child: Text(title, style: Theme.of(context).textTheme.titleLarge)),
        ],
      ),
    );
  }
}

String? _anilistBookmarkSubtitle(AnilistMediaDetail d) {
  final parts = [
    if (d.format != null && d.format!.isNotEmpty)
      d.format!.replaceAll('_', ' '),
    if (d.seasonYear != null) '${d.seasonYear}',
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}
