import 'package:flutter/material.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/list_session.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/data/services/api/SimKl/simkl_discover_service.dart';
import 'package:mywatchlist/data/services/user/user_simkl_v2.dart';
import 'package:mywatchlist/ui/features/home/widgets/mal/homeappbar.dart';
import 'package:mywatchlist/ui/features/detail/widgets/simkl/simkl_states.dart';
import 'package:mywatchlist/ui/features/library/widgets/simkl/simkl_user_list_adapter.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/user_list_view.dart';

/// "My list" tab for Simkl: the signed-in user's TV shows, anime and movies in
/// the unified list view (editorial category switch, status tabs with counts,
/// search, sort/filter/display sheet, grid and list cards, quick +1 / -1).
class SimklUserPage extends StatefulWidget {
  /// Optional single-catalogue restriction; null shows TV Shows / Anime / Movies.
  final SimklKind? kind;

  const SimklUserPage({super.key, this.kind});

  @override
  State<SimklUserPage> createState() => _SimklUserPageState();
}

class _SimklUserPageState extends State<SimklUserPage> {
  // Rows carry the next airing from Simkl's free calendar file (progress, next episode, countdown).
  final SimklUserListAdapter _adapter =
      SimklUserListAdapter(schedule: () => SimklDiscoverService.instance.calendar());

  static const List<String> categories = ['tv', 'anime', 'movie'];

  static String label(String category) => switch (category) {
        'tv' => S.current.Skm_Shows,
        'movie' => S.current.Skm_Movies,
        _ => S.current.UserList_Anime,
      };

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
        listenable: UserSimklV2.instance,
        builder: (context, _) => simklSignedIn
            ? UserListView(
                session: ListSession.instance,
                adapter: _adapter,
                titleBuilder: _title,
                headerBuilder: _title,
                categories: widget.kind == null ? categories : [widget.kind!.category],
                categoryLabel: label,
                showToolbar: widget.kind == null,
              )
            : Column(
                children: [
                  _title(context, const SizedBox.shrink()),
                  Expanded(
                    child: SimklSignInPrompt(
                      icon: Icons.playlist_add_check_rounded,
                      what: S.of(context).Sk_List_Sign_In_Hint,
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
