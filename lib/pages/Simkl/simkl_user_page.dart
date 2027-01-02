import 'package:flutter/material.dart';
import 'package:mywatchlist/widgets/user/list/list_session.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_discover_service.dart';
import 'package:mywatchlist/user/user_simkl_v2.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_app_bar.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_catalogue.dart' show simklKindLabel, simklToggleOrder;
import 'package:mywatchlist/widgets/Simkl/simkl_states.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_user_list_adapter.dart';
import 'package:mywatchlist/widgets/user/list/user_list_view.dart';

/// "My list" tab for Simkl: the signed-in user's movies, TV shows and anime in one list, switched
/// by the Movies / TV shows / Anime toggle of its header (status tabs with counts, search, sort
/// and filter, list and grid cards, quick +1 / -1, edit sheet).
class SimklUserPage extends StatefulWidget {
  const SimklUserPage({super.key});

  /// The switch of the list, Movies / TV shows / Anime.
  static final List<String> categories = [for (final k in simklToggleOrder) k.category];

  static String label(String category) => simklKindLabel(SimklKind.ofCategory(category));

  @override
  State<SimklUserPage> createState() => _SimklUserPageState();
}

class _SimklUserPageState extends State<SimklUserPage> {
  // Rows carry the next airing from Simkl's free calendar file (progress, next episode, countdown).
  final SimklUserListAdapter _adapter =
      SimklUserListAdapter(scheduleOf: (kind) => SimklDiscoverService.instance.calendar(kind: kind));

  /// The header: the switch alone, no shortcut buttons (the search and the rest are on the
  /// other tabs).
  Widget _title(BuildContext context, Widget categorySwitch, [List<Widget> actions = const []]) =>
      SimklAppBar(
        titleWidget: categorySwitch,
        showSearch: false,
        showBookmarks: false,
        showCalendar: false,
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
                categories: SimklUserPage.categories,
                categoryLabel: SimklUserPage.label,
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
