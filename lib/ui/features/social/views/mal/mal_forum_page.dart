import 'package:flutter/material.dart';
import 'package:mywatchlist/ui/core/widgets/common/locked_refresh_indicator.dart';
import 'package:mywatchlist/data/cache/session_memo.dart';
import 'package:mywatchlist/domain/models/constants.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/features/social/views/forum/forum_topics_screen.dart';
import 'package:mywatchlist/data/services/api/MAL/mal_forum_api.dart';
import 'package:mywatchlist/data/services/api/MAL/models/forum/forum_models.dart';
import 'package:mywatchlist/data/services/user/preferences/preferences.dart';
import 'package:mywatchlist/ui/core/utils/app_routes.dart';
import 'package:mywatchlist/ui/core/utils/web_launcher.dart';
import 'package:mywatchlist/ui/features/home/widgets/mal/homeappbar.dart';
import 'package:mywatchlist/ui/features/social/widgets/forum/board_widget.dart';
import 'package:mywatchlist/ui/features/social/widgets/forum/club_list_widget.dart';
import 'package:mywatchlist/ui/features/social/widgets/forum/forum_common.dart';
import 'package:mywatchlist/ui/features/social/widgets/forum/forum_topic_widget.dart';

/// The discussion boards the Forums tab shows first: label, MAL board id.
class _Discussion {
  final String Function() label;
  final int boardId;

  const _Discussion(this.label, this.boardId);
}

/// What one board's topics are doing: loading, loaded or failed.
class _Slot {
  List<ForumTopicsData>? topics;
  bool failed = false;
}

/// The Forums page: forum categories and recent discussions, and MAL's club list.
class MalForumPage extends StatefulWidget {
  final int initialTab;
  final bool standalone;

  const MalForumPage({
    super.key,
    this.initialTab = 0,
    this.standalone = true,
  });

  @override
  State<MalForumPage> createState() => _MalForumPageState();
}

class _MalForumPageState extends State<MalForumPage> with SingleTickerProviderStateMixin {
  static final _discussions = [
    _Discussion(() => S.current.Fc_Disc_Anime, 1),
    _Discussion(() => S.current.Fc_Disc_Manga, 2),
    _Discussion(() => S.current.Fc_Disc_Series, 15),
    _Discussion(() => S.current.Fc_Disc_News, 5),
    _Discussion(() => S.current.Fc_Disc_Db, 6),
  ];

  late final bool _showForums;
  late final bool _showClubs;
  TabController? _tabController;
  late final PageController _boardsController;
  final _forumApi = MalForumApi();
  final RefreshLockController _refreshLock = RefreshLockController();

  int _discussionIndex = 0;
  Categories? _categories;
  bool _categoriesFailed = false;
  late final List<_Slot> _slots;
  int _generation = 0;

  /// What the tab read this session: coming back to it shows the boards and the topics
  /// without asking MAL. The boards hardly change; topics are asked again after a few
  /// minutes. A pull to refresh asks at once. Failures are not kept.
  static final SessionMemo<Categories> _boardsMemo = SessionMemo(
      keepFor: const Duration(hours: 6), maxEntries: 1, isComplete: (c) => c.forums != null);
  static final SessionMemo<ForumTopics> _topicsMemo =
      SessionMemo(keepFor: const Duration(minutes: 5), maxEntries: 8);

  @override
  void initState() {
    super.initState();
    _showForums = !Preferences.content.hideForums;
    _showClubs = !Preferences.content.hideClubs;
    if (_showForums && _showClubs) {
      _tabController = TabController(
        length: 2,
        initialIndex: widget.initialTab.clamp(0, 1),
        vsync: this,
      );
    }
    _boardsController = PageController(viewportFraction: 0.89);
    _slots = List.generate(_discussions.length, (_) => _Slot());
    if (_showForums) {
      // What is kept shows on the first frame, without a loading state.
      _categories = _boardsMemo.peek(_boardsKey);
      for (var i = 0; i < _discussions.length; i++) {
        _slots[i].topics = _topicsMemo.peek('${_discussions[i].boardId}')?.data;
      }
      if (_categories == null) _loadCategories();
      if (_slots[_discussionIndex].topics == null) _loadDiscussion(_discussionIndex);
    }
  }

  static const String _boardsKey = 'boards';

  @override
  void dispose() {
    _tabController?.dispose();
    _boardsController.dispose();
    super.dispose();
  }

  /// Reloads the categories and the open discussion (the other ones load when picked).
  Future<void> _reload() async {
    _generation++;
    setState(() {
      _categories = null;
      _categoriesFailed = false;
      for (final slot in _slots) {
        slot
          ..topics = null
          ..failed = false;
      }
    });
    await Future.wait([_loadCategories(force: true), _loadDiscussion(_discussionIndex, force: true)]);
  }

  Future<void> _loadCategories({bool force = false}) async {
    final generation = _generation;
    Categories? result;
    try {
      result = await _boardsMemo.get(_boardsKey, () async {
        final boards = await _forumApi.getForumBoards();
        if (boards == null) throw StateError('MAL forum boards unavailable');
        return boards;
      }, force: force);
    } catch (_) {}
    if (!mounted || generation != _generation) return;
    setState(() {
      _categories = result;
      _categoriesFailed = result?.forums == null;
    });
  }

  Future<void> _loadDiscussion(int index, {bool force = false}) async {
    final generation = _generation;
    final slot = _slots[index];
    setState(() {
      slot
        ..topics = null
        ..failed = false;
    });
    ForumTopics? result;
    try {
      final boardId = _discussions[index].boardId;
      result = await _topicsMemo.get('$boardId', () async {
        final topics = await _forumApi.getForumTopics(boardId: boardId, fromHtml: true);
        // A board always has topics: none means another page came back.
        if (topics?.data?.isNotEmpty != true) throw StateError('MAL board $boardId unavailable');
        return topics!;
      }, force: force);
    } catch (_) {}
    if (!mounted || generation != _generation) return;
    setState(() {
      slot
        ..topics = result?.data
        ..failed = result == null;
    });
  }

  void _pickDiscussion(int index) {
    if (index == _discussionIndex) return;
    setState(() => _discussionIndex = index);
    final slot = _slots[index];
    if (slot.topics == null && !slot.failed) _loadDiscussion(index);
  }

  void _openAllTopics() {
    final discussion = _discussions[_discussionIndex];
    gotoPage(
      context: context,
      newPage: ForumTopicsScreen(
        boardId: discussion.boardId,
        offset: 50,
        title: discussion.label(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final both = _showForums && _showClubs;
    final tabController = _tabController;
    final standaloneTitle = _showForums && !_showClubs
        ? S.current.Fc_Tab_Forums
        : (!_showForums && _showClubs ? S.current.Fc_Tab_Clubs : S.current.Hw_Tab_Forum);
    final Widget? fab;
    if (!_showClubs) {
      fab = null;
    } else if (!both) {
      fab = FloatingActionButton.extended(
        onPressed: () => launchWebView(ForumUrls.createClub(), context: context),
        icon: const Icon(Icons.add),
        label: Text(S.current.Fc_Create_Club),
      );
    } else {
      fab = ListenableBuilder(
        listenable: tabController!,
        builder: (context, _) => tabController.index == 1
            ? FloatingActionButton.extended(
                onPressed: () => launchWebView(ForumUrls.createClub(), context: context),
                icon: const Icon(Icons.add),
                label: Text(S.current.Fc_Create_Club),
              )
            : const SizedBox.shrink(),
      );
    }
    final tabBar = both
        ? TabBar(
            controller: tabController,
            tabs: [
              Tab(text: S.current.Fc_Tab_Forums),
              Tab(text: S.current.Fc_Tab_Clubs),
            ],
          )
        : null;
    final Widget body;
    if (both) {
      body = TabBarView(
        controller: tabController,
        children: [
          _KeepAliveWrapper(
            child: LockedRefreshIndicator(
              onRefresh: _reload,
              child: _buildForumContent(),
            ),
          ),
          const _KeepAliveWrapper(child: ClubsTab()),
        ],
      );
    } else if (_showClubs) {
      body = const _KeepAliveWrapper(child: ClubsTab());
    } else {
      body = _KeepAliveWrapper(
        child: LockedRefreshIndicator(
          onRefresh: _reload,
          child: _buildForumContent(),
        ),
      );
    }
    return Scaffold(
      backgroundColor: widget.standalone ? theme.scaffoldBackgroundColor : Colors.transparent,
      floatingActionButton: fab,
      body: RefreshLockScope(
        controller: _refreshLock,
        child: NestedScrollView(
          physics: RefreshLockScrollPhysics(
            controller: _refreshLock,
            parent: const ClampingScrollPhysics(),
          ),
          headerSliverBuilder: (_, __) => [
            if (widget.standalone)
              SliverAppBar(
                pinned: true,
                floating: true,
                title: Text(standaloneTitle),
                bottom: tabBar,
              )
            else
              SliverLayoutBuilder(
                builder: (context, constraints) => SliverAppBar(
                  automaticallyImplyLeading: false,
                  pinned: true,
                  floating: true,
                  expandedHeight: both ? 120 : kToolbarHeight,
                  title: Padding(
                    padding: const EdgeInsets.only(bottom: 5.0),
                    child: AppBarHome(
                      transparent: constraints.scrollOffset < 50,
                      backgroundColor: constraints.scrollOffset >= 50
                          ? theme.appBarTheme.backgroundColor
                          : Colors.transparent,
                      showAvatar: false,
                      showSettings: true,
                      onSettingsTap: () => AppRoutes.openSettings(context),
                      onUiChange: () {
                        if (mounted) setState(() {});
                      },
                    ),
                  ),
                  titleSpacing: 0.0,
                  backgroundColor: constraints.scrollOffset > 20
                      ? theme.appBarTheme.backgroundColor
                      : Colors.transparent,
                  toolbarHeight: kToolbarHeight,
                  actions: const [SizedBox.shrink()],
                  bottom: tabBar,
                ),
              ),
          ],
          body: body,
        ),
      ),
    );
  }

  Widget _buildForumContent() {
    final slot = _slots[_discussionIndex];
    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverToBoxAdapter(child: _buildBoards()),
        const SliverToBoxAdapter(child: SizedBox(height: 16)),
        SliverToBoxAdapter(
          child: _DiscussionPicker(
            labels: [for (final d in _discussions) d.label()],
            selected: _discussionIndex,
            onSelected: _pickDiscussion,
          ),
        ),
        ForumTopicsSliver(
          topics: slot.topics,
          failed: slot.failed,
          onRetry: () => _loadDiscussion(_discussionIndex),
          onViewAll: _openAllTopics,
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 80)),
      ],
    );
  }

  Widget _buildBoards() {
    const boardHeight = 188.0;
    final forums = _categories?.forums;

    if (_categoriesFailed) {
      return SizedBox(
        height: boardHeight,
        child: ForumMessage.error(onRetry: _loadCategories, scrollable: false),
      );
    }
    if (forums == null) {
      return const SizedBox(
        height: boardHeight,
        child: ForumSkeleton(count: 2, rowHeight: 74, padding: EdgeInsets.fromLTRB(12, 16, 12, 0)),
      );
    }
    return SizedBox(
      height: boardHeight,
      child: Padding(
        padding: const EdgeInsets.only(top: 10.0),
        child: PageView.builder(
          controller: _boardsController,
          allowImplicitScrolling: true,
          itemCount: (forums.length / 2).ceil(),
          itemBuilder: (context, index) {
            final first = 2 * index;
            final second = first + 1;
            return Column(
              children: [
                BoardWidget(forum: forums[first], forumIndex: first),
                if (second < forums.length) BoardWidget(forum: forums[second], forumIndex: second),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// A row of chips to pick which discussion board the list shows.
class _DiscussionPicker extends StatelessWidget {
  const _DiscussionPicker({
    required this.labels,
    required this.selected,
    required this.onSelected,
  });

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: 48,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        itemCount: labels.length,
        itemBuilder: (context, index) {
          final isSelected = index == selected;
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: ChoiceChip(
              label: Text(labels[index]),
              selected: isSelected,
              showCheckmark: false,
              onSelected: (_) => onSelected(index),
              selectedColor: scheme.primary,
              labelStyle: TextStyle(color: isSelected ? scheme.onPrimary : scheme.onSurface),
            ),
          );
        },
      ),
    );
  }
}

class _KeepAliveWrapper extends StatefulWidget {
  final Widget child;
  const _KeepAliveWrapper({required this.child});

  @override
  State<_KeepAliveWrapper> createState() => _KeepAliveWrapperState();
}

class _KeepAliveWrapperState extends State<_KeepAliveWrapper> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
