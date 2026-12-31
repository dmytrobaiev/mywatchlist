import 'package:flutter/material.dart';
import 'package:mywatchlist/data/services/user/user_manager.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/core/widgets/common/category_toggle.dart';
import 'package:mywatchlist/ui/core/widgets/common/source_filter_chip_bar.dart';
import 'package:mywatchlist/ui/features/explore/views/mal/mal_explore_page.dart';
import 'package:mywatchlist/ui/features/home/widgets/mal/homeappbar.dart';
import 'package:mywatchlist/ui/features/library/views/anilist/anilist_forum_page.dart';
import 'package:mywatchlist/ui/features/social/views/kitsu/kitsu_forum_page.dart';
import 'package:mywatchlist/ui/features/social/views/mal/mal_forum_page.dart';
import 'package:mywatchlist/ui/features/social/widgets/anilist/social/anilist_activity_feed.dart';

/// True Catalogue.moe-style single canonical Explore screen inside [UnifiedAppShell].
///
/// Every user sees the **exact same Discover UI** ([MalExplorePage]) regardless
/// of which connected tracker is their Main List, paired with a unified
/// **Community** tab that blends MAL Forums, AniList Forum/Activity, and Kitsu
/// Feed via compact [SourceFilterChipBar] chips instead of swapping tracker apps.
class UnifiedExploreScreen extends StatefulWidget {
  const UnifiedExploreScreen({
    super.key,
    required this.tracker,
    this.bodyOverride,
    this.connectedSourcesOverride,
  });

  final AccountType tracker;

  /// Optional test hook replacing network-backed bodies.
  final Widget Function(
    BuildContext context,
    String tab,
    AccountType communitySource,
  )? bodyOverride;

  /// Optional test hook supplying connected community sources without live auth.
  final List<AccountType>? connectedSourcesOverride;

  @override
  State<UnifiedExploreScreen> createState() => _UnifiedExploreScreenState();
}

class _UnifiedExploreScreenState extends State<UnifiedExploreScreen> {
  String _tab = 'discover';
  AccountType? _selectedCommunitySource;
  bool _anilistShowActivity = false;

  List<AccountType> _communitySources() {
    if (widget.connectedSourcesOverride != null) {
      return widget.connectedSourcesOverride!;
    }
    final users = UserManager.instance;
    final out = <AccountType>[AccountType.myanimelist];
    if (users.isAuthenticated(AccountType.anilist) ||
        widget.tracker == AccountType.anilist) {
      out.add(AccountType.anilist);
    }
    if (users.isAuthenticated(AccountType.kitsu) ||
        widget.tracker == AccountType.kitsu) {
      out.add(AccountType.kitsu);
    }
    return out;
  }

  AccountType _activeSource(List<AccountType> sources) {
    final chosen = _selectedCommunitySource;
    if (chosen != null && sources.contains(chosen)) return chosen;
    if (sources.contains(widget.tracker)) return widget.tracker;
    return sources.first;
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return ListenableBuilder(
      listenable: UserManager.instance,
      builder: (context, _) {
        final sources = _communitySources();
        final activeSource = _activeSource(sources);

        return Scaffold(
          backgroundColor: Colors.transparent,
          body: Column(
            children: [
              AppBarHome(
                transparent: true,
                showSettings: true,
                titleWidget: CategoryToggle<String>(
                  style: CategoryToggleStyle.editorial,
                  items: [
                    CategoryToggleItem(value: 'discover', label: s.Explore_Title),
                    CategoryToggleItem(value: 'community', label: s.Hw_Tab_Forum),
                  ],
                  selected: _tab,
                  onSelected: (v) => setState(() => _tab = v),
                ),
              ),
              Expanded(
                child: widget.bodyOverride != null
                    ? widget.bodyOverride!(context, _tab, activeSource)
                    : _tab == 'discover'
                        ? const MalExplorePage(showAppBar: false)
                        : _buildCommunityBody(context, s, sources, activeSource),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildCommunityBody(
    BuildContext context,
    S s,
    List<AccountType> sources,
    AccountType activeSource,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SourceFilterChipBar(
          sources: sources,
          selected: activeSource,
          onSelected: (src) => setState(() => _selectedCommunitySource = src),
        ),
        if (activeSource == AccountType.anilist)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: Row(
              children: [
                ChoiceChip(
                  label: Text(s.Hw_Tab_Forum),
                  selected: !_anilistShowActivity,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => setState(() => _anilistShowActivity = false),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: Text(s.Als_Activity),
                  selected: _anilistShowActivity,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => setState(() => _anilistShowActivity = true),
                ),
              ],
            ),
          ),
        Expanded(
          child: switch (activeSource) {
            AccountType.anilist => _anilistShowActivity
                ? const AnilistActivityFeed()
                : const AnilistForumPage(embedded: true, showAppBar: false),
            AccountType.kitsu => const KitsuForumPage(showAppBar: false),
            _ => const MalForumPage(standalone: false),
          },
        ),
      ],
    );
  }
}
