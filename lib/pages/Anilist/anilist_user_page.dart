import 'package:flutter/material.dart';
import 'package:mywatchlist/apps/anilist/anilist_top_bar.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/user/accounts/provider/account_manager_singleton.dart';
import 'package:mywatchlist/user/base_user.dart';
import 'package:mywatchlist/user/user_anilist_v2.dart';
import 'package:mywatchlist/widgets/Anilist/anilist_sign_in_prompt.dart';
import 'package:mywatchlist/widgets/Anilist/anilist_user_list_adapter.dart';
import 'package:mywatchlist/widgets/user/list/list_session.dart';
import 'package:mywatchlist/widgets/user/list/user_list_view.dart';

/// "My list" tab for AniList, on MyAnimeList's list: the Anime / Manga switch, status tabs
/// with counts (AniList's words), search in the list, the sort / filter / display sheet (the
/// account's custom lists are a filter, AniList's own sorts included), list and grid cards
/// with the score in the account's format and AniList's airing countdown, quick +1 (asking
/// before the last episode completes the entry), the AniList edit sheet on a long press and
/// a selection edited at once. Everything comes from AniList.
class AnilistUserPage extends StatefulWidget {
  const AnilistUserPage({super.key, this.embedded = false});

  /// The AniList app's "List" tab. Pushed (false), the bar also has the AniList buttons.
  final bool embedded;

  @override
  State<AnilistUserPage> createState() => _AnilistUserPageState();
}

class _AnilistUserPageState extends State<AnilistUserPage> {
  final AnilistUserListAdapter _adapter = AnilistUserListAdapter(askBeforeComplete: true);

  bool get _signedIn =>
      AccountManagerSingleton().selectedAcc == AccountType.anilist &&
      UserAnilistV2.instance.status == AuthStatus.AUTHENTICATED;

  /// MyAnimeList's My List header: the switch and the list's own actions (pending edits,
  /// select); pushed from Home, the AniList buttons too.
  Widget _title(BuildContext context, Widget categorySwitch, [List<Widget> actions = const []]) {
    final canPop = !widget.embedded && (ModalRoute.of(context)?.canPop ?? false);
    return SizedBox(
      height: kToolbarHeight,
      child: Padding(
        padding: EdgeInsetsDirectional.only(start: canPop ? 4 : 16, end: 8),
        child: Row(
          children: [
            if (canPop) const BackButton(),
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                // The switch shrinks rather than overflows next to the actions.
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: categorySwitch,
                ),
              ),
            ),
            ...actions,
            if (!widget.embedded) const AnilistBarActions(showSearch: false),
          ],
        ),
      ),
    );
  }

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
              adapter: _adapter,
              titleBuilder: _title,
              headerBuilder: _title,
            );
          }
          final s = S.of(context);
          final expired = UserAnilistV2.instance.needsReLogin;
          return AnilistSignInPrompt(
            title: SafeArea(bottom: false, child: _title(context, const SizedBox.shrink())),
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
