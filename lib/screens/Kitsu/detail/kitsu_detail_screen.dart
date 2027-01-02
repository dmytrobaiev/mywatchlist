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
import 'package:mywatchlist/pages/Kitsu/kitsu_browse_screen.dart';
import 'package:mywatchlist/pages/Kitsu/kitsu_media_page.dart';
import 'package:mywatchlist/pages/Kitsu/kitsu_post_page.dart';
import 'package:mywatchlist/pages/Kitsu/kitsu_search_page.dart';
import 'package:mywatchlist/screens/Kitsu/detail/header/kitsu_detail_header.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_data.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_format.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_host.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_mine.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_parts.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_sections.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_widgets.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_episode_sheet.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_full_cast_screen.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_section_prefs.dart';
import 'package:mywatchlist/screens/Kitsu/detail/sections/kitsu_info_sections.dart' show KitsuMoreInfo;
import 'package:mywatchlist/screens/Kitsu/detail/sections/kitsu_units_sections.dart' show KitsuUnitListRow;
import 'package:mywatchlist/screens/Kitsu/person/kitsu_person_routes.dart' show openKitsuCompany;
import 'package:mywatchlist/screens/Kitsu/relations/kitsu_relations_routes.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_catalog.dart' show KitsuMediaQuery;
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_media_detail.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_viewer.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/user/user_kitsu_v2.dart';
import 'package:mywatchlist/user/user_manager.dart';
import 'package:mywatchlist/utils/web_launcher.dart' show openLink;
import 'package:mywatchlist/widgets/Kitsu/cards/kitsu_title_card.dart' show KitsuCardEnvironment, KitsuCardScope;
import 'package:mywatchlist/widgets/Kitsu/feed/kitsu_media_discussion_page.dart';
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_entry_sheet.dart';
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_media_cards.dart' show KitsuReactionCard;
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_my_library.dart';
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_rating.dart' show showKitsuRatingSheet;
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_unit_sheet.dart' show KitsuUnitDiscussionPage;
import 'package:mywatchlist/widgets/bookmarks/bookmark_button.dart';
import 'package:mywatchlist/widgets/common/app_bar_menu.dart';
import 'package:mywatchlist/widgets/common/tracker_youtube_player.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart' show ListEntryStatus;
import 'package:scroll_to_index/scroll_to_index.dart';
import 'package:share_plus/share_plus.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_relations_model.dart' show KitsuRelationKind, kitsuRelationUid;
import 'package:mywatchlist/services/api/Kitsu/kitsu_relations_service.dart' show KitsuRelationsService;

/// Where the watch order unit tells the title page how many entries a franchise has once it
/// knows them (the Related link then says "N entries" instead of "Watch order"). Returns null
/// while unknown; nothing is read to answer.
abstract final class KitsuFranchiseEntries {
  /// `kind` is `anime` or `manga`.
  static int? Function(String kind, String mediaId) lookup = _fromWalk;

  /// The titles of the same kind in the franchise the watch order already walked (memory only:
  /// nothing is read); null before a complete walk.
  static int? _fromWalk(String kind, String mediaId) {
    final rk = kind == 'manga' ? KitsuRelationKind.manga : KitsuRelationKind.anime;
    final uid = kitsuRelationUid(rk, mediaId);
    if (uid == null) return null;
    final g = KitsuRelationsService.instance.peek(uid);
    if (g == null || g.inProgress || g.rateLimited || g.failed) return null;
    return g.nodes.values.where((e) => e.kind == rk).length;
  }
}

/// The Kitsu title page (anime and manga) on the MAL page's layout, like the AniList one:
/// collapsing header with Kitsu's cover picture and the poster card, a tab bar synced with the
/// scroll position, the user's ordered sections and the library button.
///
/// Data: Kitsu only. ONE GraphQL request on open carries everything the first screen shows
/// (and, signed in, the user's library entry); the rating histogram (JSON:API) is read when its
/// section comes near, the favourite (JSON:API) after the title, the pages after the first
/// when asked. Every answer is kept 30 minutes in memory and on the device
/// ([KitsuMediaDetailService]): coming back to a title, or starting the app again, sends
/// nothing. Nothing is written to Kitsu except on the user's tap.
class KitsuDetailScreen extends StatefulWidget {
  final KitsuMediaKind kind;

  /// Kitsu id or slug, at least one.
  final String? id;
  final String? slug;

  /// Shown while the page loads (the tile that was tapped).
  final String? title;
  final String? posterUrl;

  /// Test seams (null: the shared ones).
  final KitsuMediaDetailService? service;
  final KitsuMyLibrary? library;
  final bool? signedIn;

  /// The signed-in username (the key of the user's kept side).
  final String? user;
  final ListStatusCache? statuses;
  final DateTime Function()? clock;

  const KitsuDetailScreen({
    super.key,
    required this.kind,
    this.id,
    this.slug,
    this.title,
    this.posterUrl,
    this.service,
    this.library,
    this.signedIn,
    this.user,
    this.statuses,
    this.clock,
  }) : assert(id != null || slug != null, 'give an id or a slug');

  @override
  State<KitsuDetailScreen> createState() => KitsuDetailScreenState();
}

@visibleForTesting
class KitsuDetailScreenState extends State<KitsuDetailScreen> with TickerProviderStateMixin implements KitsuDetailHost {
  final GlobalKey _listKey = GlobalKey();
  double _pinnedExtent = KitsuDetailHeader.toolbarHeight + KitsuDetailHeader.tabBarHeight;
  late final AutoScrollController _scroll = AutoScrollController(
    viewportBoundaryGetter: () => Rect.fromLTRB(0, _pinnedExtent, 0, 0),
  );

  late KitsuDetailData _data;
  List<KitsuDetailSection> _sections = const [];
  List<KitsuSectionType> _tabTypes = const [];
  late TabController _tabController;
  final Map<KitsuSectionType, GlobalKey> _sectionKeys = {};

  bool _tabSyncScheduled = false;
  bool _programmaticTabScroll = false;
  int _tabScrollGen = 0;
  double _lastSyncOffset = double.negativeInfinity;
  int? _heldTab;
  DateTime _heldUntil = DateTime.fromMillisecondsSinceEpoch(0);
  bool _holdScheduled = false;

  KitsuTitleLang? _titleLang;
  bool _langPicked = false;
  final ValueNotifier<bool> _fabExtended = ValueNotifier(true);
  bool _refreshScheduled = false;
  bool _editing = false;
  int _generation = 0;

  /// The page of episodes around the user's progress, once read.
  KitsuConnection<KitsuUnit>? _around;
  bool _aroundAsked = false;

  late final KitsuMediaDetailService _service = widget.service ?? KitsuMediaDetailService.instance;
  KitsuMyLibrary get _library => widget.library ?? KitsuMyLibrary.instance;
  late final bool _signedIn = widget.signedIn ?? UserManager.instance.isAuthenticated(AccountType.kitsu);
  late final String? _user = _signedIn ? (widget.user ?? UserKitsuV2.instance.username ?? 'me') : null;
  late final KitsuDetailMine _mine = KitsuDetailMine(
    service: _service,
    library: _library,
    user: _user,
    statuses: widget.statuses,
  );
  late final KitsuCardEnvironment? _cards = widget.signedIn == null && widget.library == null
      ? null
      : KitsuCardEnvironment(signedIn: () => _signedIn, library: _library, cache: widget.statuses);

  /// What the page shows (tests).
  KitsuDetailData get data => _data;

  KitsuMediaKind get _kind => widget.kind;
  String get _key => widget.id ?? widget.slug!;

  @override
  DateTime now() => widget.clock?.call() ?? DateTime.now();

  @override
  int get generation => _generation;

  @override
  void initState() {
    super.initState();
    final known = _service.peek(_kind, _key);
    var data = KitsuDetailData(
      kind: _kind,
      key: _key,
      fallbackTitle: widget.title,
      fallbackPoster: widget.posterUrl,
      detail: known,
      state: known == null ? KitsuDetailLoadState.loading : KitsuDetailLoadState.loaded,
      signedIn: _signedIn,
    );
    if (known != null) {
      data = _mine.peek(data, known);
      _around = _peekAround(data);
    }
    _data = data;
    _pickLang();
    _tabController = TabController(length: 0, vsync: this);
    _scroll.addListener(_onScroll);
    KitsuSectionPrefs.instance.sections.addListener(_refreshSections);
    unawaited(KitsuSectionPrefs.instance.load());
    _load();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshSections());
  }

  @override
  void dispose() {
    KitsuSectionPrefs.instance.sections.removeListener(_refreshSections);
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    _tabController.dispose();
    _fabExtended.dispose();
    super.dispose();
  }

  // ---- Loading -----------------------------------------------------------

  void _pickLang() {
    if (_langPicked || !_data.hasContent) return;
    final preferred = _signedIn ? kitsuPreferredLang(KitsuViewer.instance.current()?.titleLanguagePreference) : null;
    _titleLang = _data.initialLang(preferred);
    _langPicked = true;
  }

  /// Keeps [data]; the answers that arrive before the next frame share one rebuild.
  void _update(KitsuDetailData data) {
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
    if (force) {
      _generation++;
      _aroundAsked = false;
      _around = null;
    }
    final started = DateTime.now();
    try {
      final found = await _service.detail(_kind, id: widget.id, slug: widget.slug, force: force, user: _user);
      if (!mounted) return;
      if (found == null) {
        if (_data.detail == null) _update(_data.copyWith(state: KitsuDetailLoadState.notFound));
        return;
      }
      _update(_data.copyWith(detail: found, state: KitsuDetailLoadState.loaded));
      if (_user != null) {
        unawaited(_loadMine(found, since: started));
        unawaited(_loadFavourite(found, force: force));
      }
      final ratings = _service.peekRatings(_kind, found.id);
      if (ratings != null && _data.ratings == null) _update(_data.copyWith(ratings: ratings));
    } catch (_) {
      if (mounted && _data.detail == null) _update(_data.copyWith(state: KitsuDetailLoadState.failed));
    }
  }

  Future<void> _loadMine(KitsuMediaDetail d, {required DateTime since}) async {
    final entry = await _mine.entry(d, since: since);
    if (!mounted || entry == null) return;
    _update(_data.copyWith(entry: entry.value, entryKnown: true));
    unawaited(_loadAround());
  }

  Future<void> _loadFavourite(KitsuMediaDetail d, {bool force = false}) async {
    final mark = await _mine.favourite(d, force: force);
    if (!mounted || mark == null) return;
    _update(_data.copyWith(favouriteId: mark.id, favouriteKnown: true));
  }

  /// The kept page of episodes around the user's progress, if any.
  KitsuConnection<KitsuUnit>? _peekAround(KitsuDetailData data) {
    final offset = _aroundOffset(data);
    if (offset == null) return null;
    return _service.peekUnits(
        _kind, data.detail!.id, KitsuPageArgs.afterOffset(offset, first: KitsuMediaDetailService.unitsPage));
  }

  /// Where the page of episodes around the user's next one starts, null when the first page
  /// the title holds already shows it.
  int? _aroundOffset(KitsuDetailData data) {
    final d = data.detail;
    final e = data.entry;
    if (d == null || e == null || e.status == ListEntryStatus.completed) return null;
    final first = d.units;
    if (!first.hasNextPage || e.progress + 1 < first.nodes.length) return null;
    return math.max(0, e.progress - 2);
  }

  Future<void> _loadAround() async {
    final offset = _aroundOffset(_data);
    if (offset == null || _aroundAsked) return;
    _aroundAsked = true;
    try {
      final page = await _service.units(
          _kind, _data.detail!.id, KitsuPageArgs.afterOffset(offset, first: KitsuMediaDetailService.unitsPage));
      if (!mounted || page.nodes.isEmpty) return;
      _around = page;
      _update(_data);
    } catch (_) {
      _aroundAsked = false;
    }
  }

  void _retry() {
    _update(_data.copyWith(state: KitsuDetailLoadState.loading));
    _load(force: true);
  }

  // ---- Host --------------------------------------------------------------

  Future<T?> _push<T>(Widget page) => Navigator.of(context).push<T>(MaterialPageRoute<T>(builder: (_) => page));

  void _snack(String text) => ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  @override
  void openTitle(KitsuMediaRef ref) => unawaited(_push<void>(KitsuMediaPage(
        kind: ref.kind,
        id: ref.id,
        slug: ref.slug,
        title: ref.titles.display,
        posterUrl: ref.poster?.url,
        service: widget.service,
        library: widget.library,
        signedIn: widget.signedIn,
        user: widget.user,
        statuses: widget.statuses,
        clock: widget.clock,
      )));

  /// Keeps [entry] as the user's entry of the page's title (after a write).
  void _keepEntry(KitsuMyEntry? entry) {
    final d = _data.detail;
    if (d == null) return;
    _mine.keepEntry(d, entry);
    _update(_data.copyWith(entry: entry, entryKnown: true));
    unawaited(_loadAround());
  }

  @override
  Future<void> edit() async {
    final d = _data.detail;
    if (d == null || _editing || !_signedIn) return;
    _editing = true;
    try {
      final result = await showKitsuEntrySheet(
        context,
        kind: d.kind,
        mediaId: d.id,
        title: _title,
        total: d.total,
        initial: _data.entry,
        load: !_data.entryKnown,
        service: _library,
      );
      if (!mounted || result == null) return;
      switch (result) {
        case KitsuEntrySaved(:final entry):
          _keepEntry(entry);
        case KitsuEntryRemoved():
          _keepEntry(null);
      }
    } finally {
      _editing = false;
    }
  }

  Future<void> _toggleFavourite() async {
    final d = _data.detail;
    if (d == null || !_signedIn || !_data.favouriteKnown) return;
    final was = _data.favouriteId;
    try {
      final id = await _mine.toggleFavourite(d, was);
      if (!mounted) return;
      _update(_data.copyWith(
        favouriteId: id,
        favouritesDelta: _data.favouritesDelta + (id == null ? -1 : 1),
      ));
    } catch (_) {
      if (mounted) _snack(S.current.Kr_Save_Failed);
    }
  }

  /// "Watched up to here": sets the progress to [unit]'s number (asking first when it goes
  /// back), completes the entry at the last one and then asks the rating, as Kitsu does.
  Future<void> _watchedUpTo(KitsuUnit unit) async {
    final d = _data.detail;
    final e = _data.entry;
    if (d == null || e == null) return;
    final s = S.current;
    if (unit.number < e.progress) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          content: Text(s.Kr_Progress_Back(unit.number)),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: Text(MaterialLocalizations.of(context).cancelButtonLabel)),
            FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(s.Kr_Confirm)),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    KitsuMyEntry saved;
    try {
      saved = await _mine.setProgress(d, e, unit.number);
    } catch (_) {
      if (mounted) _snack(s.Kr_Save_Failed);
      return;
    }
    if (!mounted) return;
    _keepEntry(saved);
    if (saved.status != ListEntryStatus.completed || saved.isRated) return;
    final picked = await showKitsuRatingSheet(context, title: s.Kr_Completed_Rate);
    if (picked == null || picked == 0 || !mounted) return;
    try {
      final rated = await _mine.setRating(d, saved, picked);
      if (mounted) _keepEntry(rated);
    } catch (_) {
      if (mounted) _snack(s.Kr_Save_Failed);
    }
  }

  @override
  KitsuConnection<KitsuUnit> get shownUnits => _around ?? _data.detail?.units ?? const KitsuConnection();

  @override
  void openUnit(KitsuUnit unit) => _showUnit(unit, shownUnits.nodes);

  void _showUnit(KitsuUnit unit, List<KitsuUnit> units) {
    final d = _data.detail;
    if (d == null) return;
    final index = units.indexWhere((u) => u.id == unit.id);
    unawaited(showKitsuEpisodeSheet(
      context,
      kind: d.kind,
      units: index < 0 ? [unit] : units,
      index: index < 0 ? 0 : index,
      onDiscussion: (u) {
        Navigator.of(context).pop();
        unawaited(_push<void>(KitsuUnitDiscussionPage(unit: u, kind: d.kind, mediaTitle: _title, service: widget.library)));
      },
      onOpenUrl: openUrl,
      pageUrl: (u) => KitsuDetailFormat.unitUrl(d.kind, d.slug, u.number),
      fallbackUrl: d.banner?.url ?? d.poster?.url,
      watched: (u) => _data.watched(u.number),
      onWatchedUpTo: _data.entry == null
          ? null
          : (u) async {
              Navigator.of(context).pop();
              await _watchedUpTo(u);
            },
      now: now,
    ));
  }

  @override
  void openUnits() {
    final d = _data.detail;
    if (d == null) return;
    unawaited(_push<void>(KitsuPagedListScreen<KitsuUnit>(
      title: d.isAnime ? S.current.Ep_Tab_Episodes : S.current.Kmp_Chapters,
      first: d.units,
      load: (page) => _service.units(d.kind, d.id, page),
      itemBuilder: (context, u) => KitsuUnitListRow(
        unit: u,
        kind: d.kind,
        now: now(),
        fallbackUrl: d.banner?.url ?? d.poster?.url,
        watched: _data.watched(u.number),
        onTap: () => _showUnit(u, [u]),
      ),
    )));
  }

  void _openCast(int tab) {
    final d = _data.detail;
    if (d == null) return;
    final characters = d.characters.nodes.isNotEmpty;
    unawaited(_push<void>(KitsuFullCastScreen(
      title: _title,
      initialTab: characters ? tab : 0,
      hasCharacters: characters,
      hasStaff: d.staff.nodes.isNotEmpty,
      // The rows show only the Japanese voice actor: the full cast shows every language. Its
      // first page is the one the section read.
      characters: (page) => _service.characters(d.kind, d.id, page),
      staff: (page) => _service.staff(d.kind, d.id, page),
      firstStaff: d.staff,
    )));
  }

  @override
  void openAllCharacters() => _openCast(0);

  @override
  void openAllStaff() => _openCast(1);

  @override
  void openAllReactions() {
    final d = _data.detail;
    if (d == null) return;
    unawaited(_push<void>(KitsuPagedListScreen<KitsuReaction>(
      title: S.current.Kmp_Reactions,
      first: d.reactions,
      load: (page) => _service.reactions(d.kind, d.id, page),
      itemBuilder: (context, r) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: kitsuDetailPadding, vertical: 5),
        child: KitsuReactionCard(reaction: r, kind: d.kind, width: null, compact: false),
      ),
    )));
  }

  @override
  void openPosts() {
    final d = _data.detail;
    if (d == null) return;
    unawaited(_push<void>(KitsuMediaDiscussionPage(kind: d.kind, mediaId: d.id, title: _title)));
  }

  @override
  void openPost(KitsuPost post) => unawaited(_push<void>(KitsuPostPage(postId: post.id)));

  @override
  void openCategory(KitsuCategory category) => unawaited(_push<void>(KitsuBrowseScreen(
        title: category.title,
        query: KitsuMediaQuery(isAnime: _data.isAnime, filters: {'categories': category.slug}, sort: 'popularityRank'),
      )));

  @override
  void openCompany(KitsuProduction production) => unawaited(openKitsuCompany(context, production.companyId));

  @override
  void openRanking(KitsuRanking ranking) => unawaited(_push<void>(KitsuBrowseScreen(
        title: ranking == KitsuRanking.rated ? S.current.Kti_Top_Rated : S.current.Kti_Most_Popular,
        query: KitsuMediaQuery(
          isAnime: _data.isAnime,
          sort: ranking == KitsuRanking.rated ? 'ratingRank' : 'popularityRank',
        ),
      )));

  /// The generation the characters were last read for: a pull to refresh reads them again.
  int _castGeneration = 0;

  @override
  Future<KitsuConnection<KitsuCharacterRole>?> cast() async {
    final d = _data.detail;
    if (d == null) return null;
    final force = _castGeneration != _generation;
    _castGeneration = _generation;
    return _service.characters(d.kind, d.id, const KitsuPageArgs(), force: force);
  }

  @override
  KitsuConnection<KitsuCharacterRole>? get keptCast {
    final d = _data.detail;
    return d == null || _castGeneration != _generation ? null : _service.peekCast(d.kind, d.id);
  }

  @override
  Future<KitsuRatingFrequencies?> ratings() async {
    final d = _data.detail;
    if (d == null) return null;
    final r = await _service.ratings(d.kind, d.id);
    if (mounted && !identical(_data.ratings, r)) _update(_data.copyWith(ratings: r));
    return r;
  }

  @override
  int? get franchiseEntries {
    final id = _data.id;
    return id == null ? null : KitsuFranchiseEntries.lookup(_kind.path, id);
  }

  @override
  void openWatchOrder() {
    final id = _data.id ?? widget.id;
    if (id == null) return;
    unawaited(
        openKitsuWatchOrder(context, mediaId: id, kind: _kind.path, title: _title).whenComplete(_refreshSections));
  }

  @override
  void openUrl(String url) => unawaited(openLink(context, url));

  @override
  void playTrailer(String youtubeId) {
    final url = 'https://www.youtube.com/watch?v=$youtubeId';
    unawaited(playTrackerTrailer(context, url: url, tracker: AccountType.kitsu, outside: () => openLink(context, url)));
  }

  // ---- Sections and tab sync (the MAL page's) ----------------------------

  void _refreshSections() {
    if (!mounted) return;
    final sections = KitsuDetailSections.build(_data, this);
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
    _pinnedExtent = top + KitsuDetailHeader.toolbarHeight + KitsuDetailHeader.tabBarHeight;
    final d = _data.detail;
    final fabLoading = _signedIn && (!_data.entryKnown) && _data.state != KitsuDetailLoadState.failed &&
        _data.state != KitsuDetailLoadState.notFound;
    final page = Scaffold(
      floatingActionButton: !_signedIn || (d == null && !fabLoading)
          ? null
          : ValueListenableBuilder<bool>(
              valueListenable: _fabExtended,
              builder: (context, extended, _) => buildKitsuDetailFab(
                loading: fabLoading,
                isAnime: _data.isAnime,
                entry: _data.entry,
                extended: extended,
                onPressed: edit,
              ),
            ),
      floatingActionButtonAnimator: KitsuNoScalingAnimation(),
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
    final cards = _cards;
    return cards == null ? page : KitsuCardScope(environment: cards, child: page);
  }

  SliverAppBar _appBar(BuildContext context) => SliverAppBar(
        pinned: true,
        expandedHeight: KitsuDetailHeader.extent,
        toolbarHeight: KitsuDetailHeader.toolbarHeight,
        title: KitsuCollapsedTitle(title: _title),
        flexibleSpace: FlexibleSpaceBar(
          collapseMode: CollapseMode.pin,
          background: KitsuDetailHeader(
            data: _data,
            title: _title,
            titleLang: _titleLang,
            now: now(),
            onTitleLangChanged: (lang) => setState(() {
              _titleLang = lang;
              _langPicked = true;
            }),
            onMoreInfo: _data.hasContent ? _showMoreInfo : null,
            onRanking: _data.hasContent ? openRanking : null,
            onFavourite: _signedIn && _data.favouriteKnown ? _toggleFavourite : null,
          ),
        ),
        bottom: _tabBar(),
        actions: _actions(context),
      );

  PreferredSizeWidget _tabBar() {
    if (!_data.hasContent || _tabTypes.isEmpty) {
      return const PreferredSize(
        preferredSize: Size(double.infinity, KitsuDetailHeader.tabBarHeight),
        child: SizedBox.shrink(),
      );
    }
    return TabBar(
      isScrollable: true,
      controller: _tabController,
      tabAlignment: TabAlignment.start,
      onTap: _scrollToTab,
      tabs: [for (final type in _tabTypes) Tab(text: kitsuSectionLabel(type))],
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
        onPressed: () => _push<void>(const KitsuSearchPage()),
      ),
      if (d != null && _signedIn && _data.favouriteKnown)
        IconButton(
          tooltip: _data.isFavourite ? s.Kr_Unfavourite : s.Kr_Favourite,
          icon: Icon(_data.isFavourite ? Icons.favorite : Icons.favorite_border,
              color: _data.isFavourite ? scheme.error : null),
          onPressed: _toggleFavourite,
        ),
      if (d != null)
        BookmarkButton(
          tracker: AccountType.kitsu.name,
          kind: d.isAnime ? BookmarkKind.anime : BookmarkKind.manga,
          id: d.id,
          title: _title,
          imageUrl: d.poster?.url ?? widget.posterUrl,
        ),
      AppBarMenu(
        onShare: () => Share.share(_data.pageUrl),
        items: [
          AppBarMenuItem(label: s.Kmp_Open_On_Kitsu, icon: Icons.open_in_browser, onTap: () => openUrl(_data.pageUrl)),
          if (d != null)
            AppBarMenuItem(
              label: s.Amp_Copy_Title,
              icon: Icons.copy_rounded,
              onTap: () async {
                await Clipboard.setData(ClipboardData(text: _title));
                if (mounted) _snack(S.current.Dh_Title_Copied);
              },
            ),
          if (d != null) AppBarMenuItem(label: s.Dh_More_Info, icon: Icons.info_outline, onTap: _showMoreInfo),
          AppBarMenuItem(
            label: s.Dh_Customize,
            icon: Icons.edit_note,
            onTap: () => showKitsuSectionsCustomizer(context),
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
            child: SingleChildScrollView(child: KitsuMoreInfo(data: _data, host: this)),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(S.current.Dh_Close)),
          ],
        ),
      );

  List<Widget> _body() {
    if (!_data.hasContent) {
      switch (_data.state) {
        case KitsuDetailLoadState.notFound:
          return [SliverToBoxAdapter(child: KitsuDetailMessage(S.current.Kmp_Not_Found))];
        case KitsuDetailLoadState.failed:
          return [
            SliverToBoxAdapter(
              child: KitsuDetailMessage(S.current.Kmp_Load_Error, onRetry: _retry, retryLabel: S.current.Kr_Retry),
            ),
          ];
        case KitsuDetailLoadState.loading || KitsuDetailLoadState.loaded:
          return const [
            SliverToBoxAdapter(child: KitsuBlockSkeletonBox(height: 58)),
            SliverToBoxAdapter(child: KitsuBlockSkeletonBox(height: 180)),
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
        child: KitsuSectionFrame(section: section, isFirst: index == 0),
      ),
    );
  }
}
