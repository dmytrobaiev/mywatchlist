import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter/services.dart';
import 'package:mywatchlist/cache/bookmarks.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType, wrapScrollTag;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Anilist/anilist_forum_page.dart' show AnilistForumPage;
import 'package:mywatchlist/pages/Anilist/anilist_search_page.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_data.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_host.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_parts.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_sections.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_widgets.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_episode_sheet.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_section_prefs.dart';
import 'package:mywatchlist/screens/Anilist/detail/header/anilist_detail_header.dart';
import 'package:mywatchlist/screens/Anilist/detail/sections/anilist_episodes_section.dart';
import 'package:mywatchlist/screens/Anilist/detail/sections/anilist_community_sections.dart' show AnilistActivityRow;
import 'package:mywatchlist/screens/Anilist/detail/sections/anilist_info_sections.dart' show AnilistMoreInfo;
import 'package:mywatchlist/screens/Anilist/detail/sections/anilist_stats_sections.dart' show openAnilistRanking;
import 'package:mywatchlist/screens/Anilist/detail/sections/anilist_titles_sections.dart'
    show anilistLinkedEntry, anilistRatingCaption;
import 'package:mywatchlist/screens/Anilist/person/anilist_full_cast_screen.dart';
import 'package:mywatchlist/screens/Anilist/relations/anilist_relations_routes.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_actions.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_write.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_media_detail.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_relations_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_social_service.dart';
import 'package:mywatchlist/services/api/Anilist/meta/anilist_art_client.dart';
import 'package:mywatchlist/utils/web_launcher.dart' show openLink;
import 'package:mywatchlist/widgets/Anilist/list/anilist_entry_editor.dart';
import 'package:mywatchlist/widgets/Anilist/media/anilist_media_cards.dart';
import 'package:mywatchlist/widgets/Anilist/media/anilist_media_entry.dart';
import 'package:mywatchlist/widgets/Anilist/media/anilist_media_lists.dart';
import 'package:mywatchlist/widgets/Anilist/media/anilist_recommend_sheet.dart';
import 'package:mywatchlist/widgets/Anilist/social/anilist_activity_feed.dart';
import 'package:mywatchlist/widgets/Anilist/social/anilist_reviews_feed.dart' show openAnilistReviews;
import 'package:mywatchlist/widgets/Anilist/social/anilist_social_ui.dart' show requireAnilistSignIn, runAnilistWrite;
import 'package:mywatchlist/widgets/bookmarks/bookmark_button.dart';
import 'package:mywatchlist/widgets/common/app_bar_menu.dart';
import 'package:mywatchlist/widgets/common/tracker_youtube_player.dart';
import 'package:scroll_to_index/scroll_to_index.dart';
import 'package:share_plus/share_plus.dart';

/// The AniList title page (anime and manga) on the MAL page's layout: collapsing header with
/// the banner, logo and cover card, a tab bar synced with the scroll position, the user's
/// ordered sections and the list button.
///
/// Data: AniList only (one batched read on open, [AnilistMediaDetailService], kept 30 minutes
/// per user, title language and adult setting: coming back to a title sends nothing; the
/// voice actors of another language, the recent activity and the rest of a long schedule are
/// read when asked for and kept the same way), plus the title logo of the metadata API
/// (`/art/anilist/{id}`, kept for the session). The user's entry of a kept page is matched
/// with the list the app holds (no request), so an edit made from My List shows. Nothing is
/// written to AniList except on the user's tap.
class AnilistDetailScreen extends StatefulWidget {
  final int id;

  /// Shown while the page loads (the tile that was tapped).
  final String? title;
  final String? coverUrl;
  final String? heroTag;

  /// Test seams (null: the shared ones).
  final AnilistMediaDetailService? service;
  final AnilistActions? actions;
  final AnilistSocialService? social;
  final AnilistListWrite? write;
  final AnilistListService? lists;
  final AnilistArtClient? art;
  final Future<AnilistEditResult?> Function(BuildContext context, AnilistEditTarget target)? editor;
  final DateTime Function()? clock;

  const AnilistDetailScreen({
    super.key,
    required this.id,
    this.title,
    this.coverUrl,
    this.heroTag,
    this.service,
    this.actions,
    this.social,
    this.write,
    this.lists,
    this.art,
    this.editor,
    this.clock,
  });

  @override
  State<AnilistDetailScreen> createState() => AnilistDetailScreenState();
}

@visibleForTesting
class AnilistDetailScreenState extends State<AnilistDetailScreen>
    with TickerProviderStateMixin
    implements AnilistDetailHost {
  final GlobalKey _listKey = GlobalKey();
  double _pinnedExtent = AnilistDetailHeader.toolbarHeight + AnilistDetailHeader.tabBarHeight;
  late final AutoScrollController _scroll = AutoScrollController(
    viewportBoundaryGetter: () => Rect.fromLTRB(0, _pinnedExtent, 0, 0),
  );

  late AnilistDetailData _data;
  List<AnilistDetailSection> _sections = const [];
  List<AnilistSectionType> _tabTypes = const [];
  late TabController _tabController;
  final Map<AnilistSectionType, GlobalKey> _sectionKeys = {};

  bool _tabSyncScheduled = false;
  bool _programmaticTabScroll = false;
  int _tabScrollGen = 0;
  double _lastSyncOffset = double.negativeInfinity;
  int? _heldTab;
  DateTime _heldUntil = DateTime.fromMillisecondsSinceEpoch(0);
  bool _holdScheduled = false;

  AnilistTitleLang? _titleLang;
  bool _langPicked = false;
  final ValueNotifier<bool> _fabExtended = ValueNotifier(true);
  bool _refreshScheduled = false;
  bool _editing = false;
  int _generation = 0;

  bool _scheduleAsked = false;

  late final AnilistMediaDetailService _service = widget.service ?? AnilistMediaDetailService.instance;
  late final AnilistArtClient _art = widget.art ?? AnilistArtClient.instance;
  AnilistListService get _lists => widget.lists ?? AnilistListService.instance;
  AnilistActions get _favourites => widget.actions ?? AnilistActions.instance;

  @override
  late final AnilistSocialService social = widget.social ?? AnilistSocialService(signedIn: _service.signedIn);

  /// What the page shows (tests).
  AnilistDetailData get data => _data;

  @override
  DateTime now() => widget.clock?.call() ?? DateTime.now();

  @override
  int get generation => _generation;

  @override
  List<AnilistCastEdge>? get characters => _data.detail?.characters;

  @override
  void initState() {
    super.initState();
    final peeked = _service.peek(widget.id);
    final known = peeked == null ? null : _withListEntry(peeked);
    final art = _art.peek(widget.id);
    _data = AnilistDetailData(
      id: widget.id,
      fallbackTitle: widget.title,
      fallbackCover: widget.coverUrl,
      heroTag: widget.heroTag,
      detail: known,
      state: known == null ? AnilistDetailLoadState.loading : AnilistDetailLoadState.loaded,
      art: art,
      artPending: art == null,
      signedIn: _service.signedIn,
    );
    _pickLang();
    _tabController = TabController(length: 0, vsync: this);
    _scroll.addListener(_onScroll);
    AnilistSectionPrefs.instance.sections.addListener(_refreshSections);
    unawaited(AnilistSectionPrefs.instance.load());
    _load();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshSections());
  }

  @override
  void dispose() {
    AnilistSectionPrefs.instance.sections.removeListener(_refreshSections);
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    _tabController.dispose();
    _fabExtended.dispose();
    _detailChanges.dispose();
    super.dispose();
  }

  // ---- Loading -----------------------------------------------------------

  void _pickLang() {
    if (_langPicked || !_data.hasContent) return;
    _titleLang = _data.initialLang;
    _langPicked = true;
  }

  /// [d] with the user's entry as the list the app holds has it, when that one is newer (an
  /// edit from My List or another page after the page was kept). No request: a list not in
  /// memory changes nothing, and an entry removed elsewhere shows until the page is read again.
  AnilistMediaDetail _withListEntry(AnilistMediaDetail d) {
    if (!_service.signedIn) return d;
    final listed = _lists.detailOf(d.category, d.id);
    if (listed == null) return d;
    final mine = d.entry;
    final newer = mine == null ||
        (listed.updatedAt != null && (mine.updatedAt == null || listed.updatedAt!.isAfter(mine.updatedAt!)));
    return newer ? d.copyWith(entry: listed) : d;
  }

  /// Keeps [data]; the answers that arrive before the next frame share one rebuild.
  void _update(AnilistDetailData data) {
    if (!mounted) return;
    _data = data;
    _detailChanges.value++;
    _pickLang();
    if (_refreshScheduled) return;
    _refreshScheduled = true;
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      _refreshScheduled = false;
      _refreshSections();
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  /// Keeps [detail] in the page and in the service's cache (the next open shows it).
  void _keep(AnilistMediaDetail detail) {
    _service.keep(detail);
    _update(_data.copyWith(detail: detail));
  }

  Future<void> _load({bool force = false}) async {
    if (force) {
      _generation++;
      _scheduleAsked = false;
      _service.invalidate(widget.id);
    }
    unawaited(_loadArt(force: force));
    try {
      final read = await _service.detail(widget.id, force: force);
      if (read == null) {
        if (_data.detail == null) _update(_data.copyWith(state: AnilistDetailLoadState.notFound));
        return;
      }
      final found = _withListEntry(read);
      if (!identical(found, read)) _service.keep(found);
      _update(_data.copyWith(detail: found, state: AnilistDetailLoadState.loaded));
    } catch (e) {
      if (_data.detail == null) _update(_data.copyWith(state: AnilistDetailLoadState.failed, error: e));
    }
  }

  Future<void> _loadArt({bool force = false}) async {
    if (_data.art != null && !force) return;
    final art = await _art.logos(widget.id, force: force);
    _update(_data.copyWith(art: art.isEmpty ? null : art, artPending: false));
  }

  void _retry() {
    _update(_data.copyWith(state: AnilistDetailLoadState.loading));
    _load(force: true);
  }

  // ---- Host --------------------------------------------------------------

  Future<T?> _push<T>(Widget page) => Navigator.of(context).push<T>(MaterialPageRoute<T>(builder: (_) => page));

  void _snack(String text) => ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  @override
  void openTitle(AnilistTitleRef ref) => unawaited(_push<void>(AnilistDetailScreen(
        id: ref.id,
        title: ref.title,
        coverUrl: ref.coverUrl,
        service: widget.service,
        actions: widget.actions,
        social: widget.social,
        write: widget.write,
        lists: widget.lists,
        art: widget.art,
        editor: widget.editor,
        clock: widget.clock,
      )));

  @override
  Future<void> editLinked(AnilistTitleRef ref) async {
    if (!requireAnilistSignIn(context, service: social)) return;
    AnilistEditTarget target;
    try {
      target = await _service.editTarget(ref.id);
    } catch (_) {
      if (mounted) _snack(S.current.Amp_Load_Failed);
      return;
    }
    if (!mounted) return;
    final result = await editAnilistTitleEntry(context, target,
        write: widget.write, lists: widget.lists, editor: widget.editor, details: _service);
    if (!mounted || result == null) return;
    final status = switch (result) {
      AnilistEditSaved(detail: final saved) => saved.status,
      AnilistEditRemoved() => null,
    };
    _update(_data.copyWith(linkedStatus: {..._data.linkedStatus, ref.id: status}));
  }

  @override
  Future<void> edit() async {
    final d = _data.detail;
    if (d == null || _editing || !requireAnilistSignIn(context, service: social)) return;
    _editing = true;
    try {
      final result = await editAnilistTitleEntry(
        context,
        AnilistEditTarget.of(d),
        write: widget.write,
        lists: widget.lists,
        editor: widget.editor,
        details: _service,
      );
      if (!mounted || result == null) return;
      final now = _data.detail!;
      switch (result) {
        case AnilistEditSaved(detail: final saved):
          _keep(now.copyWith(entry: saved));
        case AnilistEditRemoved():
          _keep(now.copyWith(clearEntry: true));
      }
    } finally {
      _editing = false;
    }
  }

  @override
  Future<void> vote(AnilistRecommendation r, AnilistRecommendationVote vote) async {
    final d = _data.detail;
    if (d == null) return;
    final done = await runAnilistWrite<bool>(context, () async {
      await social.rateRecommendation(d.id, r.media.id, vote);
      return true;
    }, service: social);
    if (done != true || !mounted) return;
    _service.forgetRecommendations(d.id);
    final voted = r.voted(vote);
    _keep(_data.detail!.copyWith(recommendations: [
      for (final x in _data.detail!.recommendations) x.media.id == r.media.id ? voted : x,
    ]));
    final pager = _recommendationPager;
    if (pager != null) {
      for (final x in [...pager.items]) {
        if (x.media.id == r.media.id) pager.replace(x, x.voted(vote));
      }
    }
  }

  AnilistPager<AnilistRecommendation>? _recommendationPager;

  Future<void> _recommend() async {
    final d = _data.detail;
    if (d == null || !requireAnilistSignIn(context, service: social)) return;
    final picked = await pickAnilistRecommendation(context, category: d.category, excludeId: d.id, service: _service);
    if (picked == null || !mounted) return;
    final done = await runAnilistWrite<bool>(context, () async {
      await social.rateRecommendation(d.id, picked.id, AnilistRecommendationVote.up);
      return true;
    }, service: social);
    if (done != true || !mounted) return;
    _snack(S.current.Amp_Recommend_Done);
  }

  Future<void> _toggleFavourite() async {
    final d = _data.detail;
    if (d == null) return;
    final done = await runAnilistWrite<bool>(context, () async {
      await _favourites.toggleFavourite(d.isAnime ? AnilistFavouriteKind.anime : AnilistFavouriteKind.manga, d.id);
      return true;
    }, service: social);
    if (done != true || !mounted) return;
    final now = _data.detail!;
    _keep(now.copyWith(
      isFavourite: !now.isFavourite,
      favourites: (now.favourites + (now.isFavourite ? -1 : 1)).clamp(0, 1 << 31).toInt(),
    ));
  }

  /// A long show's page holds the first 50 aired dates: the others are read once, when the
  /// episodes are opened.
  Future<void> _loadSchedule() async {
    final d = _data.detail;
    if (d == null || !d.moreAired || _scheduleAsked) return;
    _scheduleAsked = true;
    try {
      final aired = await _service.airedSchedule(d.id);
      if (!mounted || aired.isEmpty) return;
      _keep(_data.detail!.copyWith(aired: aired, moreAired: false));
    } catch (_) {
      _scheduleAsked = false; // asked again on the next open
    }
  }

  @override
  void openEpisode(AnilistEpisode episode) {
    final d = _data.detail;
    if (d == null) return;
    unawaited(_loadSchedule());
    final all = anilistEpisodes(d);
    final index = all.indexOf(episode);
    unawaited(showAnilistEpisodeSheet(
      context,
      episodes: index < 0 ? [episode] : all,
      index: index < 0 ? 0 : index,
      onOpenUrl: openUrl,
      pageUrl: d.siteUrl,
      fallbackUrl: d.bannerUrl ?? d.coverLargeUrl,
      minutes: d.duration,
      watched: (e) => anilistEpisodeWatched(_data.detail ?? d, e),
      now: now,
    ));
  }

  @override
  void openEpisodes() {
    final d = _data.detail;
    if (d == null) return;
    unawaited(_loadSchedule());
    unawaited(_push<void>(ListenableBuilder(
      listenable: _detailChanges,
      builder: (context, _) =>
          AnilistEpisodesScreen(detail: _data.detail ?? d, title: _title, now: now(), onOpen: openEpisode),
    )));
  }

  /// Ticks when the page's data changes (the episodes screen follows the late schedule).
  final ValueNotifier<int> _detailChanges = ValueNotifier(0);

  void _openCast(int tab) {
    final d = _data.detail;
    unawaited(_push<void>(AnilistFullCastScreen(
      mediaId: widget.id,
      title: _title,
      initialTab: tab,
      isAnime: _data.isAnime,
      // The title page's rows carry only the Japanese voice actor: the full cast reads an
      // anime's characters again with every language, and keeps a manga's (no voice actor).
      firstCast: d == null ? null : AnilistPeoplePage(d.characters, hasNext: d.moreCharacters),
      firstStaff: d == null ? null : AnilistPeoplePage(d.staff, hasNext: d.moreStaff),
      service: _service,
    )));
  }

  @override
  void openAllCharacters() => _openCast(0);

  @override
  void openAllStaff() => _openCast(1);

  @override
  void openAllRecommendations() {
    final d = _data.detail;
    final first = d?.recommendations ?? const <AnilistRecommendation>[];
    var offset = 0;
    final pager = AnilistPager<AnilistRecommendation>.seeded((_) async {
      final at = AnilistMediaDetailService.alignedPage(offset);
      final page = await _service.recommendations(widget.id, page: at.page, perPage: at.perPage);
      offset += at.perPage;
      return page;
    }, first: first, hasNext: d?.moreRecommendations ?? true);
    offset = first.length;
    _recommendationPager = pager;
    unawaited(_push<void>(AnilistPagedScreen<AnilistRecommendation>(
      title: S.current.Dh_Tab_Recommendations,
      pager: pager,
      empty: S.current.Amp_No_Recommendations,
      gridWidth: AnilistEntryCardRow.cardWidth,
      gridHeight: AnilistEntryCardRow.cardHeight(context) + 36,
      actions: [
        IconButton(tooltip: S.current.Amp_Recommend, icon: const Icon(Icons.add), onPressed: _recommend),
      ],
      itemBuilder: (context, r) => anilistDetailTitleCard(
        context,
        key: ValueKey('anilist-rec-${r.media.id}'),
        entry: anilistLinkedEntry(_data, r.media, caption: anilistRatingCaption(r)),
        onOpen: () => openTitle(r.media),
        onEdit: _data.signedIn ? () => editLinked(r.media) : null,
        footer: SizedBox(height: 36, child: AnilistVoteBar(recommendation: r, onVote: (v) => vote(r, v))),
      ),
    )).whenComplete(() {
      if (identical(_recommendationPager, pager)) _recommendationPager = null;
      pager.dispose();
    }));
  }

  @override
  void openAllReviews() => unawaited(openAnilistReviews(context, mediaId: widget.id, title: _title));

  @override
  void openAllThreads() => unawaited(_push<void>(AnilistForumPage(mediaId: widget.id, standalone: true)));

  @override
  void openActivity() => unawaited(_push<void>(Scaffold(
        appBar: AppBar(title: Text(_title)),
        body: AnilistActivityFeed(mediaId: widget.id, service: widget.social),
      )));

  @override
  Future<List<AnilistActivity>> recentActivity() => _service.remember('${widget.id}|activity',
      () async => (await social.activities(mediaId: widget.id, perPage: AnilistActivityRow.maxRows)).items);

  AnilistFranchiseGraph? _franchiseFrom;
  int? _franchiseCount;

  @override
  int? get franchiseEntries {
    final g = AnilistRelationsService.instance.peek(widget.id);
    if (g == null || !g.complete) return null;
    if (!identical(g, _franchiseFrom)) {
      _franchiseFrom = g;
      final kind = g.nodes[widget.id]?.kind ?? g.rootKind;
      _franchiseCount = g.orderFor(kind, focusId: widget.id).totalCount;
    }
    return _franchiseCount;
  }

  @override
  void openWatchOrder({bool graph = false}) =>
      unawaited(openAnilistWatchOrder(context, mediaId: widget.id, title: _title, graph: graph, manga: !_data.isAnime)
          .whenComplete(_refreshSections));

  @override
  void openUrl(String url) => unawaited(openLink(context, url));

  @override
  void playTrailer(AnilistTrailer trailer) => unawaited(playTrackerTrailer(
        context,
        url: trailer.url,
        tracker: AccountType.anilist,
        outside: () => openLink(context, trailer.url),
      ));

  // ---- Sections and tab sync (the MAL page's) ----------------------------

  void _refreshSections() {
    if (!mounted) return;
    final sections = AnilistDetailSections.build(_data, this);
    final tabs = [for (final s in sections) s.type];
    if (!listEquals(tabs, _tabTypes)) {
      final old = _tabController;
      final selected = _tabTypes.isEmpty || old.index >= _tabTypes.length ? null : _tabTypes[old.index];
      _tabController = TabController(
        length: tabs.length,
        vsync: this,
        initialIndex: selected == null ? 0 : math.max(0, tabs.indexOf(selected)),
      );
      _tabTypes = tabs;
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
    for (final type in tabs) {
      _sectionKeys.putIfAbsent(type, () => GlobalKey(debugLabel: type.name));
    }
    setState(() => _sections = sections);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _programmaticTabScroll || _scroll.isAutoScrolling) return;
      final index = _activeTabIndex();
      if (index != null && index != _tabController.index) _tabController.index = index;
    });
  }

  void _onScroll() {
    final position = _scroll.position;
    final offset = position.pixels;
    if (_fabExtended.value && offset > 56) {
      _fabExtended.value = false;
    } else if (!_fabExtended.value && offset <= 24) {
      _fabExtended.value = true;
    }
    if (_tabSyncScheduled || _programmaticTabScroll || _scroll.isAutoScrolling) return;
    if ((position.pixels - _lastSyncOffset).abs() < 24) return;
    _tabSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _tabSyncScheduled = false;
      if (!mounted || _programmaticTabScroll || _scroll.isAutoScrolling) return;
      _lastSyncOffset = _scroll.hasClients ? _scroll.offset : 0;
      final index = _activeTabIndex();
      if (index != null && index != _tabController.index) _tabController.animateTo(index);
    });
  }

  /// Tab whose section sits right under the pinned header bar.
  int? _activeTabIndex() {
    if (_tabTypes.isEmpty || !_scroll.hasClients) return null;
    final position = _scroll.position;
    if (position.pixels <= 1) return 0;
    final listBox = _listKey.currentContext?.findRenderObject() as RenderBox?;
    if (listBox == null || !listBox.hasSize) return null;
    final top = listBox.localToGlobal(Offset.zero).dy;
    final bottom = top + listBox.size.height;
    final anchor = math.max(top, _pinnedExtent) + 24;
    int? firstVisible;
    int? lastVisible;
    int? lastAboveAnchor;
    for (var i = 0; i < _tabTypes.length; i++) {
      final box = _sectionKeys[_tabTypes[i]]?.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.attached || !box.hasSize) continue;
      final itemTop = box.localToGlobal(Offset.zero).dy;
      final itemBottom = itemTop + box.size.height;
      if (itemBottom > top && itemTop < bottom) {
        firstVisible ??= i;
        lastVisible = i;
      }
      if (itemTop > bottom) break;
      if (itemTop <= anchor) {
        lastAboveAnchor = i;
        if (itemBottom >= anchor) return i;
      }
    }
    if (position.maxScrollExtent > 0 && position.pixels >= position.maxScrollExtent - 2 && lastVisible != null) {
      return lastVisible;
    }
    return lastAboveAnchor ?? firstVisible;
  }

  /// Scrolls to the section of tab [index], its top right under the pinned bar, holding a
  /// programmatic-scroll lock across the completion frame.
  Future<void> _scrollToTab(int index) async {
    if (index < 0 || index >= _tabController.length) return;
    final gen = ++_tabScrollGen;
    _programmaticTabScroll = true;
    _heldTab = index;
    _heldUntil = DateTime.now().add(const Duration(seconds: 8));
    if (_tabController.index != index) _tabController.animateTo(index);
    try {
      final known = _visibleSectionOffset(index);
      if (known != null && _scroll.hasClients) {
        final position = _scroll.position;
        final target = (position.pixels + known).clamp(position.minScrollExtent, position.maxScrollExtent);
        if ((target - position.pixels).abs() >= 2) {
          await _scroll.animateTo(target, duration: const Duration(milliseconds: 300), curve: Curves.easeOutCubic);
        }
      } else {
        await _scroll.scrollToIndex(index, preferPosition: AutoScrollPosition.begin);
      }
      for (var attempt = 0; attempt < 10; attempt++) {
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted || gen != _tabScrollGen || !_scroll.hasClients) break;
        final delta = _visibleSectionOffset(index);
        if (delta == null) {
          await _scroll.scrollToIndex(index,
              preferPosition: AutoScrollPosition.begin, duration: const Duration(milliseconds: 120));
          continue;
        }
        if (delta.abs() < 2) break;
        final position = _scroll.position;
        final target = (position.pixels + delta).clamp(position.minScrollExtent, position.maxScrollExtent);
        if ((target - position.pixels).abs() < 2) {
          if (attempt >= 3) break;
          continue;
        }
        await _scroll.animateTo(target, duration: const Duration(milliseconds: 150), curve: Curves.easeOut);
      }
    } finally {
      if (mounted && gen == _tabScrollGen) {
        if (_scroll.hasClients) _lastSyncOffset = _scroll.offset;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || gen != _tabScrollGen) return;
          if (_scroll.hasClients) _lastSyncOffset = _scroll.offset;
          _programmaticTabScroll = false;
        });
      }
    }
  }

  bool _onUserScroll(UserScrollNotification notification) {
    if (notification.depth != 0) return false; // a sideways strip inside a section
    if (notification.direction != ScrollDirection.idle) _heldTab = null;
    return false;
  }

  /// Keeps the tapped section under the pinned bar while the sections above it still load.
  bool _holdTappedSection() {
    final index = _heldTab;
    if (index == null) return false;
    if (DateTime.now().isAfter(_heldUntil) || index >= _tabTypes.length) {
      _heldTab = null;
      return false;
    }
    if (_holdScheduled) return true;
    _holdScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _holdScheduled = false;
      if (!mounted || _heldTab != index || !_scroll.hasClients || _scroll.isAutoScrolling || _programmaticTabScroll) {
        return;
      }
      final delta = _visibleSectionOffset(index);
      if (delta == null || delta.abs() < 2) return;
      final position = _scroll.position;
      final target = (position.pixels + delta).clamp(position.minScrollExtent, position.maxScrollExtent);
      _scroll.jumpTo(target);
      _lastSyncOffset = target;
      if (_tabController.index != index) _tabController.index = index;
    });
    return true;
  }

  /// How far the section of tab [index] starts below the pinned bar while it is on screen.
  double? _visibleSectionOffset(int index) {
    if (index >= _tabTypes.length) return null;
    final box = _sectionKeys[_tabTypes[index]]?.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.attached || !box.hasSize) return null;
    final top = box.localToGlobal(Offset.zero).dy;
    if (!top.isFinite) return null;
    final screen = MediaQuery.sizeOf(context).height;
    final onScreen = top < screen && top + box.size.height > _pinnedExtent;
    return onScreen ? top - _pinnedExtent : null;
  }

  bool _onMetricsChanged(ScrollMetricsNotification notification) {
    if (notification.depth != 0) return false; // a sideways strip inside a section
    if (_holdTappedSection()) return false;
    if (_tabSyncScheduled || _programmaticTabScroll || _scroll.isAutoScrolling) return false;
    _tabSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _tabSyncScheduled = false;
      if (!mounted || _programmaticTabScroll || _scroll.isAutoScrolling) return;
      final index = _activeTabIndex();
      if (index != null && index != _tabController.index) _tabController.index = index;
    });
    return false;
  }

  // ---- Build -------------------------------------------------------------

  String get _title => _data.titleIn(_titleLang);

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    _pinnedExtent = top + AnilistDetailHeader.toolbarHeight + AnilistDetailHeader.tabBarHeight;
    final d = _data.detail;
    final fabLoading = d == null && _data.state == AnilistDetailLoadState.loading && _data.signedIn;
    return Scaffold(
      floatingActionButton: !_data.signedIn || (d == null && !fabLoading)
          ? null
          : ValueListenableBuilder<bool>(
              valueListenable: _fabExtended,
              builder: (context, extended, _) => buildAnilistDetailFab(
                loading: fabLoading,
                isAnime: _data.isAnime,
                entry: d?.entry,
                scoreFormat: d?.listOptions?.scoreFormat ?? AnilistScoreFormat.point10,
                extended: extended,
                onPressed: edit,
              ),
            ),
      floatingActionButtonAnimator: AnilistNoScalingAnimation(),
      body: RefreshIndicator(
        edgeOffset: _pinnedExtent,
        onRefresh: () => _load(force: true),
        child: NotificationListener<UserScrollNotification>(
          onNotification: _onUserScroll,
          child: NotificationListener<ScrollMetricsNotification>(
            onNotification: _onMetricsChanged,
            child: CustomScrollView(
              key: _listKey,
              controller: _scroll,
              slivers: [
                _appBar(context),
                ..._body(),
                SliverToBoxAdapter(child: SizedBox(height: 80 + MediaQuery.paddingOf(context).bottom)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  SliverAppBar _appBar(BuildContext context) => SliverAppBar(
        pinned: true,
        expandedHeight: AnilistDetailHeader.extent,
        toolbarHeight: AnilistDetailHeader.toolbarHeight,
        title: AnilistCollapsedTitle(title: _title),
        flexibleSpace: FlexibleSpaceBar(
          collapseMode: CollapseMode.pin,
          background: AnilistDetailHeader(
            data: _data,
            title: _title,
            titleLang: _titleLang,
            now: now(),
            onTitleLangChanged: (lang) => setState(() {
              _titleLang = lang;
              _langPicked = true;
            }),
            onMoreInfo: _data.hasContent ? _showMoreInfo : null,
            onRanking: (r) => openAnilistRanking(context, _data.detail!, r),
          ),
        ),
        bottom: _tabBar(),
        actions: _actions(context),
      );

  PreferredSizeWidget _tabBar() {
    if (!_data.hasContent || _tabTypes.isEmpty) {
      return const PreferredSize(
        preferredSize: Size(double.infinity, AnilistDetailHeader.tabBarHeight),
        child: SizedBox.shrink(),
      );
    }
    return TabBar(
      isScrollable: true,
      controller: _tabController,
      tabAlignment: TabAlignment.start,
      onTap: _scrollToTab,
      tabs: [for (final type in _tabTypes) Tab(text: anilistSectionLabel(type))],
    );
  }

  List<Widget> _actions(BuildContext context) {
    final s = S.current;
    final d = _data.detail;
    final scheme = Theme.of(context).colorScheme;
    return [
      IconButton(
        tooltip: s.Search,
        icon: const Icon(Icons.search),
        onPressed: () => _push<void>(const AnilistSearchPage()),
      ),
      if (d != null)
        IconButton(
          tooltip: d.isFavourite ? s.Alp_Remove_Favourite : s.Alp_Add_Favourite,
          icon:
              Icon(d.isFavourite ? Icons.favorite : Icons.favorite_border, color: d.isFavourite ? scheme.error : null),
          onPressed: _toggleFavourite,
        ),
      if (d != null)
        BookmarkButton(
          tracker: AccountType.anilist.name,
          kind: d.category == 'manga' ? BookmarkKind.manga : BookmarkKind.anime,
          id: d.id,
          title: _title,
          imageUrl: d.coverUrl,
          malId: d.malId,
        ),
      AppBarMenu(
        onShare: () => Share.share(_data.pageUrl),
        items: [
          AppBarMenuItem(label: s.Amp_Open_Anilist, icon: Icons.open_in_browser, onTap: () => openUrl(_data.pageUrl)),
          if (d != null)
            AppBarMenuItem(
              label: s.Amp_Copy_Title,
              icon: Icons.copy_rounded,
              onTap: () async {
                await Clipboard.setData(ClipboardData(text: _title));
                if (mounted) _snack(S.current.Amp_Copied);
              },
            ),
          if (d != null) AppBarMenuItem(label: s.Dh_More_Info, icon: Icons.info_outline, onTap: _showMoreInfo),
          AppBarMenuItem(
            label: s.Dh_Customize,
            icon: Icons.edit_note,
            onTap: () => showAnilistSectionsCustomizer(context),
          ),
        ],
      ),
    ];
  }

  Future<void> _showMoreInfo() => showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(S.current.Dh_More_Information),
          insetPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 24),
          contentPadding: const EdgeInsets.symmetric(vertical: 10),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(child: AnilistMoreInfo(data: _data, host: this)),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(S.current.Dh_Close)),
          ],
        ),
      );

  List<Widget> _body() {
    if (!_data.hasContent) {
      switch (_data.state) {
        case AnilistDetailLoadState.notFound:
          return [SliverToBoxAdapter(child: AnilistDetailMessage(S.current.Amp_Not_Found))];
        case AnilistDetailLoadState.failed:
          return [
            SliverToBoxAdapter(
              child: AnilistDetailMessage(S.current.Amp_Load_Failed, onRetry: _retry, retryLabel: S.current.Alp_Retry),
            ),
          ];
        case AnilistDetailLoadState.loading || AnilistDetailLoadState.loaded:
          return const [
            SliverToBoxAdapter(child: AnilistBlockSkeleton(height: 58)),
            SliverToBoxAdapter(child: AnilistBlockSkeleton(height: 180)),
          ];
      }
    }
    return [
      SliverList(
        delegate: SliverChildBuilderDelegate(
          (context, index) => _buildSection(index),
          childCount: _sections.length,
        ),
      ),
    ];
  }

  Widget _buildSection(int index) {
    final section = _sections[index];
    return wrapScrollTag(
      controller: _scroll,
      index: _tabTypes.indexOf(section.type),
      child: KeyedSubtree(
        key: _sectionKeys[section.type],
        child: AnilistSectionFrame(section: section, isFirst: index == 0),
      ),
    );
  }
}
