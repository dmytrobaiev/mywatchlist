import 'package:flutter/material.dart';
import 'package:mywatchlist/cache/bookmarks.dart' show BookmarkKind;
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Anilist/anilist_other_list_page.dart';
import 'package:mywatchlist/pages/Anilist/anilist_settings_page.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_follow_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_graphql.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_profile_service.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/user/user_anilist_v2.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/utils/web_launcher.dart';
import 'package:mywatchlist/widgets/Anilist/profile/profile_about.dart';
import 'package:mywatchlist/widgets/Anilist/profile/profile_actions.dart';
import 'package:mywatchlist/widgets/Anilist/profile/profile_favourites.dart';
import 'package:mywatchlist/widgets/Anilist/profile/profile_find_user.dart';
import 'package:mywatchlist/widgets/Anilist/profile/profile_format.dart';
import 'package:mywatchlist/widgets/Anilist/profile/profile_header.dart';
import 'package:mywatchlist/widgets/Anilist/profile/profile_history.dart';
import 'package:mywatchlist/widgets/Anilist/profile/profile_social.dart';
import 'package:mywatchlist/widgets/Anilist/profile/profile_states.dart';
import 'package:mywatchlist/widgets/Anilist/profile/profile_stats.dart';
import 'package:mywatchlist/widgets/Anilist/profile/profile_tabs.dart';
import 'package:mywatchlist/widgets/bookmarks/bookmark_button.dart';
import 'package:mywatchlist/widgets/common/app_bar_menu.dart';
import 'package:mywatchlist/widgets/common/share_builder.dart';

export 'package:mywatchlist/widgets/Anilist/profile/profile_tabs.dart' show AnilistProfileTab;

/// An AniList profile on MAL's profile UI: a pinned header (the user's AniList banner,
/// avatar, name, supporter badge, join date, follower counts, Follow and Message) over MAL's
/// icon tab strip and lazily built tabs (Lists, Stats, Social, About, Favourites, History).
/// Every number comes from AniList.
///
/// [username] null = the signed-in user. Without a [Scaffold] of its own, so it sits in the
/// home shell as well as in a pushed page. Another user's profile opens on their lists (as on
/// MAL), the own one on Stats, or on the tab left last.
class AnilistProfileView extends StatefulWidget {
  final String? username;
  final bool showBack;
  final AnilistProfileService? service;
  final AnilistFollowService? follow;

  /// Buttons shown before the menu of the header (the AniList app's bar buttons).
  final List<Widget> barActions;

  /// The tab to open on; null = the default one (see the class doc).
  final AnilistProfileTab? initialTab;

  /// Test hook: replaces the History tab's activity feed.
  final Widget? historyFeed;

  const AnilistProfileView({
    super.key,
    this.username,
    this.showBack = false,
    this.service,
    this.follow,
    this.barActions = const [],
    this.initialTab,
    this.historyFeed,
  });

  /// Tests: forget the tab left last on the own profile.
  @visibleForTesting
  static void resetLastTab() => _BodyState._lastSelfTab = null;

  @override
  State<AnilistProfileView> createState() => _AnilistProfileViewState();
}

class _AnilistProfileViewState extends State<AnilistProfileView> {
  AnilistProfile? _profile;
  Object? _error;
  int _generation = 0;

  AnilistProfileService get _service => widget.service ?? AnilistProfileService.instance;

  @override
  void initState() {
    super.initState();
    // The profile of the last visit shows at once while the fresh one loads.
    _profile = _service.kept(widget.username);
    _load();
  }

  Future<void> _load({bool force = false}) async {
    final generation = ++_generation;
    try {
      final profile = await _service.load(
        username: widget.username,
        force: force,
      );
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

  /// Pull to refresh: the profile and its statistics are read again.
  Future<void> _refresh() async {
    _service.clear();
    (widget.follow ?? AnilistFollowService.instance).clear();
    await _load(force: true);
  }

  void _retry() {
    setState(() => _error = null);
    _load(force: true);
  }

  @override
  Widget build(BuildContext context) {
    final profile = _profile;
    if (profile == null) {
      final s = S.of(context);
      final error = _error;
      return Column(
        children: [
          AppBar(
            automaticallyImplyLeading: widget.showBack,
            title: Text(widget.username ?? s.Prof_Title_Own),
            actions: widget.barActions,
          ),
          Expanded(
            child: error == null
                ? AnilistProfileLoading(label: s.Prof_Loading)
                : error is AnilistSessionExpired
                    ? AnilistProfileMessage(
                        icon: Icons.lock_outline,
                        title: s.Al_Session_Expired,
                        body: s.Al_Profile_Session_Expired_Body,
                        actionLabel: s.Al_Sign_In_Again,
                        onAction: () async {
                          await AppRoutes.signInAgain(context, AccountType.anilist);
                          if (mounted) _retry();
                        },
                      )
                    : AnilistProfileMessage(
                        icon: error is AnilistUserNotFound
                            ? Icons.person_off_outlined
                            : Icons.cloud_off_outlined,
                        title: s.Prof_Error_Title,
                        body: error is AnilistUserNotFound ? s.Prof_Not_Found_Body : s.Prof_Error_Body,
                        actionLabel: s.Prof_Retry,
                        onAction: _retry,
                      ),
          ),
        ],
      );
    }
    final own = UserAnilistV2.instance.username;
    return AnilistProfileRefresh(
      onRefresh: _refresh,
      child: _Body(
        key: ValueKey(profile.data.username.toLowerCase()),
        profile: profile,
        isSelf: widget.username == null ||
            (own != null && own.toLowerCase() == profile.data.username.toLowerCase()),
        showBack: widget.showBack,
        service: widget.service,
        follow: widget.follow,
        barActions: widget.barActions,
        initialTab: widget.initialTab,
        historyFeed: widget.historyFeed,
      ),
    );
  }
}

class _Body extends StatefulWidget {
  final AnilistProfile profile;
  final bool isSelf;
  final bool showBack;
  final AnilistProfileService? service;
  final AnilistFollowService? follow;
  final List<Widget> barActions;
  final AnilistProfileTab? initialTab;
  final Widget? historyFeed;

  const _Body({
    super.key,
    required this.profile,
    required this.isSelf,
    required this.showBack,
    this.barActions = const [],
    this.service,
    this.follow,
    this.initialTab,
    this.historyFeed,
  });

  @override
  State<_Body> createState() => _BodyState();
}

class _BodyState extends State<_Body> with SingleTickerProviderStateMixin {
  static const double _tabBarHeight = AnilistProfileTabStrip.height;

  /// The tab of the own profile left last: coming back to the Profile tab of the AniList
  /// app (which rebuilds the page) opens it again.
  static AnilistProfileTab? _lastSelfTab;

  late final List<AnilistProfileTab> _tabList = anilistProfileTabsFor(isSelf: widget.isSelf);

  late final TabController _tabs = TabController(
    length: _tabList.length,
    initialIndex: _tabList.indexOf(_openingTab),
    vsync: this,
  )..addListener(_rememberTab);

  AnilistProfileTab get _openingTab {
    final asked = widget.initialTab ??
        (widget.isSelf ? (_lastSelfTab ?? AnilistProfileTab.stats) : AnilistProfileTab.lists);
    return _tabList.contains(asked) ? asked : _tabList.first;
  }

  void _rememberTab() {
    if (widget.isSelf && !_tabs.indexIsChanging) _lastSelfTab = _tabList[_tabs.index];
  }

  /// "Details expanded" off = the header opens collapsed, as on MAL's profile.
  late final ScrollController _scroll = ScrollController(
    initialScrollOffset: Preferences.general.detailsExpanded
        ? 0
        : AnilistProfileHeader.bandHeight(isSelf: widget.isSelf),
  );

  int? _followers;
  int? _following;
  late bool _isFollowing = widget.profile.isFollowing;
  AnilistSocialList _socialList = AnilistSocialList.followers;
  int _socialNonce = 0;

  AnilistFollowService get _follow => widget.follow ?? AnilistFollowService.instance;

  @override
  void initState() {
    super.initState();
    final id = widget.profile.data.id;
    if (id > 0) {
      // Decoration: a failure leaves the counts as dashes.
      _follow.counts(id).then((c) {
        if (mounted) {
          setState(() {
            _followers = c.followers;
            _following = c.following;
          });
        }
      }).catchError((Object _) {});
    }
  }

  @override
  void dispose() {
    _tabs.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _openSocial(AnilistSocialList list) {
    setState(() {
      _socialList = list;
      _socialNonce++;
    });
    _tabs.animateTo(_tabList.indexOf(AnilistProfileTab.social));
  }

  void _message() {
    final p = widget.profile;
    showAnilistMessage(context,
        recipientId: p.data.id, name: p.data.username, service: widget.follow);
  }

  void _share() {
    final p = widget.profile;
    final s = S.current;
    String line(String label, AnilistListStats stats) =>
        '$label: ${s.Prof_Entry_Count(stats.totalEntries)}'
        '${(stats.meanScore ?? 0) > 0 ? ' · ${anilistMean(stats.meanScore)}' : ''}';
    final summary = [
      if (p.anime.list.totalEntries > 0) line(s.Prof_Anime, p.anime.list),
      if (p.manga.list.totalEntries > 0) line(s.Prof_Manga, p.manga.list),
    ].join('\n');
    showShareBuilder(
      context,
      subject: p.data.username,
      fields: [
        ShareField(label: s.Prof_Share_Name, value: p.data.username, labelled: false),
        ShareField(label: s.Prof_Share_Link, value: p.url, labelled: false),
        if (summary.isNotEmpty)
          ShareField(label: s.Prof_Share_Stats, value: summary, labelled: false),
      ],
    );
  }

  Widget _tabBody(AnilistProfileTab tab) {
    final p = widget.profile;
    final key = 'al_profile_${p.data.username}_${tab.name}';
    return switch (tab) {
      AnilistProfileTab.lists => AnilistListSection(
          username: p.data.username,
          storageKey: key,
          inProfile: true,
          isSelf: widget.isSelf,
        ),
      AnilistProfileTab.stats =>
        AnilistStatsSection(profile: p, storageKey: key, service: widget.service),
      AnilistProfileTab.social => AnilistSocialSection(
          key: ValueKey((_socialList, _socialNonce)),
          userId: p.data.id,
          username: p.data.username,
          isSelf: widget.isSelf,
          initial: _socialList,
          service: widget.follow,
          storageKey: key,
        ),
      AnilistProfileTab.about =>
        AnilistAboutSection(profile: p, isSelf: widget.isSelf, storageKey: key),
      AnilistProfileTab.favourites => AnilistFavouritesSection(
          profile: p, isSelf: widget.isSelf, storageKey: key, service: widget.service),
      AnilistProfileTab.history => AnilistHistorySection(
          profile: p, isSelf: widget.isSelf, service: widget.service, feed: widget.historyFeed),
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
            expandedHeight:
                kToolbarHeight + AnilistProfileHeader.bandHeight(isSelf: isSelf) + _tabBarHeight,
            // Opaque and themed, as MAL's: the title, icons, tabs and status bar always sit
            // on the surface they were made for.
            backgroundColor: cs.surface,
            foregroundColor: cs.onSurface,
            title: _CollapsedTitle(profile.data.username),
            actions: [
              ...widget.barActions,
              if (!isSelf)
                BookmarkButton(
                  tracker: AccountType.anilist.name,
                  kind: BookmarkKind.user,
                  id: profile.data.username,
                  title: profile.data.username,
                  imageUrl: profile.data.pictureUrl,
                ),
              AppBarMenu(
                onShare: _share,
                onOpenInBrowser: () => openInBrowser(context, profile.url),
                items: [
                  if (isSelf)
                    AppBarMenuItem(
                      label: s.Prof_Edit_Profile,
                      icon: Icons.edit_outlined,
                      onTap: () => AppRoutes.push<void>(context, const AnilistSettingsPage()),
                    )
                  else if (profile.data.id > 0)
                    AppBarMenuItem(
                      label: s.Alpp_Message,
                      icon: Icons.mail_outline_rounded,
                      onTap: _message,
                    ),
                  AppBarMenuItem(
                    label: s.Alpp_Find_User,
                    icon: Icons.person_search_outlined,
                    onTap: () =>
                        AppRoutes.push<void>(context, AnilistFindUserPage(service: widget.follow)),
                  ),
                ],
              ),
            ],
            flexibleSpace: AnilistProfileHeader(
              profile: profile,
              isSelf: isSelf,
              bottomInset: _tabBarHeight,
              social: AnilistHeaderSocial(
                followers: _followers,
                following: _following,
                isFollowing: _isFollowing,
                service: widget.follow,
                onOpenList: _openSocial,
                onMessage: _message,
                onFollowChanged: (state) {
                  setState(() {
                    // The follower count moves with the viewer's own follow.
                    if (_followers != null && state.isFollowing != _isFollowing) {
                      _followers = _followers! + (state.isFollowing ? 1 : -1);
                    }
                    _isFollowing = state.isFollowing;
                  });
                },
              ),
            ),
            bottom: AnilistProfileTabStrip(controller: _tabs, tabs: _tabList),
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
  final String username;

  const _CollapsedTitle(this.username);

  @override
  Widget build(BuildContext context) {
    final settings = context.dependOnInheritedWidgetOfExactType<FlexibleSpaceBarSettings>();
    final style = DefaultTextStyle.of(context).style;
    var visible = 1.0;
    if (settings != null && settings.maxExtent > settings.minExtent) {
      final expanded = ((settings.currentExtent - settings.minExtent) /
              (settings.maxExtent - settings.minExtent))
          .clamp(0.0, 1.0);
      visible = ((1 - expanded) * 3 - 2).clamp(0.0, 1.0);
    }
    final color = style.color ?? Theme.of(context).colorScheme.onSurface;
    return Text(
      username,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style.copyWith(color: color.withValues(alpha: color.a * visible)),
    );
  }
}
