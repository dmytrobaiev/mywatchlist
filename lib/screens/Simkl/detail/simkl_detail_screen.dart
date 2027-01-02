import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:mywatchlist/cache/bookmarks.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType, TitleLang, wrapScrollTag;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Simkl/simkl_search_all_page.dart';
import 'package:mywatchlist/screens/Simkl/detail/header/simkl_detail_header.dart';
import 'package:mywatchlist/screens/Simkl/detail/sections/simkl_episodes_sections.dart' show simklEpisodeWatched;
import 'package:mywatchlist/screens/Simkl/detail/sections/simkl_community_sections.dart' show simklReviews;
import 'package:mywatchlist/screens/Simkl/detail/sections/simkl_info_sections.dart' show SimklMoreInfo;
import 'package:mywatchlist/screens/Simkl/detail/simkl_detail_data.dart';
import 'package:mywatchlist/screens/Simkl/detail/simkl_detail_host.dart';
import 'package:mywatchlist/screens/Simkl/detail/simkl_detail_parts.dart';
import 'package:mywatchlist/screens/Simkl/detail/simkl_detail_sections.dart';
import 'package:mywatchlist/screens/Simkl/detail/simkl_section_prefs.dart';
import 'package:mywatchlist/screens/Simkl/person/simkl_person_routes.dart';
import 'package:mywatchlist/screens/Simkl/relations/simkl_relations_routes.dart';
import 'package:mywatchlist/screens/Simkl/detail/simkl_title_episode_sheet.dart';
import 'package:mywatchlist/screens/Simkl/seasons/simkl_seasons_routes.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_detail_models.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_detail_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_list_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_relations_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_title_language.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_client.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_lookup.dart';
import 'package:mywatchlist/user/base_user.dart' show AuthStatus;
import 'package:mywatchlist/user/user_simkl_v2.dart';
import 'package:mywatchlist/utils/web_launcher.dart' show launchWebView;
import 'package:mywatchlist/widgets/Simkl/media/simkl_media_lists.dart';
import 'package:mywatchlist/widgets/Simkl/media/simkl_media_sections.dart'
    show SimklBlockSkeleton, SimklCommentTile, SimklMemoTile, SimklReviewCard, simklPagePadding;
import 'package:mywatchlist/widgets/Simkl/person/simkl_person_widgets.dart' show SimklPersonMessage;
import 'package:mywatchlist/widgets/Simkl/simkl_edit_sheet.dart';
import 'package:mywatchlist/widgets/bookmarks/bookmark_button.dart';
import 'package:mywatchlist/widgets/bookmarks/bookmark_opener.dart' show simklBookmarkId;
import 'package:mywatchlist/widgets/common/app_bar_menu.dart';
import 'package:mywatchlist/widgets/common/tracker_youtube_player.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:mywatchlist/widgets/user/list/user_list_adapter.dart';
import 'package:scroll_to_index/scroll_to_index.dart';
import 'package:share_plus/share_plus.dart';

/// The Simkl title page (movie, TV show, anime) on the MAL page's layout: collapsing header,
/// tab bar synced with the scroll position, the user's ordered sections and the list button.
///
/// Data: Simkl (API record and episodes, simkl.com's page and sub-pages) and TMDB through the
/// metadata API (`/tmdb/movie|tv/{id}` and `/art/simkl/{id}`), never MAL, Jikan or AniList.
/// Every source is kept for the session: a page opened again shows at once and asks again only
/// for the user's list entry (and what had expired). Nothing is written to Simkl except on the
/// user's own action.
class SimklDetailScreen extends StatefulWidget {
  final int simklId;
  final SimklKind kind;
  final String? slug;

  /// Shown while the record loads (the tile that was tapped).
  final String? title;
  final String? posterUrl;
  final String? heroTag;

  /// Test seams (null: the shared ones).
  final SimklDetailService? service;
  final SimklListService? listService;
  final SimklTmdbClient? tmdbClient;
  final SimklTmdbLookup? lookup;
  final DateTime Function()? clock;

  /// Read the profile's title language before the record (tests skip it).
  final bool readTitleLanguage;

  const SimklDetailScreen({
    super.key,
    required this.simklId,
    this.kind = SimklKind.anime,
    this.slug,
    this.title,
    this.posterUrl,
    this.heroTag,
    this.service,
    this.listService,
    this.tmdbClient,
    this.lookup,
    this.clock,
    this.readTitleLanguage = true,
  });

  @override
  State<SimklDetailScreen> createState() => _SimklDetailScreenState();
}

class _SimklDetailScreenState extends State<SimklDetailScreen> with TickerProviderStateMixin implements SimklDetailHost {
  final GlobalKey _listKey = GlobalKey();
  double _pinnedExtent = SimklDetailHeader.toolbarHeight + SimklDetailHeader.tabBarHeight;
  late final AutoScrollController _scroll = AutoScrollController(
    viewportBoundaryGetter: () => Rect.fromLTRB(0, _pinnedExtent, 0, 0),
  );

  late SimklDetailData _data;
  List<SimklDetailSection> _sections = const [];
  List<SimklSectionType> _tabTypes = const [];
  late TabController _tabController;
  final Map<SimklSectionType, GlobalKey> _sectionKeys = {};

  bool _tabSyncScheduled = false;
  bool _programmaticTabScroll = false;
  int _tabScrollGen = 0;
  double _lastSyncOffset = double.negativeInfinity;
  int? _heldTab;
  DateTime _heldUntil = DateTime.fromMillisecondsSinceEpoch(0);
  bool _holdScheduled = false;

  TitleLang? _titleLang;
  bool _langPicked = false;
  final ValueNotifier<bool> _fabExtended = ValueNotifier(true);
  bool _refreshScheduled = false;

  /// Bumped by a pull to refresh: the Forums blocks load again ([forumsGeneration]).
  int _forumsGeneration = 0;
  bool _editing = false;
  bool _marking = false;
  bool _checkingIn = false;

  @override
  late final SimklDetailService service = widget.service ?? SimklDetailService.instance;
  @override
  late final SimklTmdbClient tmdbClient = widget.tmdbClient ?? SimklTmdbClient.instance;

  SimklKind get _kind => widget.kind;
  SimklListService get _lists => widget.listService ?? SimklListService.of(_kind);
  bool get _signedIn => UserSimklV2.instance.getStatus() == AuthStatus.AUTHENTICATED;

  @override
  DateTime now() => widget.clock?.call() ?? DateTime.now();

  @override
  bool get marking => _marking;
  @override
  bool get checkingIn => _checkingIn;
  @override
  int get forumsGeneration => _forumsGeneration;

  @override
  SimklNextToWatch? nextToWatch(int simklId) => _data.listKnown ? _lists.nextToWatch(simklId) : null;

  @override
  void initState() {
    super.initState();
    final id = widget.simklId;
    final title = service.peek<SimklTitle>(SimklDetailService.titleKey(id, _kind));
    final page = service.peek<SimklTitlePage>(SimklDetailService.pageKey(id, _kind));
    final art = tmdbClient.peekArt(id);
    _data = SimklDetailData(
      simklId: id,
      kind: _kind,
      slug: widget.slug,
      fallbackTitle: widget.title,
      fallbackPoster: widget.posterUrl,
      heroTag: widget.heroTag,
      title: title,
      state: title == null ? SimklDetailLoadState.loading : SimklDetailLoadState.loaded,
      episodes: service.peek<List<SimklEpisode>>(SimklDetailService.episodesKey(id, _kind)),
      page: page,
      pageLoading: page == null,
      art: art,
      artPending: art == null,
      signedIn: _signedIn,
      country: WidgetsBinding.instance.platformDispatcher.locale.countryCode?.toUpperCase() ?? 'US',
      language: tmdbClient.language,
    );
    if (title != null) _withTmdbPeek();
    _pickLang();
    _tabController = TabController(length: 0, vsync: this);
    _scroll.addListener(_onScroll);
    SimklSectionPrefs.instance.sections.addListener(_refreshSections);
    unawaited(SimklSectionPrefs.instance.load());
    _load();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshSections());
  }

  @override
  void dispose() {
    SimklSectionPrefs.instance.sections.removeListener(_refreshSections);
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    _tabController.dispose();
    _fabExtended.dispose();
    super.dispose();
  }

  // ---- Loading -----------------------------------------------------------

  void _withTmdbPeek() {
    final target = _data.tmdbTarget;
    if (target == null) return;
    final known = tmdbClient.peekTitle(target);
    if (known != null) _data = _data.copyWith(tmdb: known, tmdbPending: false);
  }

  void _pickLang() {
    if (_langPicked || !_data.hasContent) return;
    _titleLang = _data.initialLang;
    _langPicked = _data.tmdbTarget == null || _data.tmdb != null;
  }

  /// Keeps [data]; the answers that arrive before the next frame share one rebuild.
  void _update(SimklDetailData data) {
    if (!mounted) return;
    _data = data;
    _pickLang();
    if (_refreshScheduled) return;
    _refreshScheduled = true;
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      _refreshScheduled = false;
      _refreshSections();
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  Future<void> _load({bool force = false}) async {
    final id = widget.simklId;
    if (force) {
      service.invalidate(id);
      _lists.invalidate();
      _forumsGeneration++;
    }
    // Only the record is parsed with the profile's title language: the other sources start
    // at once.
    final language = widget.readTitleLanguage && _signedIn && widget.service == null
        ? SimklTitlePreference.ensureLoaded().catchError((Object _) {})
        : null;
    final record = language == null
        ? service.title(id, kind: _kind, force: force)
        : language.then((_) => service.title(id, kind: _kind, force: force));
    unawaited(_loadEpisodes(record, force));
    final slug = widget.slug != null ? Future.value(widget.slug) : record.then((t) => t.slug, onError: (Object _) => null);
    unawaited(_loadPage(slug, force));
    unawaited(_loadArt(force: force));
    unawaited(_loadListEntry(force: force));
    try {
      final t = await record;
      _update(_data.copyWith(title: t, state: SimklDetailLoadState.loaded));
      unawaited(_loadTmdb(force: force));
    } on SimklTitleNotFound {
      if (_data.title == null) _update(_data.copyWith(state: SimklDetailLoadState.notFound));
    } catch (e) {
      if (_data.title == null) _update(_data.copyWith(state: SimklDetailLoadState.failed, error: e));
    }
  }

  /// The episodes, once the record says the title has some: a movie, or an anime of type
  /// movie, has none to ask for.
  Future<void> _loadEpisodes(Future<SimklTitle> record, bool force) async {
    final id = widget.simklId;
    final SimklTitle title;
    try {
      title = await record;
    } catch (_) {
      return; // the page shows the error
    }
    if (title.animeType?.toLowerCase() == 'movie') {
      _update(_data.copyWith(episodes: const []));
      return;
    }
    try {
      final episodes = await service.episodes(id, kind: _kind, force: force);
      _update(_data.copyWith(episodes: episodes));
    } catch (_) {
      _update(_data.copyWith(episodes: const []));
    }
  }

  Future<void> _loadTmdb({bool force = false}) async {
    final target = _data.tmdbTarget;
    if (target == null) {
      _update(_data.copyWith(tmdbPending: false));
      return;
    }
    if (_data.tmdb == null) _data = _data.copyWith(tmdbPending: true);
    final tm = await tmdbClient.title(target, force: force);
    _update(_data.copyWith(tmdb: tm ?? _data.tmdb, tmdbPending: false));
  }

  Future<void> _loadArt({bool force = false}) async {
    if (_data.art != null && !force) return;
    final art = await tmdbClient.art(widget.simklId, force: force);
    final has = art.logos.isNotEmpty || art.background != null;
    _update(_data.copyWith(art: has ? art : null, artPending: false));
  }

  Future<void> _loadPage(Future<String?> slug, bool force) async {
    try {
      final s = await slug;
      final page = await service.page(widget.simklId, s, kind: _kind, force: force);
      _update(_data.copyWith(page: page, pageLoading: false));
    } catch (e) {
      // Cloudflare challenge or network: the scraped sections are simply not shown.
      if (kDebugMode) debugPrint('Simkl page of ${widget.simklId} not read: $e');
      _update(_data.copyWith(pageLoading: false));
    }
  }

  Future<void> _loadListEntry({bool force = false}) async {
    if (!_signedIn) return;
    try {
      final list = await _lists.entries(force: force);
      _update(_data.copyWith(
        entry: list.where((e) => e.id == widget.simklId).firstOrNull,
        byId: {for (final e in list) e.id: e},
        listKnown: true,
      ));
    } catch (_) {
      // Dead session or network: no list button rather than a wrong one.
    }
  }

  void _retry() {
    _update(_data.copyWith(state: SimklDetailLoadState.loading));
    _load(force: true);
  }

  // ---- Host --------------------------------------------------------------

  Future<void> _push(Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  /// Opens a linked title; back from it, the list is read again so that the cards show what
  /// was changed on its page (a cheap check when nothing was).
  @override
  Future<void> openTitle(SimklLinkedTitle item) async {
    final kind = item.kind ?? _kind;
    await _push(SimklDetailScreen(
      simklId: item.simklId,
      kind: kind,
      slug: item.slug,
      title: item.title,
      posterUrl: item.posterUrl,
      service: widget.service,
      listService: kind == _kind ? widget.listService : null,
      tmdbClient: widget.tmdbClient,
      lookup: widget.lookup,
      clock: widget.clock,
      readTitleLanguage: widget.readTitleLanguage,
    ));
    if (mounted && kind == _kind) await _loadListEntry();
  }

  @override
  void openTmdbTitle(int tmdbId, {required bool isTv}) =>
      unawaited(openSimklTmdbTitle(context, tmdbId: tmdbId, isTv: isTv, lookup: widget.lookup));

  @override
  void openPerson(int tmdbPersonId, String name) =>
      unawaited(openSimklPerson(context, tmdbPersonId, name: name, client: widget.tmdbClient, lookup: widget.lookup));

  @override
  void openFullCast() {
    final target = _data.tmdbTarget;
    if (target == null) return;
    unawaited(openSimklFullCast(context, target.id,
        isTv: target.isTv, title: _title, client: widget.tmdbClient, lookup: widget.lookup));
  }

  @override
  void openSeasons() {
    final target = _data.tmdbTarget;
    if (target == null || !target.isTv) return;
    unawaited(openSimklSeasons(context,
            tmdbTvId: target.id, simklId: widget.simklId, title: _title, kind: widget.kind)
        .then(_keepSeasonMarks));
  }

  /// The list entry the seasons screens wrote (episodes marked there), null when nothing was
  /// written: the page shows the new progress at once.
  void _keepSeasonMarks(ListEntryView? saved) {
    if (saved == null || !mounted) return;
    _update(_data.copyWith(byId: {..._data.byId, saved.id: saved}));
  }

  @override
  void openSeason(int number) {
    final target = _data.tmdbTarget;
    if (target == null || !target.isTv) return;
    unawaited(openSimklSeason(context,
            tmdbTvId: target.id, seasonNumber: number, simklId: widget.simklId, title: _title, kind: widget.kind)
        .then(_keepSeasonMarks));
  }

  @override
  Future<void> openWatchOrder() => openSimklWatchOrder(context, simklId: widget.simklId, kind: _kind, title: _title);

  @override
  int? watchOrderCount() => SimklRelationsService.instance.peek(widget.simklId, _kind)?.orderFor(_kind).totalCount;

  @override
  void openUrl(String url, {bool external = false}) =>
      unawaited(launchWebView(url, context: context, external: external));

  @override
  void playVideo(String url) => unawaited(playTrackerTrailer(
        context,
        url: url,
        tracker: AccountType.simkl,
        outside: () => launchWebView(url, context: context, external: true),
      ));

  bool _openingEpisode = false;

  /// A show's episode opens TMDB's episode sheet (guest stars, crew, marks); an anime's, or one
  /// TMDB does not have, opens the Simkl sheet (the API's episode, then its simkl.com page).
  @override
  void openEpisode(SimklEpisode e) {
    if (_openingEpisode) return;
    _openingEpisode = true;
    unawaited(_openEpisode(e).whenComplete(() => _openingEpisode = false));
  }

  Future<void> _openEpisode(SimklEpisode e) async {
    final target = _data.tmdbTarget;
    final season = e.season;
    final number = e.number;
    if (_kind == SimklKind.tv && target != null && target.isTv && season != null && number != null) {
      var opened = false;
      try {
        final (shown, saved) = await openSimklTmdbEpisode(context,
            tmdbTvId: target.id,
            seasonNumber: season,
            number: number,
            simklId: widget.simklId,
            kind: _kind,
            client: tmdbClient);
        opened = shown;
        _keepSeasonMarks(saved);
      } catch (_) {
        // TMDB unreachable: the Simkl sheet below still shows the episode.
      }
      if (opened || !mounted) return;
    }
    final episodes = _data.episodes ?? const <SimklEpisode>[];
    final all = episodes.contains(e) ? episodes : [e];
    final slug = _slug;
    await showSimklTitleEpisodeSheet(
      context,
      episodes: all,
      index: all.indexOf(e),
      load: (ep) => service.episodePage(widget.simklId, slug, ep, kind: _kind),
      pageUrl: (ep) => SimklDetailService.episodeUrl(widget.simklId, slug, ep, _kind),
      watched: (ep) => simklEpisodeWatched(_data, ep),
      fallbackUrl: _data.coverUrl,
      now: now,
    );
  }

  @override
  void openEpisodes() => _push(SimklListScreen<SimklEpisode>(
        title: S.current.Smp_Episodes,
        initial: _data.episodes ?? const [],
        load: ({bool force = false}) => service.episodes(widget.simklId, kind: _kind, force: force),
        itemBuilder: (context, e) => SimklEpisodeRow(
          episode: e,
          watched: simklEpisodeWatched(_data, e),
          upcoming: e.date?.isAfter(now()) ?? false,
          onTap: () => openEpisode(e),
        ),
      ));

  String? get _slug => _data.title?.slug ?? widget.slug;

  @override
  void openReviews() {
    final tmdbReviews = simklReviews(_data).skip(_data.page?.reviews?.items.length ?? 0).toList();
    _push(SimklListScreen<SimklReview>(
      title: S.current.Smp_Reviews,
      initial: simklReviews(_data),
      load: ({bool force = false}) async {
        final simkl = (await service.reviews(widget.simklId, _slug, kind: _kind, force: force))?.items;
        if (simkl == null) return tmdbReviews.isEmpty ? null : tmdbReviews;
        return [...simkl, ...tmdbReviews];
      },
      itemBuilder: (context, r) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: simklPagePadding, vertical: 6),
        child: SimklReviewCard(
          review: r,
          compact: false,
          onOpen: r.url == null ? null : () => openUrl(r.url!),
        ),
      ),
    ));
  }

  @override
  void openComments() => _push(SimklListScreen<SimklComment>(
        title: S.current.Smp_Comments,
        load: ({bool force = false}) => service.comments(widget.simklId, _slug, kind: _kind, force: force),
        itemBuilder: (context, c) => SimklCommentTile(c),
      ));

  @override
  void openMemos() => _push(SimklListScreen<Object>(
        title: S.current.Smp_Memos,
        load: ({bool force = false}) async {
          final memos = await service.memos(widget.simklId, _slug, kind: _kind, force: force);
          return memos == null ? null : groupMemos(memos);
        },
        itemBuilder: (context, item) => item is SimklMemo ? SimklMemoTile(item) : SimklBucketHeader(item as String),
      ));

  ListEntryView _newEntry(SimklTitle t) => ListEntryView(
        id: t.simklId,
        malId: t.malId,
        category: _kind.category,
        title: t.title,
        imageUrl: t.posterUrl,
        largeImageUrl: t.posterUrl,
        mediaType: t.animeType ?? (_kind == SimklKind.movie ? 'movie' : null),
        total: _kind == SimklKind.movie ? 1 : t.totalEpisodes ?? 0,
        genres: t.genres,
      );

  Future<void> _editList() async {
    final t = _data.title;
    if (t == null || _editing) return;
    setState(() => _editing = true);
    try {
      // On the list: the edit sheet. Off the list: Simkl's "Add to list action" (add at once
      // with the status for added titles, or the sheet).
      final result = await simklAddOrEdit(context, _data.entry ?? _newEntry(t), service: _lists);
      switch (result) {
        case ListEditUpdated(entry: final saved):
          _update(_data.copyWith(entry: saved, byId: {..._data.byId, saved.id: saved}));
        case ListEditRemoved():
          _update(_data.copyWith(entry: null, byId: {..._data.byId}..remove(widget.simklId)));
        case ListEditUnchanged():
          break;
      }
    } finally {
      if (mounted) setState(() => _editing = false);
    }
  }

  @override
  Future<ListEditResult?> editLinked(SimklLinkedTitle item, {bool quickAdd = false}) async {
    if (!_signedIn) return null;
    final kind = item.kind ?? _kind;
    final lists = kind == _kind ? _lists : SimklListService.of(kind);
    final entry = (kind == _kind ? _data.byId[item.simklId] : null) ??
        ListEntryView(
          id: item.simklId,
          malId: item.malId,
          category: kind.category,
          title: item.title,
          imageUrl: item.posterUrl,
          largeImageUrl: item.posterUrl,
          mediaType: item.animeType,
          total: kind == SimklKind.movie ? 1 : 0,
        );
    final result = quickAdd
        ? await simklAddOrEdit(context, entry, service: lists)
        : await showSimklEditSheet(context, entry, service: lists);
    if (kind != _kind || !mounted) return result;
    switch (result) {
      case ListEditUpdated(entry: final saved):
        _update(_data.copyWith(byId: {..._data.byId, saved.id: saved}));
      case ListEditRemoved():
        _update(_data.copyWith(byId: {..._data.byId}..remove(item.simklId)));
      case ListEditUnchanged():
        break;
    }
    return result;
  }

  @override
  Future<void> checkIn(int number, {int? season, int? place}) async {
    final t = _data.title;
    if (t == null || _checkingIn) return;
    setState(() => _checkingIn = true);
    _refreshSections();
    final messenger = ScaffoldMessenger.maybeOf(context);
    String message;
    try {
      await _lists.checkIn(
        simklId: t.simklId,
        title: t.enTitle ?? t.title,
        episode: number,
        season: season,
        year: t.year,
        malId: t.malId,
        ids: t.externalIds,
      );
      message = S.current.Sdp_Check_In_Done(place ?? number);
    } on SimklCheckInTooSoon catch (e) {
      message = S.current.Sdp_Check_In_Wait(e.wait.inSeconds + 1);
    } catch (_) {
      message = S.current.Sdp_Check_In_Failed;
    }
    messenger?.showSnackBar(SnackBar(content: Text(message)));
    if (mounted) {
      _checkingIn = false;
      _refreshSections();
    }
  }

  @override
  Future<void> markWatched(int number) async {
    final entry = _data.entry;
    if (entry == null || _marking) return;
    _marking = true;
    _refreshSections();
    try {
      final saved = await _lists.setProgress(entry, number);
      _marking = false;
      _update(_data.copyWith(entry: saved, byId: {..._data.byId, saved.id: saved}));
    } catch (_) {
      _marking = false;
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(S.current.Sk_Edit_Failed)));
        _refreshSections();
      }
    }
  }

  @override
  Future<void> markMovieWatched() async {
    final t = _data.title;
    if (t == null || _marking) return;
    _marking = true;
    _refreshSections();
    try {
      final saved = await _lists.save(_data.entry ?? _newEntry(t), status: ListEntryStatus.completed);
      _marking = false;
      _update(_data.copyWith(entry: saved, byId: {..._data.byId, saved.id: saved}));
    } catch (_) {
      _marking = false;
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(S.current.Sk_Edit_Failed)));
        _refreshSections();
      }
    }
  }

  // ---- Sections and tab sync (the MAL page's) ----------------------------

  void _refreshSections() {
    if (!mounted) return;
    final sections = SimklDetailSections.build(_data, this);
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
    // A notifier, not setState: only the button rebuilds.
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
    _pinnedExtent = top + SimklDetailHeader.toolbarHeight + SimklDetailHeader.tabBarHeight;
    final fabLoading = !_data.hasContent && _data.state == SimklDetailLoadState.loading && _signedIn;
    final fabAvailable = _data.hasContent && _signedIn && _data.listKnown;
    return Scaffold(
      floatingActionButton: !fabLoading && !fabAvailable
          ? null
          : ValueListenableBuilder<bool>(
              valueListenable: _fabExtended,
              builder: (context, extended, _) => buildSimklDetailFab(
                loading: fabLoading,
                available: fabAvailable,
                entry: _data.entry,
                extended: extended,
                onPressed: _editList,
              )!,
            ),
      floatingActionButtonAnimator: SimklNoScalingAnimation(),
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
        expandedHeight: SimklDetailHeader.extent,
        toolbarHeight: SimklDetailHeader.toolbarHeight,
        title: SimklCollapsedTitle(title: _title),
        flexibleSpace: FlexibleSpaceBar(
          collapseMode: CollapseMode.pin,
          background: SimklDetailHeader(
            data: _data,
            title: _title,
            titleLang: _titleLang,
            now: now(),
            onTitleLangChanged: (lang) => setState(() {
              _titleLang = lang;
              _langPicked = true;
            }),
            onMoreInfo: _data.hasContent ? _showMoreInfo : null,
          ),
        ),
        bottom: _tabBar(),
        actions: _actions(context),
      );

  PreferredSizeWidget _tabBar() {
    if (!_data.hasContent || _tabTypes.isEmpty) {
      return const PreferredSize(
        preferredSize: Size(double.infinity, SimklDetailHeader.tabBarHeight),
        child: SizedBox.shrink(),
      );
    }
    return TabBar(
      isScrollable: true,
      controller: _tabController,
      tabAlignment: TabAlignment.start,
      onTap: _scrollToTab,
      tabs: [for (final type in _tabTypes) Tab(text: simklSectionLabel(type))],
    );
  }

  List<Widget> _actions(BuildContext context) {
    final s = S.current;
    final t = _data.title;
    final tmdb = _data.tmdbTarget;
    final imdb = _data.tmdb?.imdbId ?? t?.externalIds['imdb'];
    final mal = t?.externalIds['mal'];
    return [
      IconButton(
        tooltip: s.Search,
        icon: const Icon(Icons.search),
        onPressed: () => _push(const SimklSearchAllPage()),
      ),
      if (t != null)
        BookmarkButton(
          tracker: AccountType.simkl.name,
          kind: BookmarkKind.anime,
          id: simklBookmarkId(_kind, widget.simklId),
          title: _title,
          imageUrl: _data.coverUrl,
          malId: t.malId,
        ),
      AppBarMenu(
        onShare: () => Share.share(_data.pageUrl),
        items: [
          AppBarMenuItem(label: s.Smp_Open_On_Simkl, icon: Icons.open_in_browser, onTap: () => openUrl(_data.pageUrl)),
          if (tmdb != null)
            AppBarMenuItem(label: s.Skd_Open_On_Tmdb, icon: Icons.movie_filter_outlined, onTap: () => openUrl(tmdb.pageUrl)),
          if (imdb != null)
            AppBarMenuItem(
                label: s.Skd_Open_On_Imdb, icon: Icons.local_movies_outlined, onTap: () => openUrl('https://www.imdb.com/title/$imdb/')),
          if (_kind == SimklKind.anime && mal != null)
            AppBarMenuItem(
                label: s.Smp_Open_On_Mal, icon: Icons.launch, onTap: () => openUrl('https://myanimelist.net/anime/$mal')),
          if (_data.hasContent) AppBarMenuItem(label: s.Dh_More_Info, icon: Icons.info_outline, onTap: _showMoreInfo),
          AppBarMenuItem(
            label: s.Dh_Customize,
            icon: Icons.edit_note,
            onTap: () => showSimklSectionsCustomizer(context),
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
            child: SingleChildScrollView(child: SimklMoreInfo(data: _data, host: this)),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(S.current.Dh_Close)),
          ],
        ),
      );

  List<Widget> _body() {
    if (!_data.hasContent) {
      switch (_data.state) {
        case SimklDetailLoadState.notFound:
          return [
            SliverToBoxAdapter(
              child: SimklPersonMessage(icon: Icons.search_off, message: S.current.Smp_Not_Found),
            ),
          ];
        case SimklDetailLoadState.failed:
          return [
            SliverToBoxAdapter(
              child: SimklPersonMessage.error(message: S.current.Smp_Load_Error, onRetry: _retry),
            ),
          ];
        case SimklDetailLoadState.loading || SimklDetailLoadState.loaded:
          return const [
            SliverToBoxAdapter(child: SimklBlockSkeleton(height: 58)),
            SliverToBoxAdapter(child: SimklBlockSkeleton(height: 180)),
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
        child: SimklSectionFrame(section: section, isFirst: index == 0),
      ),
    );
  }
}
