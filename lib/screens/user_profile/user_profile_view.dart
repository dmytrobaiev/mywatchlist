import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mwl_commons/mwl_commons.dart' show UserAboutHtml;
import 'package:mywatchlist/screens/user_profile/sections/profile_tabs_source.dart';
import 'package:mywatchlist/utils/sidebar_bg_manager.dart';
import 'package:mywatchlist/cache/bookmarks.dart' show BookmarkKind;
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/mal_web/messages_screen.dart' show openComposeMalMessage;
import 'package:mywatchlist/screens/user_profile/sections/about_section.dart';
import 'package:mywatchlist/screens/user_profile/sections/clubs_section.dart';
import 'package:mywatchlist/screens/user_profile/sections/comments_section.dart';
import 'package:mywatchlist/screens/user_profile/sections/favorites_section.dart';
import 'package:mywatchlist/screens/user_profile/sections/friends_section.dart';
import 'package:mywatchlist/screens/user_profile/sections/history_section.dart';
import 'package:mywatchlist/screens/user_profile/sections/list_section.dart';
import 'package:mywatchlist/screens/user_profile/sections/reviews_section.dart';
import 'package:mywatchlist/screens/user_profile/sections/stats_section.dart';
import 'package:mywatchlist/screens/user_profile/sections/weekly_section.dart';
import 'package:mywatchlist/screens/user_profile/user_profile_data.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/utils/web_launcher.dart';
import 'package:mywatchlist/widgets/bookmarks/bookmark_button.dart';
import 'package:mywatchlist/widgets/common/app_bar_menu.dart';
import 'package:mywatchlist/widgets/common/share_builder.dart';
import 'package:mywatchlist/widgets/user/profile/profile_format.dart';
import 'package:mywatchlist/widgets/user/profile/profile_header.dart';
import 'package:mywatchlist/widgets/user/profile/profile_states.dart';
import 'package:mywatchlist/widgets/user/profile/report_user.dart';

/// The tabs of a profile, in display order. [list] is only on another user's profile (first,
/// like DailyAL), [weekly] only on your own.
enum UserProfileTab {
  list,
  stats,
  friends,
  clubs,
  about,
  favorites,
  history,
  comments,
  reviews,
  recommendations,
  stacks,
  blog,
  weekly,
}

/// The tabs shown on a profile ([isSelf] = the signed-in user's).
List<UserProfileTab> profileTabsFor({required bool isSelf}) {
  final hideClubs = Preferences.content.hideClubsOnProfiles;
  return [
    for (final tab in UserProfileTab.values)
      if ((tab != UserProfileTab.list || !isSelf) &&
          (tab != UserProfileTab.weekly || isSelf) &&
          !(hideClubs && tab == UserProfileTab.clubs))
        tab,
  ];
}

/// The tab a profile opens on: another user's opens on their list unless a tab other than
/// the default Stats is asked (DailyAL always opens a user on the list).
UserProfileTab openingProfileTab(UserProfileTab asked, {required bool isSelf}) {
  final tabs = profileTabsFor(isSelf: isSelf);
  if (!isSelf && asked == UserProfileTab.stats) return UserProfileTab.list;
  return tabs.contains(asked) ? asked : tabs.first;
}

/// A MyAnimeList profile: pinned header (background, avatar, name) over lazily built tabs
/// behind DailyAL's icon strip. [username] null = the signed-in user. Without a [Scaffold] of
/// its own so it can sit in the home shell as well as in [UserProfileScreen].
class UserProfileView extends StatefulWidget {
  final String? username;
  final bool showBack;
  final UserProfileTab initialTab;

  const UserProfileView({
    super.key,
    this.username,
    this.showBack = false,
    this.initialTab = UserProfileTab.stats,
  });

  @override
  State<UserProfileView> createState() => _UserProfileViewState();
}

class _UserProfileViewState extends State<UserProfileView> {
  StreamSubscription<UserProfileData>? _sub;
  UserProfileData? _data;
  Object? _error;

  bool get _isSelf => widget.username == null;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  /// Shows each value as it comes: the official MAL data first, Jikan merged afterwards.
  void _listen({bool force = false}) {
    _sub?.cancel();
    _sub = UserProfileRepository.instance.watch(widget.username, forceRefresh: force).listen(
      (data) {
        if (mounted)
          setState(() {
            _data = data;
            _error = null;
          });
      },
      onError: (Object e) {
        // A refresh that fails keeps the profile already on screen.
        if (mounted && _data == null) setState(() => _error = e);
      },
    );
  }

  void _reload({bool force = false}) {
    setState(() => _error = null);
    // A forced reload asks again for the tabs kept for the session too.
    final name = widget.username ?? _data?.username;
    if (force && name != null) ProfileTabsSource.forget(name);
    _listen(force: force);
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    final error = _error;
    if (data == null) {
      final s = S.of(context);
      return _Frame(
        title: widget.username ?? s.Prof_Title_Own,
        showBack: widget.showBack,
        isSelf: _isSelf,
        child: error == null
            ? ProfileLoading(label: s.Prof_Loading)
            : ProfileErrorView(
                error: error,
                onRetry: () => _reload(force: true),
                onSignIn: () async {
                  await AppRoutes.signInAgain(context, AccountType.myanimelist);
                  if (mounted) _reload(force: true);
                },
              ),
      );
    }
    return _ProfileBody(
      key: ValueKey(data.username.toLowerCase()),
      data: data,
      isSelf: _isSelf,
      showBack: widget.showBack,
      initialTab: widget.initialTab,
      onRetryExtras: () => _reload(force: true),
    );
  }
}

/// Title bar over a centered state (loading or error).
class _Frame extends StatelessWidget {
  final String title;
  final bool showBack;
  final bool isSelf;
  final Widget child;

  const _Frame({
    required this.title,
    required this.showBack,
    required this.isSelf,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        AppBar(
          automaticallyImplyLeading: showBack,
          title: Text(title),
          // No automatic ☰ for the home shell's end drawer (an empty list keeps it).
          actions: [
            if (isSelf)
              IconButton(
                tooltip: S.of(context).Settings,
                icon: const Icon(Icons.settings_outlined),
                onPressed: () => AppRoutes.openSettings(context),
              )
            else
              const SizedBox.shrink(),
          ],
        ),
        Expanded(child: child),
      ],
    );
  }
}

class _ProfileBody extends StatefulWidget {
  final UserProfileData data;
  final bool isSelf;
  final bool showBack;
  final UserProfileTab initialTab;

  const _ProfileBody({
    super.key,
    required this.data,
    required this.isSelf,
    required this.showBack,
    required this.initialTab,
    required this.onRetryExtras,
  });

  /// Asks again for the Jikan part (manga numbers, favorites) when it failed.
  final VoidCallback onRetryExtras;

  @override
  State<_ProfileBody> createState() => _ProfileBodyState();
}

class _ProfileBodyState extends State<_ProfileBody> with SingleTickerProviderStateMixin {
  static const double _tabBarHeight = 48;

  late final List<UserProfileTab> _tabList = profileTabsFor(isSelf: widget.isSelf);

  /// The tab of the own profile left last: coming back to the Profile tab of the home
  /// bar (which rebuilds the page) opens it again instead of Stats.
  static UserProfileTab? _lastSelfTab;

  late final TabController _tabs = TabController(
    length: _tabList.length,
    initialIndex: _tabList.indexOf(openingProfileTab(
      widget.isSelf && widget.initialTab == UserProfileTab.stats
          ? (_lastSelfTab ?? widget.initialTab)
          : widget.initialTab,
      isSelf: widget.isSelf,
    )),
    vsync: this,
  )..addListener(_rememberTab);

  void _rememberTab() {
    if (widget.isSelf && !_tabs.indexIsChanging) _lastSelfTab = _tabList[_tabs.index];
  }

  /// "Details expanded" off = the header opens collapsed (DailyAL `detailsExpanded`).
  late final ScrollController _scroll = ScrollController(
    initialScrollOffset: Preferences.general.detailsExpanded ? 0 : ProfileHeader.bandHeight,
  );

  @override
  void dispose() {
    _tabs.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Widget _tabBody(UserProfileTab tab) {
    final data = widget.data;
    return switch (tab) {
      UserProfileTab.list =>
        ListSection(username: data.username, anime: data.anime, manga: data.manga),
      UserProfileTab.stats =>
        StatsSection(data: data, isSelf: widget.isSelf, onRetryExtras: widget.onRetryExtras),
      UserProfileTab.friends => FriendsSection(username: data.username),
      UserProfileTab.clubs => ClubsSection(username: data.username),
      UserProfileTab.about => AboutSection(
          username: data.username,
          isSelf: widget.isSelf,
          timezone: data.timezone,
          fromPage: data.about == null
              ? null
              : UserAboutHtml(about: data.about, modern: data.aboutModern),
        ),
      UserProfileTab.favorites => FavoritesSection(
          favorites: data.favorites,
          username: data.username,
          extras: data.extras,
          onRetry: widget.onRetryExtras,
        ),
      UserProfileTab.history => HistorySection(username: data.username),
      UserProfileTab.comments => CommentsSection(username: data.username),
      UserProfileTab.reviews => ReviewsSection(username: data.username),
      UserProfileTab.recommendations => RecommendationsSection(username: data.username),
      UserProfileTab.stacks => StacksSection(username: data.username),
      UserProfileTab.blog => BlogSection(username: data.username),
      UserProfileTab.weekly => const WeeklySection(),
    };
  }

  void _share() {
    final data = widget.data;
    final s = S.current;
    final anime = data.anime;
    final manga = data.manga;
    final summary = [
      if (anime.totalEntries > 0)
        '${s.Prof_Anime}: ${s.Prof_Entry_Count(anime.totalEntries)}'
            '${(anime.meanScore ?? 0) > 0 ? ' · ${profileMean(anime.meanScore)}' : ''}',
      if (manga.totalEntries > 0)
        '${s.Prof_Manga}: ${s.Prof_Entry_Count(manga.totalEntries)}'
            '${(manga.meanScore ?? 0) > 0 ? ' · ${profileMean(manga.meanScore)}' : ''}',
    ].join('\n');
    showShareBuilder(
      context,
      subject: data.username,
      fields: [
        ShareField(label: s.Prof_Share_Name, value: data.username, labelled: false),
        ShareField(label: s.Prof_Share_Link, value: data.profileUrl, labelled: false),
        if (summary.isNotEmpty)
          ShareField(label: s.Prof_Share_Stats, value: summary, labelled: false),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final cs = Theme.of(context).colorScheme;
    final data = widget.data;

    return NestedScrollView(
      controller: _scroll,
      headerSliverBuilder: (context, innerBoxIsScrolled) => [
        SliverOverlapAbsorber(
          handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
          sliver: SliverAppBar(
            pinned: true,
            automaticallyImplyLeading: widget.showBack,
            forceElevated: innerBoxIsScrolled,
            expandedHeight: kToolbarHeight + ProfileHeader.bandHeight + _tabBarHeight,
            // Opaque and themed: the title, icons, tabs and status bar (the app bar theme's
            // overlay style) always sit on the surface they were made for.
            backgroundColor: cs.surface,
            foregroundColor: cs.onSurface,
            title: _CollapsedTitle(data.username),
            actions: [
              if (!widget.isSelf)
                BookmarkButton(
                  tracker: AccountType.myanimelist.name,
                  kind: BookmarkKind.user,
                  id: data.username,
                  title: data.username,
                  imageUrl: data.pictureUrl,
                ),
              AppBarMenu(
                onShare: _share,
                onOpenInBrowser: () => openInBrowser(context, data.profileUrl),
                items: [
                  if (widget.isSelf) ...[
                    AppBarMenuItem(
                      label: s.Prof_Edit_Profile,
                      icon: Icons.edit_outlined,
                      onTap: () => openLink(context, 'https://myanimelist.net/editprofile.php'),
                    ),
                    // The banner shared with MyWatchList users (set from the sidebar before).
                    AppBarMenuItem(
                      label: S.current.Prof_Banner_Change,
                      icon: Icons.wallpaper_outlined,
                      onTap: () => SidebarBackgroundManager.instance.setNewBackgroundImage(context: context),
                    ),
                    AppBarMenuItem(
                      label: S.current.Prof_Banner_Remove,
                      icon: Icons.hide_image_outlined,
                      onTap: () => SidebarBackgroundManager.instance.removeBackgroundImage(context: context),
                    ),
                  ] else ...[
                    AppBarMenuItem(
                      label: s.Pm_Message,
                      icon: Icons.mail_outline_rounded,
                      onTap: () => openComposeMalMessage(context, to: data.username),
                    ),
                    if (data.id != 0)
                      AppBarMenuItem(
                        label: s.Prof_Report_Action,
                        icon: Icons.flag_outlined,
                        onTap: () => reportUser(
                          context,
                          userId: data.id,
                          username: data.username,
                          pictureUrl: data.pictureUrl,
                        ),
                      ),
                  ],
                ],
              ),
              if (widget.isSelf)
                IconButton(
                  tooltip: s.Settings,
                  icon: const Icon(Icons.settings_outlined),
                  onPressed: () => AppRoutes.openSettings(context),
                ),
            ],
            flexibleSpace: ProfileHeader(
              data: data,
              isSelf: widget.isSelf,
              bottomInset: _tabBarHeight,
            ),
            bottom: ProfileTabStrip(controller: _tabs, tabs: _tabList),
          ),
        ),
      ],
      body: TabBarView(
        controller: _tabs,
        children: [
          for (final tab in _tabList) _tabBody(tab),
        ],
      ),
    );
  }
}

/// The user name in the toolbar, shown once the header (which carries the name in large) has
/// scrolled away. Reads the app bar's extent itself, so only this text repaints while
/// scrolling; the fade is a text colour alpha, not an opacity layer.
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
      // Fully shown in the last third of the collapse.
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

/// Label and icon of a profile tab (DailyAL's icons where it has the tab).
(String, IconData) profileTabLook(UserProfileTab tab, S s) => switch (tab) {
      UserProfileTab.list => (s.Pl_Tab_List, Icons.view_list_rounded),
      UserProfileTab.stats => (s.Prof_Tab_Stats, Icons.stacked_bar_chart_rounded),
      UserProfileTab.friends => (s.Prof_Tab_Friends, Icons.people_alt_rounded),
      UserProfileTab.clubs => (s.Prof_Tab_Clubs, Icons.castle_rounded),
      UserProfileTab.about => (s.Prof_Tab_About, Icons.info_rounded),
      UserProfileTab.favorites => (s.Prof_Tab_Favorites, Icons.favorite_rounded),
      UserProfileTab.history => (s.Prof_Tab_History, Icons.history_rounded),
      UserProfileTab.comments => (s.Ms_Comments_Tab, Icons.forum_rounded),
      UserProfileTab.reviews => (s.Reviews, Icons.rate_review_rounded),
      UserProfileTab.recommendations => (s.Recommendations, Icons.thumbs_up_down_rounded),
      UserProfileTab.stacks => (s.Interest_Stacks, Icons.collections_bookmark_rounded),
      UserProfileTab.blog => (s.Mpe_Tab_Blog, Icons.article_rounded),
      UserProfileTab.weekly => (s.Pl_Tab_Weekly, Icons.weekend_rounded),
    };

/// DailyAL's profile tab strip: one icon per tab, the selected one widened into a tonal
/// pill with its label, so every tab fits on a phone. Driven directly by
/// [TabController.animation] so swipe gestures expand/collapse pills and track horizontal
/// scroll 1:1 in real time with zero settle delay.
class ProfileTabStrip extends StatefulWidget implements PreferredSizeWidget {
  final TabController controller;
  final List<UserProfileTab> tabs;

  const ProfileTabStrip({super.key, required this.controller, required this.tabs});

  @override
  Size get preferredSize => const Size.fromHeight(48);

  @override
  State<ProfileTabStrip> createState() => _ProfileTabStripState();
}

class _ProfileTabStripState extends State<ProfileTabStrip> {
  final GlobalKey _stripKey = GlobalKey();
  final ScrollController _stripScroll = ScrollController();
  late List<GlobalKey> _keys = [for (final _ in widget.tabs) GlobalKey()];
  bool _scrollSyncScheduled = false;
  bool _userScrollingStrip = false;

  Animation<double>? get _animation => widget.controller.animation;

  @override
  void initState() {
    super.initState();
    _animation?.addListener(_onAnimationTick);
    _scheduleScrollSync();
  }

  @override
  void didUpdateWidget(ProfileTabStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.animation?.removeListener(_onAnimationTick);
      _animation?.addListener(_onAnimationTick);
      _scheduleScrollSync();
    }
    if (oldWidget.tabs.length != widget.tabs.length) {
      _keys = [for (final _ in widget.tabs) GlobalKey()];
      _scheduleScrollSync();
    }
  }

  @override
  void dispose() {
    _animation?.removeListener(_onAnimationTick);
    _stripScroll.dispose();
    super.dispose();
  }

  void _onAnimationTick() {
    if (_userScrollingStrip) return;
    _scheduleScrollSync();
  }

  void _scheduleScrollSync() {
    if (_scrollSyncScheduled) return;
    _scrollSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollSyncScheduled = false;
      _syncScroll();
    });
  }

  double? _tabCenterInScrollSpace(int index, RenderBox stripBox) {
    if (index < 0 || index >= _keys.length) return null;
    final ctx = _keys[index].currentContext;
    if (ctx == null || !ctx.mounted) return null;
    final render = ctx.findRenderObject();
    if (render is! RenderBox || !render.hasSize) return null;
    final topLeft = render.localToGlobal(Offset.zero, ancestor: stripBox);
    return _stripScroll.offset + topLeft.dx + render.size.width / 2;
  }

  void _syncScroll() {
    if (!mounted || !_stripScroll.hasClients || _userScrollingStrip || widget.tabs.isEmpty) {
      return;
    }
    final stripObj = _stripKey.currentContext?.findRenderObject();
    if (stripObj is! RenderBox || !stripObj.hasSize) return;
    final maxIdx = widget.tabs.length - 1;
    final value = (_animation?.value ?? widget.controller.index.toDouble())
        .clamp(0.0, maxIdx.toDouble());
    final leftIdx = value.floor();
    final rightIdx = value.ceil();
    final frac = value - leftIdx;
    final leftCenter = _tabCenterInScrollSpace(leftIdx, stripObj);
    final rightCenter = _tabCenterInScrollSpace(rightIdx, stripObj);
    if (leftCenter == null && rightCenter == null) return;
    final targetCenter = leftCenter != null && rightCenter != null
        ? leftCenter + (rightCenter - leftCenter) * frac
        : (leftCenter ?? rightCenter!);
    final desired = (targetCenter - stripObj.size.width / 2)
        .clamp(0.0, _stripScroll.position.maxScrollExtent);
    if ((desired - _stripScroll.offset).abs() > 0.5) {
      _stripScroll.jumpTo(desired);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final cs = Theme.of(context).colorScheme;
    final labelStyle = Theme.of(context).textTheme.labelLarge;
    final anim = _animation;
    return SizedBox(
      key: _stripKey,
      height: 48,
      child: NotificationListener<UserScrollNotification>(
        onNotification: (n) {
          _userScrollingStrip = n.direction.index != 0;
          return false;
        },
        child: SingleChildScrollView(
          controller: _stripScroll,
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: AnimatedBuilder(
            animation: anim ?? widget.controller,
            builder: (context, _) {
              final value = anim?.value ?? widget.controller.index.toDouble();
              return Row(
                children: [
                  for (final (i, tab) in widget.tabs.indexed)
                    Padding(
                      key: _keys[i],
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: _StripButton(
                        icon: profileTabLook(tab, s).$2,
                        label: profileTabLook(tab, s).$1,
                        progress: (1.0 - (value - i).abs()).clamp(0.0, 1.0),
                        colors: cs,
                        labelStyle: labelStyle,
                        onTap: () {
                          _userScrollingStrip = false;
                          widget.controller.animateTo(i);
                        },
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _StripButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final double progress;
  final ColorScheme colors;
  final TextStyle? labelStyle;
  final VoidCallback onTap;

  const _StripButton({
    required this.icon,
    required this.label,
    required this.progress,
    required this.colors,
    required this.labelStyle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final t = progress.clamp(0.0, 1.0);
    final selected = t >= 0.5;
    final foreground = Color.lerp(colors.onSurfaceVariant, colors.onSecondaryContainer, t)!;
    final background = Color.lerp(Colors.transparent, colors.secondaryContainer, t)!;
    final horizPad = 10.0 + 4.0 * t;
    const radius = BorderRadius.all(Radius.circular(18));
    return Semantics(
      selected: selected,
      button: true,
      label: label,
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        child: Material(
          color: background,
          borderRadius: radius,
          child: InkWell(
            borderRadius: radius,
            onTap: onTap,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: horizPad, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 20, color: foreground),
                  if (t > 0.001)
                    ClipRect(
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        widthFactor: t,
                        child: Opacity(
                          opacity: t,
                          child: Padding(
                            padding: const EdgeInsetsDirectional.only(start: 8),
                            child: Text(
                              label,
                              maxLines: 1,
                              softWrap: false,
                              style: labelStyle?.copyWith(color: foreground),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
