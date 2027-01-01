import 'package:flutter/material.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_http.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_profile.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_viewer.dart';
import 'package:mywatchlist/user/base_user.dart' show AuthStatus;
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/user/user_kitsu_v2.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/utils/web_launcher.dart';
import 'package:mywatchlist/widgets/Kitsu/profile/kitsu_groups_tab.dart';
import 'package:mywatchlist/widgets/Kitsu/profile/kitsu_people.dart';
import 'package:mywatchlist/widgets/Kitsu/profile/kitsu_posts_tab.dart';
import 'package:mywatchlist/widgets/Kitsu/profile/kitsu_profile_about.dart';
import 'package:mywatchlist/widgets/Kitsu/profile/kitsu_profile_favourites.dart';
import 'package:mywatchlist/widgets/Kitsu/profile/kitsu_profile_header.dart';
import 'package:mywatchlist/widgets/Kitsu/profile/kitsu_profile_history.dart';
import 'package:mywatchlist/widgets/Kitsu/profile/kitsu_profile_lists.dart';
import 'package:mywatchlist/widgets/Kitsu/profile/kitsu_profile_social.dart';
import 'package:mywatchlist/widgets/Kitsu/profile/kitsu_profile_states.dart';
import 'package:mywatchlist/widgets/Kitsu/profile/kitsu_profile_stats.dart';
import 'package:mywatchlist/widgets/Kitsu/profile/kitsu_profile_tabs.dart';
import 'package:mywatchlist/widgets/Kitsu/profile/kitsu_reactions_tab.dart';
import 'package:mywatchlist/widgets/common/app_bar_menu.dart';
import 'package:mywatchlist/widgets/common/share_builder.dart';

export 'package:mywatchlist/widgets/Kitsu/profile/kitsu_profile_stats.dart' show formatKitsuTime;
export 'package:mywatchlist/widgets/Kitsu/profile/kitsu_profile_tabs.dart' show KitsuProfileTab;

/// A Kitsu profile on MAL's profile UI: a pinned header (the user's Kitsu cover, avatar, name,
/// Kitsu Pro or staff badge, join date and location, waifu or husbando, follower counts, Follow)
/// over MAL's icon tab strip and lazily built tabs (Lists, Stats, Favourites, History,
/// Reactions, Posts, Groups, About, Social). Every number comes from Kitsu.
///
/// The header and the Stats, Favourites and About tabs come from ONE request
/// ([KitsuProfiles.load]); the other tabs read their first page when first shown. Everything is
/// kept in memory and on the device for 30 minutes: reopening a profile sends nothing. A pull
/// to refresh reads it all again.
///
/// [userId] null = the signed-in user. Without a [Scaffold] of its own, so it sits in the
/// home shell as well as in a pushed page ([showBack]). Another user's profile opens on their
/// library (as on MAL), the own one on Stats, or on the tab left last.
class KitsuProfileView extends StatefulWidget {
  final String? userId;
  final bool showBack;

  /// Loads the profile; replaced by tests.
  final Future<KitsuProfile> Function(String? userId)? loader;

  /// Whether a Kitsu account is signed in (the Follow button needs one); replaced by tests.
  final bool Function()? signedIn;

  /// Buttons shown in the profile's own bar (the Kitsu app's bar buttons).
  final List<Widget> barActions;

  /// Replaces the profile service (tests).
  final KitsuProfiles? profiles;

  /// The tab to open on; null = the default one (see the class doc).
  final KitsuProfileTab? initialTab;

  const KitsuProfileView({
    super.key,
    this.userId,
    this.showBack = false,
    this.loader,
    this.signedIn,
    this.barActions = const [],
    this.profiles,
    this.initialTab,
  });

  /// Tests: forget the tab left last on the own profile.
  @visibleForTesting
  static void resetLastTab() => _BodyState._lastSelfTab = null;

  @override
  State<KitsuProfileView> createState() => _KitsuProfileViewState();
}

class _KitsuProfileViewState extends State<KitsuProfileView> {
  KitsuProfile? _profile;
  Object? _error;
  int _generation = 0;

  /// Bumped by a pull to refresh: every tab is built again and reads Kitsu again.
  int _refreshes = 0;

  KitsuProfiles get _service => widget.profiles ?? KitsuProfiles.instance;

  @override
  void initState() {
    super.initState();
    // The profile of the last visit shows at once while the fresh one loads (none in tests).
    if (widget.loader == null) _profile = _service.kept(widget.userId);
    _load();
  }

  Future<void> _load({bool force = false}) async {
    final generation = ++_generation;
    try {
      final loader = widget.loader;
      final profile = loader != null
          ? await loader(widget.userId)
          : await _service.load(userId: widget.userId, force: force);
      if (!mounted || generation != _generation) return;
      setState(() {
        _profile = profile;
        _error = null;
      });
    } catch (e) {
      if (!mounted || generation != _generation) return;
      // A refresh that fails keeps the profile already on screen.
      if (_profile == null) setState(() => _error = e);
    }
  }

  /// Pull to refresh: the profile and every tab are read again.
  Future<void> _refresh() async {
    final id = _profile?.id;
    if (id != null) await _service.forget(id, self: widget.userId == null);
    await _load(force: true);
    if (mounted) setState(() => _refreshes++);
  }

  void _retry() {
    setState(() => _error = null);
    _load(force: true);
  }

  bool _signedIn() => (widget.signedIn ?? () => UserKitsuV2.instance.status == AuthStatus.AUTHENTICATED)();

  @override
  Widget build(BuildContext context) {
    final profile = _profile;
    if (profile == null) {
      final s = S.of(context);
      final error = _error;
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: Column(
          children: [
            AppBar(
              automaticallyImplyLeading: widget.showBack,
              title: Text(widget.userId == null ? s.Prof_Title_Own : ''),
              actions: widget.barActions,
            ),
            Expanded(child: error == null ? KitsuProfileLoading(label: s.Prof_Loading) : _errorView(s, error)),
          ],
        ),
      );
    }
    final ownId = KitsuViewer.instance.current()?.id;
    final isSelf = widget.userId == null || (ownId != null && ownId == profile.id);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: KitsuProfileRefresh(
        onRefresh: _refresh,
        child: _Body(
          key: ValueKey('${profile.id}:$_refreshes'),
          profile: profile,
          isSelf: isSelf,
          showBack: widget.showBack,
          canFollow: !isSelf && _signedIn(),
          profiles: widget.profiles,
          barActions: widget.barActions,
          initialTab: widget.initialTab,
          onReordered: () => _load(force: true),
        ),
      ),
    );
  }

  Widget _errorView(S s, Object error) {
    if (error is KitsuSessionExpired) {
      return KitsuProfileMessage(
        icon: Icons.lock_outline,
        title: s.Kitsu_Session_Expired,
        body: s.Kitsu_Session_Expired_Hint,
        actionLabel: s.Prof_Sign_In,
        onAction: () async {
          await AppRoutes.signInAgain(context, AccountType.kitsu);
          if (mounted) _retry();
        },
      );
    }
    final missing = error is KitsuHttpError && error.statusCode == 404;
    return KitsuProfileMessage(
      icon: missing ? Icons.person_off_outlined : Icons.cloud_off_outlined,
      title: s.Prof_Error_Title,
      body: missing ? s.Prof_Not_Found_Body : s.Prof_Error_Body,
      actionLabel: s.Prof_Retry,
      onAction: _retry,
    );
  }
}

class _Body extends StatefulWidget {
  final KitsuProfile profile;
  final bool isSelf;
  final bool showBack;
  final bool canFollow;
  final KitsuProfiles? profiles;
  final List<Widget> barActions;
  final KitsuProfileTab? initialTab;
  final VoidCallback? onReordered;

  const _Body({
    super.key,
    required this.profile,
    required this.isSelf,
    required this.showBack,
    required this.canFollow,
    this.profiles,
    this.barActions = const [],
    this.initialTab,
    this.onReordered,
  });

  @override
  State<_Body> createState() => _BodyState();
}

class _BodyState extends State<_Body> with SingleTickerProviderStateMixin {
  static const double _tabBarHeight = KitsuProfileTabStrip.height;

  /// The tab of the own profile left last: coming back to the Profile tab of the Kitsu app
  /// (which rebuilds the page) opens it again.
  static KitsuProfileTab? _lastSelfTab;

  late final List<KitsuProfileTab> _tabList = kitsuProfileTabsFor(isSelf: widget.isSelf);

  late final TabController _tabs = TabController(
    length: _tabList.length,
    initialIndex: _tabList.indexOf(_openingTab),
    vsync: this,
  )..addListener(_rememberTab);

  KitsuProfileTab get _openingTab {
    final asked =
        widget.initialTab ?? (widget.isSelf ? (_lastSelfTab ?? KitsuProfileTab.stats) : KitsuProfileTab.lists);
    return _tabList.contains(asked) ? asked : _tabList.first;
  }

  void _rememberTab() {
    if (widget.isSelf && !_tabs.indexIsChanging) _lastSelfTab = _tabList[_tabs.index];
  }

  double get _band => KitsuProfileHeader.bandHeight(widget.profile, canFollow: widget.canFollow);

  /// "Details expanded" off = the header opens collapsed, as on MAL's profile.
  late final ScrollController _scroll =
      ScrollController(initialScrollOffset: Preferences.general.detailsExpanded ? 0 : _band);

  late int _followers = widget.profile.followers;
  KitsuSocialList _socialList = KitsuSocialList.followers;
  int _socialNonce = 0;

  @override
  void dispose() {
    _tabs.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _openSocial(KitsuSocialList list) {
    setState(() {
      _socialList = list;
      _socialNonce++;
    });
    _tabs.animateTo(_tabList.indexOf(KitsuProfileTab.social));
  }

  void _share() {
    final p = widget.profile;
    final s = S.current;
    String line(String label, KitsuMediaStats stats) =>
        '$label: ${s.Prof_Entry_Count(stats.media)}${stats.time > Duration.zero ? ' · ${formatKitsuTime(stats.time)}' : ''}';
    final summary = [
      if (p.anime.media > 0) line(s.Prof_Anime, p.anime),
      if (p.manga.media > 0) line(s.Prof_Manga, p.manga),
    ].join('\n');
    showShareBuilder(
      context,
      subject: p.name,
      fields: [
        ShareField(label: s.Prof_Share_Name, value: p.name, labelled: false),
        ShareField(label: s.Prof_Share_Link, value: p.webUrl, labelled: false),
        if (summary.isNotEmpty) ShareField(label: s.Prof_Share_Stats, value: summary, labelled: false),
      ],
    );
  }

  Widget _tabBody(KitsuProfileTab tab) {
    final p = widget.profile;
    final key = 'kitsu_profile_${p.id}_${tab.name}';
    return switch (tab) {
      KitsuProfileTab.lists =>
        KitsuListSection(userId: p.id, storageKey: key, inProfile: true, isSelf: widget.isSelf),
      KitsuProfileTab.stats => KitsuStatsSection(profile: p, storageKey: key),
      KitsuProfileTab.favourites => KitsuFavouritesSection(
          profile: p,
          isSelf: widget.isSelf,
          storageKey: key,
          profiles: widget.profiles,
          onReordered: widget.onReordered,
        ),
      KitsuProfileTab.history => KitsuHistorySection(profile: p, profiles: widget.profiles),
      KitsuProfileTab.reactions => KitsuReactionsTab(userId: p.id, profiles: widget.profiles),
      KitsuProfileTab.posts => KitsuPostsTab(
          userId: p.id,
          profiles: widget.profiles,
          pinned: p.pinnedPost == null ? null : () async => p.pinnedPost,
        ),
      KitsuProfileTab.groups => KitsuGroupsTab(userId: p.id, profiles: widget.profiles),
      KitsuProfileTab.about => KitsuAboutSection(profile: p, isSelf: widget.isSelf, storageKey: key),
      KitsuProfileTab.social => KitsuSocialSection(
          key: ValueKey((_socialList, _socialNonce)),
          userId: p.id,
          initial: _socialList,
          storageKey: key,
          profiles: widget.profiles,
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final cs = Theme.of(context).colorScheme;
    final profile = widget.profile;
    final isSelf = widget.isSelf;
    return NestedScrollView(
      controller: _scroll,
      headerSliverBuilder: (context, innerBoxIsScrolled) => [
        SliverOverlapAbsorber(
          handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
          sliver: SliverAppBar(
            pinned: true,
            automaticallyImplyLeading: widget.showBack,
            forceElevated: innerBoxIsScrolled,
            expandedHeight: kToolbarHeight + _band + _tabBarHeight,
            // Opaque and themed, as MAL's: the title, icons, tabs and status bar always sit on
            // the surface they were made for.
            backgroundColor: cs.surface,
            foregroundColor: cs.onSurface,
            title: _CollapsedTitle(profile.name),
            actions: [
              ...widget.barActions,
              AppBarMenu(
                onShare: _share,
                onOpenInBrowser: () => openInBrowser(context, profile.webUrl),
                items: [
                  if (isSelf)
                    AppBarMenuItem(
                      label: s.Prof_Edit_Profile,
                      icon: Icons.edit_outlined,
                      onTap: () => openInBrowser(context, 'https://kitsu.app/settings/profile'),
                    ),
                  AppBarMenuItem(
                    label: s.Alpp_Find_User,
                    icon: Icons.person_search_outlined,
                    onTap: () => Navigator.of(context)
                        .push(MaterialPageRoute<void>(builder: (_) => const KitsuUserSearchPage())),
                  ),
                ],
              ),
            ],
            flexibleSpace: KitsuProfileHeader(
              profile: profile,
              isSelf: isSelf,
              bottomInset: _tabBarHeight,
              social: KitsuHeaderSocial(
                followers: _followers,
                following: profile.following,
                canFollow: widget.canFollow,
                profiles: widget.profiles,
                onOpenList: _openSocial,
                // The follower count moves with the viewer's own follow.
                onFollowChanged: (following) => setState(() => _followers += following ? 1 : -1),
              ),
            ),
            bottom: KitsuProfileTabStrip(controller: _tabs, tabs: _tabList),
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

/// The user name in the toolbar, shown once the header (which carries it in large) has
/// scrolled away (MAL's collapsed title: a text colour alpha, no opacity layer).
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
