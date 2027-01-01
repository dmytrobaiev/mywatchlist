import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:mywatchlist/constants/constants.dart';
import 'package:mywatchlist/screens/MAL/detail/actions/detail_actions.dart';
import 'package:mywatchlist/screens/MAL/detail/actions/more_info_modal.dart';
import 'package:mywatchlist/screens/MAL/detail/detail_data.dart';
import 'package:mywatchlist/services/api/meta/meta_api.dart';
import 'package:mywatchlist/screens/MAL/detail/detail_edit_panel.dart';
import 'package:mywatchlist/widgets/user/edit/quick_edit_sheet.dart';
import 'package:mywatchlist/screens/MAL/detail/detail_error.dart';
import 'package:mywatchlist/screens/MAL/detail/detail_fab.dart';
import 'package:mywatchlist/screens/MAL/detail/detail_sections.dart';
import 'package:mywatchlist/screens/MAL/detail/header/detail_header.dart';
import 'package:mywatchlist/screens/MAL/detail/header/detail_title.dart';
import 'package:mywatchlist/screens/MAL/detail/header/next_episode.dart';
import 'package:mywatchlist/screens/MAL/detail/section_frame.dart';
import 'package:mywatchlist/screens/MAL/detail/sections/featured_section.dart' show FeaturedArticles;
import 'package:mywatchlist/screens/search/search_history.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_api.dart';
import 'package:mywatchlist/services/api/Tenrai/tenrai_api.dart';
import 'package:mywatchlist/services/api/Tenrai/tenrai_detail_supplement.dart';
import 'package:mywatchlist/services/api/Tenrai/tenrai_stack_hydrator.dart';
import 'package:mywatchlist/screens/MAL/detail/detail_memory.dart';
import 'package:mywatchlist/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/services/api/MAL/mal_api.dart';
import 'package:mywatchlist/user/accounts/provider/account_manager_singleton.dart';
import 'package:mywatchlist/services/api/mwl_api.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/user/user_manager.dart';
import 'package:mywatchlist/user/user_preference.dart';
import 'package:mywatchlist/widgets/MAL/content/media_platforms.dart' show ScheduleLinks;
import 'package:mywatchlist/widgets/MAL/content/synopsis_widget.dart';
import 'package:mywatchlist/widgets/common/slivers.dart';
import 'package:scroll_to_index/scroll_to_index.dart';

/// Anime / manga detail page (MyAnimeList data): collapsing header, tab bar
/// synced with the scroll position, the ordered sections of
/// [DetailSections] and the floating list editor.
class ContentDetailedScreen extends StatefulWidget {
  final Anime? node;
  final int? id;
  final String? heroTag;

  /// `anime` or `manga`.
  final String category;

  const ContentDetailedScreen({
    super.key,
    required this.node,
    this.id,
    this.category = "anime",
    this.heroTag,
  });

  @override
  State<ContentDetailedScreen> createState() => _ContentDetailedScreenState();
}

class _ContentDetailedScreenState extends State<ContentDetailedScreen>
    with TickerProviderStateMixin {
  final GlobalKey _listKey = GlobalKey();
  /// Height covered by the pinned app bar once collapsed (status bar,
  /// toolbar, tab bar), kept up to date by [build]. A tab tap puts its
  /// section right under it.
  double _pinnedExtent = DetailHeader.toolbarHeight + DetailHeader.tabBarHeight;

  late final AutoScrollController _scroll = AutoScrollController(
    viewportBoundaryGetter: () => Rect.fromLTRB(0, _pinnedExtent, 0, 0),
  );

  late DetailData _data;
  List<DetailSection> _sections = const [];
  List<TabType> _tabTypes = const [];
  late TabController _tabController;
  final Map<TabType, GlobalKey> _sectionKeys = {};

  StreamSubscription<List<TabType>>? _tabPrefSub;
  StreamSubscription<TitleLang>? _titlePrefSub;
  bool _tabSyncScheduled = false;
  bool _programmaticTabScroll = false;
  int _tabScrollGen = 0;
  double _lastSyncOffset = double.negativeInfinity;

  late TitleLang _titleLang;
  bool _showContentEdit = false;
  bool _crossTrackerEnabled = true;
  LiveListStatus? _liveStatus;
  bool _deletedOptimistically = false;
  bool _fabExtended = true;

  int get _id => (widget.node?.id ?? widget.id)!;

  @override
  void initState() {
    super.initState();
    final isAnime = widget.category != 'manga';
    final cachedArt = isAnime ? MetaApi.peekMalArt(_id) : null;
    _data = DetailData(
      id: _id,
      category: widget.category,
      node: widget.node,
      heroTag: widget.heroTag,
      art: cachedArt,
      artPending: isAnime && cachedArt == null,
    );
    _titleLang = Preferences.general.preferredTitle;
    _tabController = TabController(length: 0, vsync: this);
    // The only scroll listener of the page, registered once.
    _scroll.addListener(_onScroll);
    _tabPrefSub = Preferences.bloc?.stream
        .map((s) => s.content.visibleTabs(manga: _data.isManga))
        .distinct(listEquals)
        .listen((_) => _refreshSections());
    // The page follows the preferred title language when it changes.
    _titlePrefSub = Preferences.bloc?.stream
        .map((s) => s.general.preferredTitle)
        .distinct()
        .listen((lang) {
      if (mounted) setState(() => _titleLang = lang);
    });
    _recordVisit(widget.node);
    _loadCrossTrackerPref();
    _load();
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _tabPrefSub?.cancel();
    _titlePrefSub?.cancel();
    _scroll.dispose();
    _tabController.dispose();
    super.dispose();
  }

  // ---- Loading -----------------------------------------------------------

  void _load() {
    // A page opened again this session shows its details at once; MAL is asked again only
    // when they are old or the list entry changed since.
    final kept = DetailMemory.instance.read(widget.category, _id);
    if (kept != null) _showContent(kept);
    if (kept == null || !DetailMemory.instance.isFresh(widget.category, _id)) {
      _loadMal();
    } else {
      _checkListEntry(kept);
    }
    _loadHtml();
    if (_data.isAnime) {
      _loadVideos();
      _loadScheduleLinks();
      _loadArt();
      _loadThemes();
    }
  }

  Future<void> _loadThemes() async {
    final themes = await MetaApi.malThemes(_id);
    if (!mounted || themes == null || themes.isEmpty) return;
    _data = _data.copyWith(themes: themes);
    _refreshSections();
  }

  Future<void> _loadArt() async {
    final art = await MetaApi.malArt(_id);
    if (!mounted) return;
    final hasArt = art.logos.isNotEmpty || art.background != null;
    setState(() {
      _data = _data.copyWith(
        art: hasArt ? art : null,
        artPending: false,
      );
    });
  }

  void _retry() {
    setState(() => _data = _data.copyWith(state: DetailLoadState.loading));
    _load();
  }

  Future<void> _loadMal() async {
    try {
      final content = _data.isManga
          ? await MalApi().getMangaDetails(_id)
          : await MalApi().getAnimeDetails(_id);
      if (!mounted) return;
      DetailMemory.instance.write(widget.category, _id, content);
      final first = !_data.hasContent;
      _deletedOptimistically = false;
      _data = _data.copyWith(content: content, state: DetailLoadState.loaded);
      if (first) _afterContent(content);
    } catch (e) {
      debugPrint('Error loading MAL details for $_id: $e');
      if (!mounted) return;
      // A failed refresh after an edit keeps the details already shown.
      if (!_data.hasContent) {
        _data = _data.copyWith(state: DetailLoadState.failed, error: e);
      }
    }
    _refreshSections();
  }

  /// Kept details shown: asks MAL for the list entry alone, which may have changed on another
  /// device (completed from a TV app); the details are read again only when it did.
  Future<void> _checkListEntry(MalAnime kept) async {
    if (AccountManagerSingleton().selectedAcc != AccountType.myanimelist) return;
    try {
      final entry = await MalApi().getListEntry(_data.isManga ? 'manga' : 'anime', _id);
      if (!mounted) return;
      if (DetailMemory.entryChanged(kept.myListStatus, entry)) _loadMal();
    } catch (_) {
      // Offline or MAL down: the kept details stay.
    }
  }

  /// Shows kept details (from [DetailMemory]) before MAL answers.
  void _showContent(MalAnime content) {
    _data = _data.copyWith(content: content, state: DetailLoadState.loaded);
    _afterContent(content);
    _refreshSections();
  }

  /// What follows the first details shown: the visit, the next episode and the featured
  /// articles.
  void _afterContent(MalAnime content) {
    _recordVisit(Anime(
      id: _id,
      title: content.title,
      imageUrl: content.mainPicture?.large ?? content.mainPicture?.medium ?? '',
      score: content.mean ?? 0.0,
      members: content.numListUsers ?? 0,
      alternativeTitles: content.alternativeTitles,
    ));
    _loadNextEpisode(content.status);
    _loadFeatured(content.title);
  }

  /// The MAL page first (characters, staff, adaptations, interest stacks with their
  /// covers, official links); Tenrai adds only the full cast lists the page cuts short, and
  /// its `/full` and `/stacks` are asked only when the page did not give them.
  Future<void> _loadHtml() async {
    final castFuture = TenraiDetailSupplement.fetchCast(category: widget.category, id: _id)
        .catchError((Object _) => const <String, dynamic>{});
    Map<String, dynamic>? html;
    try {
      html = await MwlApi.i.getAnimeDetailedHtml(widget.category, _id);
    } catch (e) {
      debugPrint('Error loading HTML details for $_id: $e');
    }
    if (!mounted) return;

    if (html != null) {
      _data = _data.copyWith(html: html);
      _refreshSections();
      final stacks = html['interestStacks'];
      if (stacks is! List || stacks.isEmpty) unawaited(_loadInterestStacks());
      final cast = await castFuture;
      if (!mounted || cast.isEmpty) return;
      final current = _data.html ?? html;
      final merged = mergeDetailHtml(cast, current);
      final kept = current['interestStacks'];
      if (kept is List && kept.isNotEmpty) merged['interestStacks'] = kept;
      _data = _data.copyWith(html: merged);
      _refreshSections();
      return;
    }

    // The MAL page did not answer: Tenrai's supplement and stacks instead.
    unawaited(_loadInterestStacks());
    await _loadSupplement();
  }

  /// Tenrai's detail supplement (`/full`, `/characters`, `/staff`); laid under the MAL page
  /// [over] when there is one (its links and lists win where they have more).
  Future<void> _loadSupplement({Map<String, dynamic>? over}) async {
    Map<String, dynamic>? supplement;
    try {
      supplement = await TenraiDetailSupplement.fetch(category: widget.category, id: _id);
    } catch (e) {
      debugPrint('Tenrai detail supplement for $_id failed: $e');
    }
    if (!mounted || supplement == null) return;
    final merged = over == null ? Map<String, dynamic>.from(supplement) : mergeDetailHtml(supplement, over);
    final stacks = _data.html?['interestStacks'];
    if (stacks is List && stacks.isNotEmpty) merged['interestStacks'] = stacks;
    _data = _data.copyWith(html: merged);
    _refreshSections();
  }

  Future<void> _loadInterestStacks() async {
    try {
      final res = widget.category == 'manga'
          ? await TenraiApi().getMangaStacks(_id)
          : await TenraiApi().getAnimeStacks(_id);
      final stacks = interestStacksFromTenrai(res);
      if (!mounted || stacks.isEmpty) return;
      final merged = Map<String, dynamic>.from(_data.html ?? const {});
      merged['interestStacks'] = [for (final s in stacks) s.toJson()];
      _data = _data.copyWith(html: merged);
      _refreshSections();
    } catch (e) {
      debugPrint('Error loading Tenrai interest stacks for $_id: $e');
    }
  }

  Future<void> _loadScheduleLinks() async {
    final links = await ScheduleLinks.forMalId(_id);
    if (!mounted || links == null) return;
    _data = _data.copyWith(scheduleLinks: links);
    _refreshSections();
  }

  Future<void> _loadVideos() async {
    try {
      final videos = await JikanApi().getAnimeVideos(_id);
      if (!mounted) return;
      _data = _data.copyWith(videos: videos);
      _refreshSections();
    } catch (e) {
      debugPrint('Error loading Jikan videos for $_id: $e');
    }
  }

  /// Featured articles, loaded here too so a title without any loses its
  /// whole section (title row and tab) even before the section is built.
  /// A failure is left to the section, which shows its error with Retry.
  Future<void> _loadFeatured(String? title) async {
    try {
      final result = await FeaturedArticles.load(_id, _data.category, title ?? _data.title);
      if (mounted && result.featuredArticles.isEmpty) _refreshSections();
    } catch (_) {}
  }

  /// Countdown of an airing or upcoming anime (LiveChart / AniList schedule); once per page.
  Future<void> _loadNextEpisode(String? status) async {
    final hasCountdown =
        status == 'currently_airing' || status == 'not_yet_aired';
    if (!_data.isAnime || !hasCountdown || _data.nextEpisode != null) {
      return;
    }
    final next = await NextEpisodes.forMalId(_id);
    if (!mounted || next == null) return;
    setState(() => _data = _data.copyWith(nextEpisode: next));
  }

  void _recordVisit(Anime? anime) {
    if (anime == null) return;
    if (_data.isManga) {
      SearchHistory.instance.addRecentManga(anime);
    } else {
      SearchHistory.instance.addRecentAnime(anime);
    }
  }

  Future<void> _loadCrossTrackerPref() async {
    final enabled = await UserPreference().getCrossTrackerEnabled();
    if (mounted) setState(() => _crossTrackerEnabled = enabled);
  }

  bool get _hasOtherTrackers => UserManager.instance.authenticatedTrackers
      .any((t) => t != AccountType.myanimelist);

  // ---- Sections and tab sync ---------------------------------------------

  /// Rebuilds the section list from the current data and the saved order.
  /// The tab controller is replaced only when the tab list changes, keeping
  /// the selected section; the old one is disposed after the frame that
  /// stops using it.
  void _refreshSections() {
    if (!mounted) return;
    final sections = DetailSections.build(_data);
    final tabs = [for (final s in sections) if (s.isTab) s.type];
    if (!listEquals(tabs, _tabTypes)) {
      final old = _tabController;
      final selected = _tabTypes.isEmpty ? null : _tabTypes[old.index];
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
    // Sections arrive one after the other: once laid out, the tab follows the
    // section actually on screen (the synopsis at the top), not the one that
    // was selected in the previous tab list.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _programmaticTabScroll || _scroll.isAutoScrolling) return;
      final index = _activeTabIndex();
      if (index != null && index != _tabController.index) {
        _tabController.index = index;
      }
    });
  }

  void _onScroll() {
    final position = _scroll.position;
    final offset = position.pixels;
    if (_fabExtended && offset > 56) {
      setState(() => _fabExtended = false);
    } else if (!_fabExtended && offset <= 24) {
      setState(() => _fabExtended = true);
    }

    // Tab sync: at most once per frame, after a real move, never while a tab
    // tap is scrolling to its section.
    if (_tabSyncScheduled || _programmaticTabScroll || _scroll.isAutoScrolling) {
      return;
    }
    if ((position.pixels - _lastSyncOffset).abs() < 24) return;
    _tabSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _tabSyncScheduled = false;
      if (!mounted || _programmaticTabScroll || _scroll.isAutoScrolling) return;
      _lastSyncOffset = _scroll.hasClients ? _scroll.offset : 0;
      final index = _activeTabIndex();
      if (index != null && index != _tabController.index) {
        _tabController.animateTo(index);
      }
    });
  }

  /// Tab whose section sits right under the pinned header bar, matching the
  /// [AutoScrollPosition.begin] alignment used by [_scrollToTab].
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
      final box = _sectionKeys[_tabTypes[i]]?.currentContext?.findRenderObject()
          as RenderBox?;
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
    if (position.maxScrollExtent > 0 &&
        position.pixels >= position.maxScrollExtent - 2 &&
        lastVisible != null) {
      return lastVisible;
    }
    return lastAboveAnchor ?? firstVisible;
  }

  // ---- Build -------------------------------------------------------------

  String get _title => resolveDetailTitle(_data, _titleLang);

  /// Scrolls to the section of tab [index], its top right under the pinned
  /// bar. Holds a programmatic-scroll lock across the completion frame so
  /// `scroll_to_index`'s synchronous `notifyListeners()` cannot race and
  /// snap the active tab to a neighbouring section.
  Future<void> _scrollToTab(int index) async {
    if (index < 0 || index >= _tabController.length) return;
    final gen = ++_tabScrollGen;
    _programmaticTabScroll = true;
    _heldTab = index;
    _heldUntil = DateTime.now().add(const Duration(seconds: 8));
    if (_tabController.index != index) {
      _tabController.animateTo(index);
    }
    try {
      // A section already laid out (on screen or close) is reached with one direct move;
      // scroll_to_index would jump away and come back.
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
      // Then align on what is really on screen: sections above can still grow, scroll_to_index
      // stops close to the target, and near the end the list only knows an estimate of its
      // length (the target is clamped short until the last sections are built). Only an
      // on-screen measure is trusted: a stale one sent the page to the bottom.
      for (var attempt = 0; attempt < 10; attempt++) {
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted || gen != _tabScrollGen || !_scroll.hasClients) break;
        final delta = _visibleSectionOffset(index);
        if (delta == null) {
          await _scroll.scrollToIndex(
            index,
            preferPosition: AutoScrollPosition.begin,
            duration: const Duration(milliseconds: 120),
          );
          continue;
        }
        if (delta.abs() < 2) break;
        final position = _scroll.position;
        final target = (position.pixels + delta).clamp(position.minScrollExtent, position.maxScrollExtent);
        if ((target - position.pixels).abs() < 2) {
          // Clamped: the real end of the page, or an estimate that grows next frame.
          if (attempt >= 3) break;
          continue;
        }
        await _scroll.animateTo(target, duration: const Duration(milliseconds: 150), curve: Curves.easeOut);
      }
    } finally {
      if (mounted && gen == _tabScrollGen) {
        if (_scroll.hasClients) {
          _lastSyncOffset = _scroll.offset;
        }
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || gen != _tabScrollGen) return;
          if (_scroll.hasClients) {
            _lastSyncOffset = _scroll.offset;
          }
          _programmaticTabScroll = false;
        });
      }
    }
  }

  /// Tab the user tapped, kept under the pinned bar while the sections above it
  /// still load (their height changes after the jump), until [_heldUntil] or
  /// the user scrolls.
  int? _heldTab;
  DateTime _heldUntil = DateTime.fromMillisecondsSinceEpoch(0);
  bool _holdScheduled = false;

  bool _onUserScroll(UserScrollNotification notification) {
    if (notification.direction != ScrollDirection.idle) _heldTab = null;
    return false;
  }

  /// Moves the list so the held section stays right under the pinned bar;
  /// true while a section is held.
  bool _holdTappedSection() {
    final index = _heldTab;
    if (index == null) return false;
    if (DateTime.now().isAfter(_heldUntil) || index >= _tabTypes.length) {
      _heldTab = null;
      return false;
    }
    // One correction per frame: several size changes in the same frame measured the same
    // old position and each moved the page again, overshooting to the bottom.
    if (_holdScheduled) return true;
    _holdScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _holdScheduled = false;
      // While the tap's own scroll runs, it aligns the section itself.
      if (!mounted ||
          _heldTab != index ||
          !_scroll.hasClients ||
          _scroll.isAutoScrolling ||
          _programmaticTabScroll) {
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

  /// How far the section of tab [index] starts below the pinned bar (negative: above it)
  /// when it is on screen right now (some of it between the pinned bar and the bottom of
  /// the screen), else null: positions of sections off screen can be stale.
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



  /// The page grew or shrank (a section got its data, pictures were laid
  /// out): the selected tab follows the section on screen again.
  bool _onMetricsChanged(ScrollMetricsNotification notification) {
    if (_holdTappedSection()) return false;
    if (_tabSyncScheduled || _programmaticTabScroll || _scroll.isAutoScrolling) return false;
    _tabSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _tabSyncScheduled = false;
      if (!mounted || _programmaticTabScroll || _scroll.isAutoScrolling) return;
      final index = _activeTabIndex();
      if (index != null && index != _tabController.index) {
        _tabController.index = index;
      }
    });
    return false;
  }

  @override
  Widget build(BuildContext context) {
    _pinnedExtent = MediaQuery.paddingOf(context).top +
        DetailHeader.toolbarHeight +
        DetailHeader.tabBarHeight;
    return Scaffold(
      floatingActionButton: buildDetailFab(
        data: _data,
        editOpen: _showContentEdit,
        extended: _fabExtended,
        liveStatus: _liveStatus?.status,
        liveScore: _liveStatus?.score,
        deletedOptimistically: _deletedOptimistically,
        onPressed: _openEditSheet,
      ),
      floatingActionButtonAnimator: NoScalingAnimation(),
      body: NotificationListener<UserScrollNotification>(
        onNotification: _onUserScroll,
        child: NotificationListener<ScrollMetricsNotification>(
          onNotification: _onMetricsChanged,
          child: CustomScrollView(
            key: _listKey,
            controller: _scroll,
            slivers: [
              _appBar(context),
              _body(),
              const SliverWrapper(SizedBox(height: 80)),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openEditSheet() async {
    if (!_data.hasContent || _showContentEdit) return;
    setState(() => _showContentEdit = true);
    final previousLive = _liveStatus;
    final previousDeleted = _deletedOptimistically;
    Future<void>? optimisticDeleteCommit;
    try {
      await showQuickEditModalSheet<void>(
        context: context,
        builder: (sheetContext, scrollController, controls) => DetailEditPanel(
          data: _data,
          showCrossTracker: _crossTrackerEnabled && _hasOtherTrackers,
          live: _liveStatus,
          deletedOptimistically: _deletedOptimistically,
          scrollController: scrollController,
          sheetControls: controls,
          onUpdate: (success) {
            if (success) _loadMal();
          },
          onLiveStatus: (live) {
            if (mounted) {
              setState(() {
                _deletedOptimistically = false;
                _liveStatus = live;
              });
            }
          },
          onSaveRollback: () {
            if (mounted) {
              setState(() {
                _deletedOptimistically = previousDeleted;
                _liveStatus = previousLive;
              });
            }
          },
          onOptimisticDelete: (commit) {
            optimisticDeleteCommit = commit;
            unawaited(commit.then((_) {
              if (mounted) _loadMal();
            }).catchError((Object _) {}));
          },
          onDeleteRollback: () {
            if (mounted) {
              setState(() {
                _deletedOptimistically = previousDeleted;
                _liveStatus = previousLive;
              });
            }
          },
          onDelete: () {
            DetailMemory.instance.evict(widget.category, _id);
            if (mounted) {
              setState(() {
                _deletedOptimistically = true;
                _liveStatus = null;
              });
              if (optimisticDeleteCommit == null) {
                _loadMal();
              }
            }
            controls.dismiss();
          },
          onClose: controls.dismiss,
        ),
      );
    } finally {
      if (mounted) setState(() => _showContentEdit = false);
    }
  }

  SliverAppBar _appBar(BuildContext context) {
    return SliverAppBar(
      pinned: true,
      expandedHeight: DetailHeader.extentFor(_data),
      toolbarHeight: DetailHeader.toolbarHeight,
      title: DetailCollapsedTitle(title: _title),
      flexibleSpace: FlexibleSpaceBar(
        collapseMode: CollapseMode.pin,
        background: DetailHeader(
          data: _data,
          title: _title,
          titleLang: _titleLang,
          onTitleLangChanged: (lang) => setState(() => _titleLang = lang),
          onMoreInfo: _data.hasContent
              ? () => showMoreInfoModal(context, _data)
              : null,
        ),
      ),
      bottom: _tabBar(),
      actions: buildDetailActions(context, _data),
    );
  }

  PreferredSizeWidget _tabBar() {
    if (!_data.hasContent) {
      return PreferredSize(
        preferredSize: const Size(double.infinity, DetailHeader.tabBarHeight),
        child: const SizedBox.shrink(),
      );
    }
    return TabBar(
      isScrollable: true,
      controller: _tabController,
      tabAlignment: TabAlignment.start,
      onTap: _scrollToTab,
      tabs: [for (final type in _tabTypes) Tab(text: detailTabLabel(type))],
    );
  }

  Widget _body() {
    if (!_data.hasContent) {
      if (_data.state == DetailLoadState.failed) {
        return SliverToBoxAdapter(
          child: DetailErrorView(error: _data.error, onRetry: _retry),
        );
      }
      return const SliverWrapper(SysonpsisWidget());
    }
    return SliverList(
      delegate: SliverChildBuilderDelegate(
        (context, index) => _buildSection(index),
        childCount: _sections.length,
      ),
    );
  }

  Widget _buildSection(int index) {
    final section = _sections[index];
    final frame = DetailSectionFrame(section: section, isFirst: index == 0);
    if (!section.isTab) return frame;
    return wrapScrollTag(
      controller: _scroll,
      index: _tabTypes.indexOf(section.type),
      child: KeyedSubtree(key: _sectionKeys[section.type], child: frame),
    );
  }
}

/// Fades the detail title into the pinned AppBar as soon as the collapsing
/// header snaps down to the tab bar (regardless of which tab is active).
@visibleForTesting
class DetailCollapsedTitle extends StatelessWidget {
  final String title;

  const DetailCollapsedTitle({super.key, required this.title});

  @override
  Widget build(BuildContext context) {
    final settings =
        context.dependOnInheritedWidgetOfExactType<FlexibleSpaceBarSettings>();
    final collapsed =
        settings != null && settings.currentExtent <= settings.minExtent + 12.0;
    return AnimatedOpacity(
      opacity: collapsed ? 1.0 : 0.0,
      duration: const Duration(milliseconds: 180),
      child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
  }
}

/// Lays MAL's scraped page over Tenrai's detail supplement: the links (official
/// icons and categories) always come from MAL, and every other list keeps the
/// side that has more (Tenrai's longer staff, MAL's characters or adaptations
/// when Tenrai's request came back empty). Fields only MAL has are added.
@visibleForTesting
Map<String, dynamic> mergeDetailHtml(Map<String, dynamic> supplement, Map<String, dynamic> html) {
  const malLinks = {'streamingPlatforms', 'availableAt', 'resources'};
  final merged = Map<String, dynamic>.from(supplement);
  html.forEach((key, value) {
    if (key == 'interestStacks') return;
    final mine = merged[key];
    if (value is List) {
      if (value.isEmpty) return;
      if (malLinks.contains(key) || mine is! List || value.length > mine.length) merged[key] = value;
    } else if (value != null && (mine == null || (mine is String && mine.isEmpty))) {
      merged[key] = value;
    }
  });
  return merged;
}
