import 'package:flutter/material.dart';
import 'package:mywatchlist/ui/core/shell/adapters/anilist/anilist_top_bar.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/data/services/user/accounts/provider/account_manager_singleton.dart';
import 'package:mywatchlist/data/services/user/base_user.dart';
import 'package:mywatchlist/data/services/user/user_anilist_v2.dart';
import 'package:mywatchlist/ui/features/library/widgets/anilist/anilist_browse_screen.dart';
import 'package:mywatchlist/ui/features/library/widgets/anilist/anilist_sign_in_prompt.dart';
import 'package:mywatchlist/ui/features/library/widgets/anilist/anilist_user_list_adapter.dart';
import 'package:mywatchlist/ui/features/library/widgets/anilist/anilist_list_view.dart';
import 'package:mywatchlist/data/services/api/Anilist/anilist_discover_service.dart';
import 'package:mywatchlist/ui/core/utils/app_routes.dart';
import 'package:mywatchlist/ui/features/home/widgets/mal/homeappbar.dart';

/// "My list" tab for AniList: the signed-in user's anime and manga lists in the account's own
/// sections (Rewatching, custom lists, completed split by format), drawn with AniList's own
/// rows (score in the account's format, label rail, community %), edited with the AniList
/// editor.
class AnilistUserPage extends StatefulWidget {
  const AnilistUserPage({super.key, this.embedded = false});

  /// The AniList app's "List" tab: the Anime / Manga switch with the AniList app bar buttons.
  final bool embedded;

  @override
  State<AnilistUserPage> createState() => _AnilistUserPageState();
}

class _AnilistUserPageState extends State<AnilistUserPage> {
  final AnilistUserListAdapter _adapter = AnilistUserListAdapter();

  bool get _signedIn =>
      AccountManagerSingleton().selectedAcc == AccountType.anilist &&
      UserAnilistV2.instance.status == AuthStatus.AUTHENTICATED;

  Widget _title(BuildContext context, Widget categorySwitch) => widget.embedded
      ? Row(
          children: [
            const SizedBox(width: 12),
            // The list has its own search row: the bar keeps the bell, settings and avatar.
            categorySwitch,
            const Spacer(),
            const AnilistBarActions(showSearch: false),
          ],
        )
      : AppBarHome(
        titleWidget: categorySwitch,
        showAvatar: true,
        showSearch: true,
        showBookmarks: false,
        showCalendar: false,
        onSearchTap: () => AppRoutes.push<void>(
          context,
          const AnilistBrowseScreen(
            title: '',
            query: AnilistMediaQuery(category: 'anime', sort: 'SEARCH_MATCH'),
            searchable: true,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: ListenableBuilder(
        listenable: UserAnilistV2.instance,
        builder: (context, _) {
          if (_signedIn) return AnilistListView(adapter: _adapter, titleBuilder: _title);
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
