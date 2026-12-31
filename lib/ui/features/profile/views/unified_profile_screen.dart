import 'package:flutter/material.dart';
import 'package:mywatchlist/data/repositories/unified_profile_repository.dart';
import 'package:mywatchlist/data/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/data/services/user/trackers/models/tracker_model.dart';
import 'package:mywatchlist/data/services/user/user_manager.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/domain/models/unified_profile_model.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/core/utils/app_routes.dart';
import 'package:mywatchlist/ui/core/utils/web_launcher.dart' show openLink;
import 'package:mywatchlist/ui/core/widgets/common/app_colors.dart';
import 'package:mywatchlist/ui/core/widgets/common/app_image.dart';
import 'package:mywatchlist/ui/core/widgets/common/source_filter_chip_bar.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/contentdetailedscreen.dart';
import 'package:mywatchlist/ui/features/profile/widgets/profile_header.dart'
    show formatProfileDate;
import 'package:mywatchlist/ui/features/profile/widgets/profile_states.dart';
import 'package:mywatchlist/ui/features/social/views/kitsu/kitsu_forum_page.dart';
import 'package:mywatchlist/ui/features/social/views/mal/mal_forum_page.dart';
import 'package:mywatchlist/ui/features/social/widgets/anilist/social/anilist_activity_feed.dart';

/// True Catalogue.moe-style single canonical Profile screen inside [UnifiedAppShell].
///
/// Renders the **exact same Profile UI** (collapsing header, connected sources
/// pills, unified Stats / Favorites / Activity / About tabs, and source-blended
/// Activity) regardless of whether Main List is MAL, AniList, Kitsu, or Simkl.
class UnifiedProfileScreen extends StatefulWidget {
  const UnifiedProfileScreen({
    super.key,
    required this.tracker,
    this.isSelf = true,
    this.snapshotOverride,
    this.loaderOverride,
    this.connectedSourcesOverride,
  });

  final AccountType tracker;
  final bool isSelf;

  /// Optional test hook providing a prebuilt snapshot without network calls.
  final UnifiedProfileSnapshot? snapshotOverride;

  /// Optional test hook overriding repository loading.
  final Future<UnifiedProfileSnapshot> Function(AccountType tracker)?
      loaderOverride;

  /// Optional test hook overriding connected trackers.
  final List<AccountType>? connectedSourcesOverride;

  @override
  State<UnifiedProfileScreen> createState() => _UnifiedProfileScreenState();
}

class _UnifiedProfileScreenState extends State<UnifiedProfileScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 4, vsync: this);
  UnifiedProfileSnapshot? _snapshot;
  bool _loading = false;
  Object? _error;
  AccountType? _selectedActivitySource;

  @override
  void initState() {
    super.initState();
    if (widget.snapshotOverride != null) {
      _snapshot = widget.snapshotOverride;
    } else {
      _load();
    }
  }

  @override
  void didUpdateWidget(covariant UnifiedProfileScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.snapshotOverride != oldWidget.snapshotOverride &&
        widget.snapshotOverride != null) {
      _snapshot = widget.snapshotOverride;
      _loading = false;
      _error = null;
    } else if (oldWidget.tracker != widget.tracker &&
        widget.snapshotOverride == null) {
      _snapshot = null;
      _load();
    }
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  bool _isSignedIn(AccountType tracker) {
    if (widget.snapshotOverride != null || widget.loaderOverride != null) {
      return true;
    }
    return tracker != AccountType.none &&
        UserManager.instance.isAuthenticated(tracker);
  }

  Future<void> _load({bool forceRefresh = false}) async {
    if (!_isSignedIn(widget.tracker)) return;
    setState(() {
      _loading = _snapshot == null;
      _error = null;
    });
    try {
      final snap = widget.loaderOverride != null
          ? await widget.loaderOverride!(widget.tracker)
          : await UnifiedProfileRepository.instance
              .loadSelf(widget.tracker, forceRefresh: forceRefresh);
      if (!mounted) return;
      setState(() {
        _snapshot = snap;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  List<AccountType> _connectedSources() {
    if (widget.connectedSourcesOverride != null) {
      return widget.connectedSourcesOverride!;
    }
    final authed = UserManager.instance.authenticatedTrackers
        .where((t) => t != AccountType.none)
        .toList();
    if (authed.isEmpty && widget.tracker != AccountType.none) {
      return [widget.tracker];
    }
    return authed;
  }

  List<AccountType> _activitySources(List<AccountType> connected) {
    final social = [
      for (final t in connected)
        if (t == AccountType.myanimelist ||
            t == AccountType.anilist ||
            t == AccountType.kitsu)
          t,
    ];
    return social.isEmpty ? const [AccountType.myanimelist] : social;
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return ListenableBuilder(
      listenable: UserManager.instance,
      builder: (context, _) {
        if (!_isSignedIn(widget.tracker)) {
          return Scaffold(
            backgroundColor: Colors.transparent,
            appBar: AppBar(
              automaticallyImplyLeading: false,
              backgroundColor: Colors.transparent,
              title: Text(s.Prof_Title_Own),
              actions: [
                IconButton(
                  tooltip: s.Settings,
                  icon: const Icon(Icons.settings_outlined),
                  onPressed: () => AppRoutes.openSettings(context),
                ),
              ],
            ),
            body: ProfileMessage(
              icon: Icons.account_circle_outlined,
              title: s.Prof_Sign_In_Title,
              body: s.Prof_Sign_In_Body,
              actionLabel: s.Prof_Sign_In,
              onAction: () => AppRoutes.openManageAccounts(context),
            ),
          );
        }

        final snap = _snapshot;
        final connected = _connectedSources();
        final activitySources = _activitySources(connected);
        final activeActivity = (_selectedActivitySource != null &&
                activitySources.contains(_selectedActivitySource))
            ? _selectedActivitySource!
            : (activitySources.contains(widget.tracker)
                ? widget.tracker
                : activitySources.first);

        return Scaffold(
          backgroundColor: Colors.transparent,
          body: RefreshIndicator(
            onRefresh: () => _load(forceRefresh: true),
            child: NestedScrollView(
              headerSliverBuilder: (context, _) => [
                SliverAppBar(
                  automaticallyImplyLeading: false,
                  pinned: true,
                  expandedHeight: 204,
                  backgroundColor: scheme.surface,
                  surfaceTintColor: Colors.transparent,
                  title: Text(snap?.username ?? s.Prof_Title_Own),
                  actions: [
                    IconButton(
                      tooltip: s.Hw_Bookmarks,
                      icon: const Icon(Icons.bookmark_outline_rounded),
                      onPressed: () => AppRoutes.openBookmarks(context),
                    ),
                    IconButton(
                      tooltip: s.Settings,
                      icon: const Icon(Icons.settings_outlined),
                      onPressed: () => AppRoutes.openSettings(context),
                    ),
                  ],
                  flexibleSpace: FlexibleSpaceBar(
                    collapseMode: CollapseMode.pin,
                    background: _ProfileBannerHeader(
                      snapshot: snap,
                      mainTracker: widget.tracker,
                      connectedSources: connected,
                    ),
                  ),
                  bottom: TabBar(
                    controller: _tabs,
                    isScrollable: true,
                    tabAlignment: TabAlignment.start,
                    tabs: [
                      Tab(text: s.Prof_Tab_Stats),
                      Tab(text: s.Prof_Tab_Favorites),
                      Tab(text: s.Als_Activity),
                      Tab(text: s.Prof_Tab_About),
                    ],
                  ),
                ),
              ],
              body: _loading && snap == null
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null && snap == null
                      ? ProfileMessage(
                          icon: Icons.cloud_off_rounded,
                          title: s.Stp_Failed,
                          body: '',
                          actionLabel: s.Stp_Retry,
                          onAction: () => _load(forceRefresh: true),
                        )
                      : TabBarView(
                          controller: _tabs,
                          children: [
                            _StatsTab(buckets: snap?.statBuckets ?? const []),
                            _FavoritesTab(snapshot: snap),
                            _ActivityTab(
                              sources: activitySources,
                              selected: activeActivity,
                              onSelect: (src) =>
                                  setState(() => _selectedActivitySource = src),
                            ),
                            _AboutTab(
                              snapshot: snap,
                              connectedSources: connected,
                            ),
                          ],
                        ),
            ),
          ),
        );
      },
    );
  }
}

class _ProfileBannerHeader extends StatelessWidget {
  const _ProfileBannerHeader({
    required this.snapshot,
    required this.mainTracker,
    required this.connectedSources,
  });

  final UnifiedProfileSnapshot? snapshot;
  final AccountType mainTracker;
  final List<AccountType> connectedSources;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final bannerUrl = snapshot?.bannerUrl;
    final avatarUrl = snapshot?.avatarUrl;
    final joined = formatProfileDate(snapshot?.joined, withDay: false);

    return Stack(
      fit: StackFit.expand,
      children: [
        if (bannerUrl != null && bannerUrl.isNotEmpty)
          AppImage(
            url: bannerUrl,
            fit: BoxFit.cover,
            placeholderColor: scheme.surfaceContainerHighest,
          )
        else
          ColoredBox(color: scheme.surfaceContainerLow),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                scheme.surface.withValues(alpha: 0.45),
                scheme.surface.withValues(alpha: 0.92),
                scheme.surface,
              ],
              stops: const [0.0, 0.7, 1.0],
            ),
          ),
        ),
        PositionedDirectional(
          start: 16,
          end: 16,
          bottom: 56,
          child: Row(
            children: [
              ClipOval(
                child: SizedBox(
                  width: 58,
                  height: 58,
                  child: avatarUrl != null && avatarUrl.isNotEmpty
                      ? AppImage(
                          url: avatarUrl,
                          fit: BoxFit.cover,
                          placeholderColor: scheme.surfaceContainerHigh,
                        )
                      : ColoredBox(
                          color: scheme.surfaceContainerHigh,
                          child: Icon(
                            Icons.person_outline_rounded,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      snapshot?.username ??
                          TrackerInfo.of(mainTracker)?.name ??
                          '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        for (final src in connectedSources)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: src == mainTracker
                                  ? scheme.primaryContainer
                                      .withValues(alpha: 0.65)
                                  : scheme.surfaceContainerHigh,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              SourceFilterChipBar.labelFor(src),
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: src == mainTracker
                                    ? scheme.onPrimaryContainer
                                    : scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        if (joined != null)
                          Text(
                            joined,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _StatsTab extends StatelessWidget {
  const _StatsTab({required this.buckets});

  final List<UnifiedMediaStatBucket> buckets;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (buckets.isEmpty) {
      return Center(
        child: Text(
          S.of(context).Hw_Empty_List,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
      itemCount: buckets.length,
      separatorBuilder: (_, __) => const SizedBox(height: 14),
      itemBuilder: (context, i) => _StatBucketCard(bucket: buckets[i]),
    );
  }
}

class _StatBucketCard extends StatelessWidget {
  const _StatBucketCard({required this.bucket});

  final UnifiedMediaStatBucket bucket;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = AppColors.of(context);
    final segments = <(int, Color, String)>[
      (bucket.current, colors.status(ListStatusTone.watching).color, S.current.Edit_Watching),
      (bucket.completed, colors.status(ListStatusTone.completed).color, S.current.Edit_Completed),
      (bucket.onHold, colors.status(ListStatusTone.onHold).color, S.current.Edit_On_Hold),
      (bucket.dropped, colors.status(ListStatusTone.dropped).color, S.current.Edit_Dropped),
      (bucket.planned, colors.status(ListStatusTone.planned).color, S.current.Edit_Plan_To_Watch),
    ];
    final sum = segments.fold<int>(0, (acc, s) => acc + s.$1);

    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(bucket.label, style: theme.textTheme.titleMedium),
                ),
                Text(
                  '${bucket.totalEntries}',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (sum > 0) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: SizedBox(
                  height: 8,
                  child: Row(
                    children: [
                      for (final seg in segments)
                        if (seg.$1 > 0)
                          Expanded(
                            flex: seg.$1,
                            child: ColoredBox(color: seg.$2),
                          ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            Wrap(
              spacing: 16,
              runSpacing: 8,
              children: [
                if (bucket.unitsConsumed > 0)
                  _Metric(label: bucket.unitsLabel, value: '${bucket.unitsConsumed}'),
                if (bucket.days > 0)
                  _Metric(label: 'Days', value: bucket.days.toStringAsFixed(1)),
                if (bucket.meanScore > 0)
                  _Metric(
                    label: 'Mean',
                    value: bucket.meanScore.toStringAsFixed(2),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 12,
              runSpacing: 6,
              children: [
                for (final seg in segments)
                  if (seg.$1 > 0)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: seg.$2,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          '${seg.$3}: ${seg.$1}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        Text(value, style: theme.textTheme.titleSmall),
      ],
    );
  }
}

class _FavoritesTab extends StatelessWidget {
  const _FavoritesTab({required this.snapshot});

  final UnifiedProfileSnapshot? snapshot;

  @override
  Widget build(BuildContext context) {
    final snap = snapshot;
    if (snap == null || !snap.hasFavorites) {
      return Center(
        child: Text(
          S.of(context).Hw_Empty_Items,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
      children: [
        if (snap.favoriteAnime.isNotEmpty)
          _FavRow(title: S.current.Explore_Anime, items: snap.favoriteAnime),
        if (snap.favoriteManga.isNotEmpty)
          _FavRow(title: S.current.Explore_Manga, items: snap.favoriteManga),
        if (snap.favoriteCharacters.isNotEmpty)
          _FavRow(title: 'Characters', items: snap.favoriteCharacters),
        if (snap.favoritePeople.isNotEmpty)
          _FavRow(title: 'People', items: snap.favoritePeople),
      ],
    );
  }
}

class _FavRow extends StatelessWidget {
  const _FavRow({required this.title, required this.items});

  final String title;
  final List<UnifiedProfileFavorite> items;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.titleSmall),
          const SizedBox(height: 10),
          SizedBox(
            height: 158,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: items.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (context, i) {
                final item = items[i];
                return SizedBox(
                  width: 96,
                  child: GestureDetector(
                    onTap: () {
                      final targetId = item.malId;
                      if (targetId != null &&
                          targetId > 0 &&
                          (item.category == 'anime' ||
                              item.category == 'manga')) {
                        AppRoutes.push<void>(
                          context,
                          ContentDetailedScreen(
                            id: targetId,
                            category: item.category,
                            node: Anime(
                              id: targetId,
                              title: item.title,
                              imageUrl: item.imageUrl ?? '',
                              score: 0,
                              members: 0,
                            ),
                          ),
                        );
                      }
                    },
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: SizedBox(
                            width: 96,
                            height: 124,
                            child: item.imageUrl != null &&
                                    item.imageUrl!.isNotEmpty
                                ? AppImage(
                                    url: item.imageUrl!,
                                    fit: BoxFit.cover,
                                    placeholderColor:
                                        scheme.surfaceContainerHigh,
                                  )
                                : ColoredBox(
                                    color: scheme.surfaceContainerHigh,
                                    child: Icon(
                                      Icons.image_outlined,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          item.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _ActivityTab extends StatelessWidget {
  const _ActivityTab({
    required this.sources,
    required this.selected,
    required this.onSelect,
  });

  final List<AccountType> sources;
  final AccountType selected;
  final ValueChanged<AccountType> onSelect;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SourceFilterChipBar(
          sources: sources,
          selected: selected,
          onSelected: onSelect,
        ),
        Expanded(
          child: switch (selected) {
            AccountType.anilist => const AnilistActivityFeed(),
            AccountType.kitsu => const KitsuForumPage(showAppBar: false),
            _ => const MalForumPage(standalone: false),
          },
        ),
      ],
    );
  }
}

class _AboutTab extends StatelessWidget {
  const _AboutTab({
    required this.snapshot,
    required this.connectedSources,
  });

  final UnifiedProfileSnapshot? snapshot;
  final List<AccountType> connectedSources;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final snap = snapshot;
    final joined = formatProfileDate(snap?.joined);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
      children: [
        if (snap?.bio != null && snap!.bio!.trim().isNotEmpty) ...[
          Text(snap.bio!.trim(), style: theme.textTheme.bodyMedium),
          const SizedBox(height: 16),
        ],
        if (snap?.location != null && snap!.location!.isNotEmpty)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.location_on_outlined),
            title: Text(snap.location!),
          ),
        if (joined != null)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.calendar_today_outlined),
            title: Text(joined),
          ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.sync_alt_rounded),
          title: Text(S.of(context).Settings_Accounts),
          subtitle: Text(
            connectedSources
                .map(SourceFilterChipBar.labelFor)
                .join(' · '),
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => AppRoutes.openManageAccounts(context),
        ),
        if (snap?.externalUrl != null && snap!.externalUrl!.isNotEmpty)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.open_in_new_rounded),
            title: Text(snap.externalUrl!),
            onTap: () => openLink(context, snap.externalUrl!),
          ),
      ],
    );
  }
}
