import 'package:flutter/material.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_client.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_stats_service.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/user/user_simkl_v2.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/utils/web_launcher.dart';
import 'package:mywatchlist/widgets/Simkl/profile/simkl_history_section.dart';
import 'package:mywatchlist/widgets/Simkl/profile/simkl_lists_section.dart';
import 'package:mywatchlist/widgets/Simkl/profile/simkl_overview_section.dart';
import 'package:mywatchlist/widgets/Simkl/profile/simkl_profile_data.dart';
import 'package:mywatchlist/widgets/Simkl/profile/simkl_profile_header.dart';
import 'package:mywatchlist/widgets/Simkl/profile/simkl_profile_states.dart';
import 'package:mywatchlist/widgets/Simkl/profile/simkl_profile_tabs.dart';
import 'package:mywatchlist/widgets/Simkl/profile/simkl_top_rated_section.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_app_bar.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_catalogue.dart';
import 'package:mywatchlist/widgets/common/app_bar_menu.dart';
import 'package:mywatchlist/widgets/common/share_builder.dart';

export 'package:mywatchlist/widgets/Simkl/profile/simkl_profile_data.dart';
export 'package:mywatchlist/widgets/Simkl/profile/simkl_profile_tabs.dart' show SimklProfileTab;

/// The signed-in user's Simkl profile, built like MAL's: a pinned header (banner, avatar,
/// name, join date) over MAL's icon tab strip and lazily built tabs (Stats, Lists, Top rated,
/// History). Every number comes from Simkl: `/users/settings`, `/users/{id}/stats`, the
/// "now watching" background, the three lists and the custom lists.
///
/// The profile is kept for the session ([SimklProfileMemo], 30 minutes): coming back to the
/// Profile tab shows it at once without a request, on the tab left last. Pull to refresh asks
/// Simkl again. A list edit made anywhere (the list status cache changes) makes it reload
/// quietly the next time it is on screen.
class SimklProfileView extends StatefulWidget {
  /// Shows a back button (when the profile is pushed as a page).
  final bool showBack;

  /// Test hook: replaces the loader.
  final Future<SimklProfileData> Function({bool force})? loader;

  /// The session memo; null with a test [loader] (each test loads its own data), the shared
  /// one otherwise.
  final SimklProfileMemo? memo;

  /// Test hook: the custom lists' service.
  final SimklStatsService? listService;

  /// The list statuses whose changes (an edit) make the profile stale; the shared cache by
  /// default.
  final ListStatusCache? statusCache;

  const SimklProfileView({
    super.key,
    this.showBack = false,
    this.loader,
    this.memo,
    this.listService,
    this.statusCache,
  });

  /// Tests: forget the tab left last, so the next profile opens on Stats.
  @visibleForTesting
  static void resetLastTab() => _ProfileBodyState._lastTab = null;

  @override
  State<SimklProfileView> createState() => _SimklProfileViewState();
}

class _SimklProfileViewState extends State<SimklProfileView> {
  SimklProfileData? _data;
  Object? _error;

  SimklProfileMemo? get _memo => widget.memo ?? (widget.loader == null ? SimklProfileMemo.instance : null);

  /// One profile per signed-in account.
  String get _memoKey => UserSimklV2.instance.username ?? '';

  late final ListStatusCache _cache = widget.statusCache ?? ListStatusCache.instance;

  /// A list changed since the profile was loaded; reloaded once it is on screen.
  bool _stale = false;
  bool _visible = true;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _cache.addListener(_onListChanged);
    final kept = _memo?.profile(_memoKey);
    if (kept != null) {
      _data = kept;
    } else {
      _load();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A hidden tab of the Simkl app, or covered by a pushed page (the title being edited).
    _visible = TickerMode.of(context) && (ModalRoute.isCurrentOf(context) ?? true);
    _reloadIfStale();
  }

  @override
  void dispose() {
    _cache.removeListener(_onListChanged);
    super.dispose();
  }

  void _onListChanged() {
    if (_data == null) return;
    _stale = true;
    _memo?.dropProfile(_memoKey);
    _reloadIfStale();
  }

  /// Quietly, without forcing: the lists bring only what changed.
  void _reloadIfStale() {
    if (!_stale || !_visible || _loading) return;
    _stale = false;
    _load();
  }

  Future<void> _load({bool force = false}) async {
    final loader = widget.loader ?? ({bool force = false}) => loadSimklProfile(force: force);
    _loading = true;
    try {
      final data = await loader(force: force);
      _memo?.putProfile(_memoKey, data);
      if (mounted) {
        setState(() {
          _data = data;
          _error = null;
        });
      }
    } catch (e) {
      // A refresh that fails keeps the profile already on screen.
      if (mounted && _data == null) setState(() => _error = e);
    } finally {
      _loading = false;
    }
    if (mounted) _reloadIfStale();
  }

  Future<void> _refresh() async {
    _memo?.clear();
    await _load(force: true);
  }

  void _retry() {
    setState(() => _error = null);
    _load(force: true);
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    final error = _error;
    final s = S.of(context);
    final Widget body;
    if (data == null) {
      body = Column(
        children: [
          AppBar(
            automaticallyImplyLeading: widget.showBack,
            title: Text(s.Prof_Title_Own),
            actions: [_SettingsButton()],
          ),
          Expanded(
            child: error == null
                ? SimklProfileLoading(label: s.Prof_Loading)
                : _ProfileError(error: error, onRetry: _retry),
          ),
        ],
      );
    } else {
      body = SimklProfileRefresh(
        onRefresh: _refresh,
        child: _ProfileBody(
          data: data,
          showBack: widget.showBack,
          memo: _memo,
          listService: widget.listService,
        ),
      );
    }
    return Scaffold(backgroundColor: Colors.transparent, body: body);
  }
}

class _SettingsButton extends StatelessWidget {
  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: S.of(context).Settings,
        icon: const Icon(Icons.settings_outlined),
        onPressed: () => SimklAppBar.openSettings(context),
      );
}

class _ProfileError extends StatelessWidget {
  final Object error;
  final VoidCallback onRetry;

  const _ProfileError({required this.error, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    if (error is SimklSessionExpired) {
      return SimklProfileMessage(
        icon: Icons.lock_outline_rounded,
        title: s.Sk_Session_Expired,
        body: s.Sk_Session_Expired_Hint,
        actionLabel: s.Sk_Sign_In_Again,
        onAction: () => AppRoutes.signInAgain(context, AccountType.simkl),
      );
    }
    return SimklProfileMessage(
      icon: Icons.cloud_off_outlined,
      title: s.Prof_Error_Title,
      body: s.Prof_Error_Body,
      actionLabel: s.Prof_Retry,
      onAction: onRetry,
    );
  }
}

class _ProfileBody extends StatefulWidget {
  final SimklProfileData data;
  final bool showBack;
  final SimklProfileMemo? memo;
  final SimklStatsService? listService;

  const _ProfileBody({
    required this.data,
    required this.showBack,
    this.memo,
    this.listService,
  });

  @override
  State<_ProfileBody> createState() => _ProfileBodyState();
}

class _ProfileBodyState extends State<_ProfileBody> with SingleTickerProviderStateMixin {
  static const double _tabBarHeight = SimklProfileTabStrip.height;
  static const List<SimklProfileTab> _tabList = SimklProfileTab.values;

  /// The tab left last: coming back to the Profile tab (which rebuilds the page) opens it
  /// again instead of Stats.
  static SimklProfileTab? _lastTab;

  late final TabController _tabs = TabController(
    length: _tabList.length,
    initialIndex: _tabList.indexOf(_lastTab ?? SimklProfileTab.overview),
    vsync: this,
  )..addListener(_rememberTab);

  void _rememberTab() {
    if (!_tabs.indexIsChanging) _lastTab = _tabList[_tabs.index];
  }

  /// "Details expanded" off = the header opens collapsed, as on MAL's profile.
  late final ScrollController _scroll = ScrollController(
    initialScrollOffset: Preferences.general.detailsExpanded ? 0 : SimklProfileHeader.bandHeight,
  );

  @override
  void dispose() {
    _tabs.dispose();
    _scroll.dispose();
    super.dispose();
  }

  String? get _profileUrl {
    final id = widget.data.account?.accountId ?? 0;
    return id > 0 ? 'https://simkl.com/$id/' : null;
  }

  Widget _tabBody(SimklProfileTab tab) {
    final data = widget.data;
    final key = 'simkl_profile_${tab.name}';
    return switch (tab) {
      SimklProfileTab.overview => SimklOverviewSection(data: data, storageKey: key),
      SimklProfileTab.lists =>
        SimklListsSection(data: data, storageKey: key, service: widget.listService, memo: widget.memo),
      SimklProfileTab.topRated => SimklTopRatedSection(data: data, storageKey: key),
      SimklProfileTab.history => SimklHistorySection(data: data, storageKey: key),
    };
  }

  void _share() {
    final data = widget.data;
    final s = S.current;
    final name = simklProfileName(data);
    final summary = [
      for (final k in data.kinds)
        if (data.of(k).stats.entries > 0)
          '${simklKindLabel(k)}: ${s.Prof_Entry_Count(data.of(k).stats.entries)}'
              '${data.of(k).stats.meanScore == null ? '' : ' · ${data.of(k).stats.meanScore!.toStringAsFixed(2)}'}',
    ].join('\n');
    final url = _profileUrl;
    showShareBuilder(
      context,
      subject: name,
      fields: [
        ShareField(label: s.Prof_Share_Name, value: name, labelled: false),
        if (url != null) ShareField(label: s.Prof_Share_Link, value: url, labelled: false),
        if (summary.isNotEmpty) ShareField(label: s.Prof_Share_Stats, value: summary, labelled: false),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final cs = Theme.of(context).colorScheme;
    final data = widget.data;
    final url = _profileUrl;
    return NestedScrollView(
      controller: _scroll,
      headerSliverBuilder: (context, innerBoxIsScrolled) => [
        SliverOverlapAbsorber(
          handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
          sliver: SliverAppBar(
            pinned: true,
            automaticallyImplyLeading: widget.showBack,
            forceElevated: innerBoxIsScrolled,
            expandedHeight: kToolbarHeight + SimklProfileHeader.bandHeight + _tabBarHeight,
            backgroundColor: cs.surface,
            foregroundColor: cs.onSurface,
            title: _CollapsedTitle(simklProfileName(data)),
            actions: [
              AppBarMenu(
                onShare: _share,
                onOpenInBrowser: url == null ? null : () => openInBrowser(context, url),
                items: [
                  AppBarMenuItem(
                    label: s.Prof_Edit_Profile,
                    icon: Icons.edit_outlined,
                    onTap: () => openLink(context, 'https://simkl.com/settings/'),
                  ),
                ],
              ),
              _SettingsButton(),
            ],
            flexibleSpace: SimklProfileHeader(data: data, bottomInset: _tabBarHeight),
            bottom: SimklProfileTabStrip(controller: _tabs, tabs: _tabList),
          ),
        ),
      ],
      body: TabBarView(
        controller: _tabs,
        children: [for (final tab in _tabList) _tabBody(tab)],
      ),
    );
  }
}

/// The name in the toolbar, shown once the header (which carries it in large) has scrolled
/// away (MAL's collapsed title: a text colour alpha, no opacity layer).
class _CollapsedTitle extends StatelessWidget {
  final String name;

  const _CollapsedTitle(this.name);

  @override
  Widget build(BuildContext context) {
    final settings = context.dependOnInheritedWidgetOfExactType<FlexibleSpaceBarSettings>();
    final style = DefaultTextStyle.of(context).style;
    var visible = 1.0;
    if (settings != null && settings.maxExtent > settings.minExtent) {
      final expanded =
          ((settings.currentExtent - settings.minExtent) / (settings.maxExtent - settings.minExtent)).clamp(0.0, 1.0);
      visible = ((1 - expanded) * 3 - 2).clamp(0.0, 1.0);
    }
    final color = style.color ?? Theme.of(context).colorScheme.onSurface;
    return Text(
      name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style.copyWith(color: color.withValues(alpha: color.a * visible)),
    );
  }
}
