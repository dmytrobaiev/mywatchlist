import 'package:flutter/material.dart';
import 'package:mywatchlist/apps/kitsu/kitsu_top_bar.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/user/base_user.dart';
import 'package:mywatchlist/user/user_kitsu_v2.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/Kitsu/kitsu_user_list_adapter.dart';
import 'package:mywatchlist/widgets/user/list/list_session.dart';
import 'package:mywatchlist/widgets/user/list/user_list_view.dart';

/// "My list" tab for Kitsu, on MyAnimeList's list: the Anime / Manga switch, status tabs with
/// counts (Kitsu's words), search in the list, the sort / filter / display sheet, list and
/// grid cards with the rating in the account's system and Kitsu's next episode date, quick
/// +1 / -1, Kitsu's edit sheet on a long press and a selection changed or removed at once.
/// Everything comes from Kitsu; the list is saved on the device, so a restart shows it at once.
///
/// The home shell also shows this page when Kitsu is not signed in; it then asks to sign in
/// instead of loading anything.
class KitsuUserPage extends StatefulWidget {
  const KitsuUserPage({super.key, this.embedded = false});

  /// The Kitsu app's "Library" tab. Pushed (false), the bar also has the Kitsu buttons.
  final bool embedded;

  @override
  State<KitsuUserPage> createState() => _KitsuUserPageState();
}

class _KitsuUserPageState extends State<KitsuUserPage> {
  final KitsuUserListAdapter _adapter = KitsuUserListAdapter();

  bool get _signedIn => UserKitsuV2.instance.status == AuthStatus.AUTHENTICATED;

  /// MyAnimeList's My List header: the switch and the list's own actions (select); pushed from
  /// Home, a back button and the Kitsu buttons too.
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
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: categorySwitch,
                ),
              ),
            ),
            ...actions,
            if (!widget.embedded) const KitsuBarActions(),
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
        listenable: UserKitsuV2.instance,
        builder: (context, _) => _signedIn
            // Rebuilt from scratch when another Kitsu account signs in.
            ? UserListView(
                session: ListSession.instance,
                key: ValueKey(UserKitsuV2.instance.username),
                adapter: _adapter,
                titleBuilder: _title,
                headerBuilder: _title,
              )
            : _SignInPrompt(title: SafeArea(bottom: false, child: _title(context, const SizedBox.shrink()))),
      ),
    );
  }
}

class _SignInPrompt extends StatelessWidget {
  final Widget title;

  const _SignInPrompt({required this.title});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final expired = UserKitsuV2.instance.needsReLogin;
    return Column(
      children: [
        title,
        Expanded(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.playlist_add_check_rounded,
                      size: 64, color: theme.colorScheme.primary),
                  const SizedBox(height: 16),
                  Text(
                    expired ? S.current.Kitsu_Session_Expired : S.current.Kitsu_List_Sign_In_Title,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    expired
                        ? S.current.Kitsu_Session_Expired_Hint
                        : S.current.Kitsu_List_Sign_In_Hint,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    onPressed: () => AppRoutes.signInAgain(context, AccountType.kitsu),
                    icon: const Icon(Icons.login_rounded),
                    label: Text(expired ? S.current.UserList_Sign_In_Again : S.current.UserList_Sign_In),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
