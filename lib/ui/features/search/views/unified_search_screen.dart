import 'package:flutter/material.dart';
import 'package:mywatchlist/data/services/user/user_manager.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/core/widgets/common/category_toggle.dart';
import 'package:mywatchlist/ui/features/search/views/general_search_screen.dart';
import 'package:mywatchlist/ui/features/search/views/search_filters.dart'
    show SearchCategory;
import 'package:mywatchlist/ui/features/search/views/simkl/simkl_search_all_page.dart';

/// True Catalogue.moe-style single canonical Search screen inside [UnifiedAppShell].
///
/// Every user searches Anime, Manga, Characters, People, Studios, Stacks, Clubs,
/// and Users through the **exact same canonical Search UI** ([GeneralSearchScreen])
/// regardless of which connected tracker is chosen as Main List.
///
/// When **Simkl** is connected (either as Main List or secondary source), a
/// compact editorial switcher exposes Simkl's live-action `TV Shows & Movies`
/// search right alongside the canonical Anime & Manga search.
class UnifiedSearchScreen extends StatefulWidget {
  const UnifiedSearchScreen({
    super.key,
    required this.tracker,
    this.bodyOverride,
    this.simklConnectedOverride,
  });

  final AccountType tracker;

  /// Optional test hook replacing network-backed search bodies.
  final Widget Function(BuildContext context, AccountType tracker, String scope)?
      bodyOverride;

  /// Optional test hook overriding Simkl connection state.
  final bool? simklConnectedOverride;

  @override
  State<UnifiedSearchScreen> createState() => _UnifiedSearchScreenState();
}

class _UnifiedSearchScreenState extends State<UnifiedSearchScreen> {
  String _scope = 'catalog'; // 'catalog' (Anime/Manga/etc.) | 'tv_movies' (Simkl)

  bool get _simklConnected =>
      widget.simklConnectedOverride ??
      (UserManager.instance.isAuthenticated(AccountType.simkl) ||
          widget.tracker == AccountType.simkl);

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return ListenableBuilder(
      listenable: UserManager.instance,
      builder: (context, _) {
        final hasSimkl = _simklConnected;
        final activeScope = hasSimkl ? _scope : 'catalog';

        final Widget body = widget.bodyOverride != null
            ? widget.bodyOverride!(context, widget.tracker, activeScope)
            : activeScope == 'tv_movies'
                ? const SimklSearchAllPage(showBackButton: false)
                : const GeneralSearchScreen(
                    category: SearchCategory.anime,
                    showBackButton: false,
                  );

        if (!hasSimkl) return body;

        return Column(
          children: [
            SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: CategoryToggle<String>(
                    style: CategoryToggleStyle.editorial,
                    items: [
                      CategoryToggleItem(
                        value: 'catalog',
                        label: '${s.Explore_Anime} & ${s.Explore_Manga}',
                      ),
                      CategoryToggleItem(
                        value: 'tv_movies',
                        label: '${s.Skm_Shows} & ${s.Skm_Movies}',
                      ),
                    ],
                    selected: activeScope,
                    onSelected: (v) => setState(() => _scope = v),
                  ),
                ),
              ),
            ),
            Expanded(
              child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                child: body,
              ),
            ),
          ],
        );
      },
    );
  }
}
