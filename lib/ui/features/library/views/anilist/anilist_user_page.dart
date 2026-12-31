import 'package:flutter/material.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/data/services/user/accounts/active_tracker_session.dart';
import 'package:mywatchlist/data/services/user/base_user.dart';
import 'package:mywatchlist/data/services/user/user_anilist_v2.dart';
import 'package:mywatchlist/ui/features/library/widgets/anilist/anilist_sign_in_prompt.dart';
import 'package:mywatchlist/ui/features/library/widgets/anilist/anilist_user_list_adapter.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/list_session.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/user_list_view.dart';
import 'package:mywatchlist/ui/features/home/widgets/mal/homeappbar.dart';

/// "My list" tab for AniList: the signed-in user's anime and manga lists in
/// the unified [UserListView] (shared editorial header, persistent SQLite
/// offline cache, search pill, Sort/Filter/Display sheet, grid & list cards,
/// quick +1 / -1, and AniList's native 16-field entry editor).
class AnilistUserPage extends StatefulWidget {
  const AnilistUserPage({super.key, this.embedded = false});

  /// Kept for source compatibility; AniList now uses the unified shell header.
  final bool embedded;

  @override
  State<AnilistUserPage> createState() => _AnilistUserPageState();
}

class _AnilistUserPageState extends State<AnilistUserPage> {
  final AnilistUserListAdapter _adapter = AnilistUserListAdapter();

  bool get _signedIn =>
      ActiveTrackerSession.current.active == AccountType.anilist &&
      UserAnilistV2.instance.status == AuthStatus.AUTHENTICATED;

  Widget _title(
    BuildContext context,
    Widget categorySwitch, [
    List<Widget> actions = const [],
  ]) =>
      AppBarHome(
        titleWidget: categorySwitch,
        showAvatar: false,
        showSearch: false,
        showBookmarks: false,
        showCalendar: false,
        showNotifications: false,
        showSettings: false,
        trailingActions: actions,
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: ListenableBuilder(
        listenable: UserAnilistV2.instance,
        builder: (context, _) {
          if (_signedIn) {
            return UserListView(
              session: ListSession.instance,
              key: ValueKey(UserAnilistV2.instance.username),
              adapter: _adapter,
              titleBuilder: _title,
              headerBuilder: _title,
            );
          }
          final s = S.of(context);
          final expired = UserAnilistV2.instance.needsReLogin;
          return AnilistSignInPrompt(
            title: _title(context, const SizedBox.shrink()),
            icon: Icons.playlist_add_check_rounded,
            heading: expired ? s.Al_Session_Expired : s.Al_List_Sign_In_Title,
            hint: expired ? s.Al_Session_Expired_Hint : s.Al_List_Sign_In_Hint,
            expired: expired,
          );
        },
      ),
    );
  }
}
