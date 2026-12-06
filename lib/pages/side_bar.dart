import 'dart:async' show unawaited;
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Anilist/anilist_notifications_page.dart'
    show openAnilistNotifications;
import 'package:mywatchlist/screens/user_profile/user_profile_view.dart' show UserProfileTab;
import 'package:mywatchlist/services/api/Anilist/anilist_notifications_service.dart'
    show AnilistUnreadCount;
import 'package:mywatchlist/services/api/MAL/mal_api.dart';
import 'package:mywatchlist/user/accounts/account_bloc.dart';
import 'package:mywatchlist/user/base_user.dart' show AuthStatus;
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/user/trackers/provider/tracker_actions.dart';
import 'package:mywatchlist/user/user_manager.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/utils/sidebar_bg_manager.dart';
import 'package:mywatchlist/utils/sidebar_extension.dart';
import 'package:mywatchlist/widgets/mal_web/message_tiles.dart' show malMessagesSidebarItem;
import 'package:mywatchlist/widgets/mal_web/notification_tiles.dart' show malNotificationsSidebarItem;
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/avatar_widget.dart';
import 'package:package_info_plus/package_info_plus.dart';

export 'package:mywatchlist/utils/sidebar_extension.dart' show SidebarMenuItem;

/// The app sidebar (DAL `AppSideBar`), shown as the home shell's end drawer.
///
/// Header with the active account (avatar, name, tracker, custom background), then the
/// user's destinations (DailyAL's profile tabs for MyAnimeList, the profile page for the
/// other trackers, then bookmarks and calendar), the app destinations
/// (settings, about) and sign in, or add an account / sign out. Every entry closes the drawer first.
class AppSidebar extends StatefulWidget {
  /// Extra destinations listed after "My space" (see `SidebarBuilder`).
  final List<SidebarMenuItem> extraItems;

  const AppSidebar({super.key, this.extraItems = const []});

  @override
  State<AppSidebar> createState() => _AppSidebarState();
}

class _AppSidebarState extends State<AppSidebar> {
  static Future<String?>? _versionFuture;

  final SidebarBackgroundManager _bgManager = SidebarBackgroundManager.instance;
  String? _backgroundImagePath;
  bool _isLoadingImage = false;

  @override
  void initState() {
    super.initState();
    _versionFuture ??= PackageInfo.fromPlatform()
        .then<String?>((info) => info.version)
        .catchError((Object _) => null);
    unawaited(_loadBackgroundImage());
  }

  Future<void> _loadBackgroundImage() async {
    try {
      final path = await _bgManager.getCurrentBackgroundImagePath();
      if (mounted && path != null) setState(() => _backgroundImagePath = path);
    } catch (e) {
      debugPrint('Sidebar background not loaded: $e');
    }
  }

  Future<void> _pickBackgroundImage() async {
    setState(() => _isLoadingImage = true);
    try {
      final path = await _bgManager.setNewBackgroundImage(context: context);
      if (mounted) {
        setState(() {
          _backgroundImagePath = path ?? _backgroundImagePath;
          _isLoadingImage = false;
        });
      }
    } catch (e) {
      debugPrint('Sidebar background not picked: $e');
      if (mounted) setState(() => _isLoadingImage = false);
    }
  }

  Future<void> _removeBackgroundImage() async {
    try {
      final success = await _bgManager.removeBackgroundImage(context: context);
      if (success && mounted) setState(() => _backgroundImagePath = null);
    } catch (e) {
      debugPrint('Sidebar background not removed: $e');
    }
  }

  /// Context that survives the drawer closing: the hosting scaffold's, else ours.
  BuildContext get _hostContext => Scaffold.maybeOf(context)?.context ?? context;

  /// Closes the drawer (when shown as one) and runs [action] with a stable context.
  void _go(void Function(BuildContext host) action) {
    final host = _hostContext;
    final scaffold = Scaffold.maybeOf(context);
    if (scaffold != null && scaffold.isEndDrawerOpen) {
      scaffold.closeEndDrawer();
    } else if (scaffold != null && scaffold.isDrawerOpen) {
      scaffold.closeDrawer();
    }
    action(host);
  }

  Future<void> _confirmLogout(AccountType tracker) async {
    final host = _hostContext;
    _go((_) {});
    if (!host.mounted) return;
    await TrackerActions.signOut(host, tracker);
  }

  List<SidebarItemPreference> _readSidebarItems(BuildContext context) {
    try {
      return context.select((PreferencesBloc b) => b.state.general.sidebarItems);
    } on ProviderNotFoundException {
      return Preferences.general.sidebarItems;
    }
  }

  List<Widget> _buildMySpaceTiles(
    BuildContext context, {
    required AccountType tracker,
    required bool signedIn,
    required String? username,
  }) {
    final isMal = signedIn && tracker == AccountType.myanimelist;
    final isAnilist = signedIn && tracker == AccountType.anilist;
    final items = _readSidebarItems(context);
    final tiles = <Widget>[];
    if (signedIn && !isMal) {
      tiles.add(_SidebarTile(
        icon: Icons.person_outline,
        title: S.current.Profile,
        onTap: () => _go((host) => unawaited(AppRoutes.openUserProfile(host,
            tracker: tracker, username: username))),
      ));
    }
    for (final pref in items) {
      if (!pref.visible) continue;
      switch (pref.item) {
        case SidebarItem.stats:
        case SidebarItem.about:
        case SidebarItem.friends:
        case SidebarItem.clubs:
        case SidebarItem.favorites:
        case SidebarItem.history:
          if (!isMal) continue;
          final tab = switch (pref.item) {
            SidebarItem.stats => UserProfileTab.stats,
            SidebarItem.about => UserProfileTab.about,
            SidebarItem.friends => UserProfileTab.friends,
            SidebarItem.clubs => UserProfileTab.clubs,
            SidebarItem.favorites => UserProfileTab.favorites,
            SidebarItem.history => UserProfileTab.history,
            _ => UserProfileTab.stats,
          };
          tiles.add(_SidebarTile(
            icon: pref.item.icon,
            title: pref.item.label,
            onTap: () => _go((host) =>
                unawaited(AppRoutes.openUserProfile(host, tracker: tracker, tab: tab))),
          ));
        case SidebarItem.bookmarks:
          tiles.add(_SidebarTile(
            icon: Icons.bookmark_outline,
            title: S.current.Bookmarks,
            onTap: () => _go((host) => unawaited(AppRoutes.openBookmarks(host, tracker: tracker))),
          ));
        case SidebarItem.calendar:
          tiles.add(_SidebarTile(
            icon: Icons.calendar_month_outlined,
            title: S.current.AnimeCalendar,
            onTap: () => _go((host) => unawaited(AppRoutes.openCalendar(host, tracker: tracker))),
          ));
        case SidebarItem.notifications:
          if (isMal) {
            final item = malNotificationsSidebarItem(_hostContext);
            tiles.add(_SidebarTile(
              icon: item.icon,
              title: item.title,
              trailing: item.trailing,
              onTap: () => _go((host) => malNotificationsSidebarItem(host).onTap()),
            ));
          } else if (isAnilist) {
            tiles.add(_SidebarTile(
              icon: Icons.notifications_none_rounded,
              title: S.current.Aln_Title,
              trailing: const _AnilistUnreadBadge(),
              onTap: () => _go((host) => unawaited(openAnilistNotifications(host))),
            ));
          }
        case SidebarItem.messages:
          if (!isMal) continue;
          final item = malMessagesSidebarItem(_hostContext);
          tiles.add(_SidebarTile(
            icon: item.icon,
            title: item.title,
            trailing: item.trailing,
            onTap: () => _go((host) => malMessagesSidebarItem(host).onTap()),
          ));
      }
    }
    return tiles;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Drawer(
      width: (MediaQuery.sizeOf(context).width * 0.85).clamp(0.0, 360.0),
      backgroundColor: theme.colorScheme.surfaceContainerLow,
      child: ListenableBuilder(
        listenable: Listenable.merge([UserManager.instance, MalApi.sessionExpired]),
        builder: (context, _) {
          final accountState = context.watch<AccountBloc>().state;
          final tracker = accountState is AccountLoaded
              ? accountState.selectedAccountType
              : AccountType.none;
          final user = UserManager.instance.getUserByTracker(tracker);
          final signedIn = user?.status == AuthStatus.AUTHENTICATED;
          final needsReLogin = (user?.needsReLogin ?? false) ||
              (tracker == AccountType.myanimelist && MalApi.sessionExpired.value);
          return ListView(
            padding: EdgeInsets.zero,
            children: [
              _buildHeader(theme, accountState, tracker,
                  signedIn: signedIn, username: user?.username),
              if (needsReLogin)
                _SessionExpiredCard(
                  tracker: tracker,
                  onSignIn: () =>
                      _go((host) => AppRoutes.signInAgain(host, tracker)),
                ),
              _GroupLabel(S.current.Sidebar_Section_Profile),
              ..._buildMySpaceTiles(
                context,
                tracker: tracker,
                signedIn: signedIn,
                username: user?.username,
              ),
              for (final item in widget.extraItems)
                _SidebarTile(
                  icon: item.icon,
                  title: item.title,
                  selected: item.isActive,
                  trailing: item.trailing,
                  onTap: () => _go((_) => item.onTap()),
                ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 28, vertical: 8),
                child: Divider(height: 1),
              ),
              _GroupLabel(S.current.Sidebar_Section_App),
              _SidebarTile(
                icon: Icons.settings_outlined,
                title: S.current.Settings,
                onTap: () => _go(AppRoutes.openSettings),
              ),
              _SidebarTile(
                icon: Icons.info_outline,
                title: S.current.About,
                onTap: () => _go(AppRoutes.openAbout),
              ),
              if (signedIn) ...[
                _SidebarTile(
                  icon: Icons.person_add_alt_1_outlined,
                  title: S.current.Sidebar_Add_Account,
                  // The login page opens in add mode: an account is already active.
                  onTap: () => _go(AppRoutes.openLogin),
                ),
                _SidebarTile(
                  icon: Icons.logout,
                  title: S.current.Logout,
                  destructive: true,
                  onTap: () => _confirmLogout(tracker),
                ),
              ] else
                _SidebarTile(
                  icon: Icons.login,
                  title: S.current.Log_In,
                  onTap: () => _go(AppRoutes.openLogin),
                ),
              _buildFooter(theme),
            ],
          );
        },
      ),
    );
  }

  Widget _buildFooter(ThemeData theme) {
    final style = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 16, 28, 24),
      child: FutureBuilder<String?>(
        future: _versionFuture,
        builder: (context, snapshot) {
          final version = snapshot.data;
          return Text(
            version == null
                ? 'MyWatchList'
                : 'MyWatchList · ${S.current.Sidebar_Version(version)}',
            style: style,
          );
        },
      ),
    );
  }

  Widget _buildHeader(
      ThemeData theme, AccountState state, AccountType tracker,
      {required bool signedIn, String? username}) {
    final colors = theme.colorScheme;
    final tokens = AppColors.of(context);
    String? avatarUrl;
    var name = S.current.Sidebar_Guest;
    if (state is AccountLoaded && tracker != AccountType.none) {
      avatarUrl = state.profileImageUrl;
      for (final account in state.availableAccounts) {
        if (account.typeAcc == tracker) name = account.name;
      }
    }
    final trackerLabel = tracker == AccountType.none
        ? S.current.Sidebar_Not_Connected
        : AppRoutes.trackerLabel(tracker);
    final topInset = MediaQuery.paddingOf(context).top;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final bgPath = _backgroundImagePath;

    return SizedBox(
      height: 176 + topInset,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (bgPath != null)
            Image(
              // Decoded at the drawer's size, never at the photo's full resolution.
              image: ResizeImage(FileImage(File(bgPath)),
                  width: (360 * dpr).round()),
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => ColoredBox(color: colors.primary),
            )
          else
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: AlignmentDirectional.topStart,
                  end: AlignmentDirectional.bottomEnd,
                  colors: [colors.primary, colors.tertiary],
                ),
              ),
            ),
          // Scrim so the name stays readable on any picture (alpha gradient, no blur).
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [tokens.imageScrim.withValues(alpha: 0.08), tokens.imageScrim],
              ),
            ),
          ),
          PositionedDirectional(
            top: topInset + 8,
            end: 8,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (bgPath != null) ...[
                  IconButton.filledTonal(
                    tooltip: S.current.Sidebar_Background_Remove,
                    icon: const Icon(Icons.delete_outline, size: 20),
                    onPressed: _isLoadingImage ? null : _removeBackgroundImage,
                  ),
                  const SizedBox(width: 4),
                ],
                IconButton.filledTonal(
                  tooltip: S.current.Sidebar_Background_Change,
                  icon: _isLoadingImage
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.wallpaper, size: 20),
                  onPressed: _isLoadingImage ? null : _pickBackgroundImage,
                ),
              ],
            ),
          ),
          PositionedDirectional(
            start: 12,
            end: 12,
            bottom: 12,
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: signedIn
                    ? () => _go((host) => AppRoutes.openUserProfile(
                          host,
                          tracker: tracker,
                          username: username,
                        ))
                    : () => _go(AppRoutes.openLogin),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  child: Row(
                    children: [
                      AvatarWidget(
                        url: avatarUrl,
                        height: 56,
                        width: 56,
                        borderColor: tokens.onImageScrim,
                        borderWidth: 2,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleLarge?.copyWith(
                                color: tokens.onImageScrim,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            GestureDetector(
                              onTap: signedIn
                                  ? () => _go(AppRoutes.openManageAccounts)
                                  : null,
                              behavior: HitTestBehavior.opaque,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Flexible(
                                    child: Text(
                                      trackerLabel,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodyMedium?.copyWith(
                                        color: tokens.onImageScrim.withValues(alpha: 0.85),
                                      ),
                                    ),
                                  ),
                                  if (signedIn) ...[
                                    const SizedBox(width: 4),
                                    Icon(
                                      Icons.swap_horiz_rounded,
                                      size: 16,
                                      color: tokens.onImageScrim.withValues(alpha: 0.85),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GroupLabel extends StatelessWidget {
  final String text;
  const _GroupLabel(this.text);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(28, 16, 16, 6),
      child: Text(
        text,
        style: theme.textTheme.labelLarge?.copyWith(
          color: theme.colorScheme.primary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _SidebarTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final VoidCallback onTap;
  final Widget? trailing;
  final bool selected;
  final bool destructive;

  const _SidebarTile({
    required this.icon,
    required this.title,
    required this.onTap,
    this.trailing,
    this.selected = false,
    this.destructive = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final color = destructive ? colors.error : null;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 1),
      child: ListTile(
        onTap: onTap,
        selected: selected,
        selectedTileColor: colors.secondaryContainer,
        shape: const StadiumBorder(),
        iconColor: color ?? colors.onSurfaceVariant,
        textColor: color,
        leading: Icon(icon),
        title: Text(title),
        trailing: trailing,
      ),
    );
  }
}

class _SessionExpiredCard extends StatelessWidget {
  final AccountType tracker;
  final VoidCallback onSignIn;
  const _SessionExpiredCard({required this.tracker, required this.onSignIn});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Material(
        color: colors.errorContainer,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 8, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.error_outline, color: colors.onErrorContainer),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      S.current.Shell_Session_Expired(
                          AppRoutes.trackerLabel(tracker)),
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(color: colors.onErrorContainer),
                    ),
                  ),
                ],
              ),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                  onPressed: onSignIn,
                  child: Text(S.current.Shell_Sign_In_Again),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AnilistUnreadBadge extends StatelessWidget {
  const _AnilistUnreadBadge();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: AnilistUnreadCount.instance,
      builder: (context, _) {
        final count = AnilistUnreadCount.instance.count;
        if (count <= 0) return const SizedBox.shrink();
        return Badge(
          backgroundColor: scheme.error,
          textColor: scheme.onError,
          label: Text(count > 99 ? '99+' : '$count'),
        );
      },
    );
  }
}
