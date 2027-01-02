import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/constants/constants.dart' show getTileSizeValues;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_discover_service.dart' show SimklDiscoverService;
import 'package:mywatchlist/services/api/SimKl/simkl_list_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_title_language.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_client.dart' show SimklTmdbClient;
import 'package:mywatchlist/user/Simkl/simkl_home_preferences.dart';
import 'package:mywatchlist/user/Simkl/simkl_home_preferences_cubit.dart';
import 'package:mywatchlist/widgets/Simkl/home/simkl_home_sections.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_app_bar.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_states.dart';
import 'package:mywatchlist/widgets/common/locked_refresh_indicator.dart';
import 'package:mywatchlist/widgets/home/home_sections.dart' show HomeSectionCache;

/// Home tab of the Simkl app, laid out like MyAnimeList's home: the Simkl header pinned on top
/// (it takes the page colour once the page scrolls under it), then every section of Simkl's own
/// home settings ([SimklHomePreferencesCubit]) in their order, the three catalogues mixed:
/// today's schedule, the user's episodes to watch and planned titles, then Simkl's charts
/// (trending, premieres, upcoming, best). Each header opens the whole list. Pull to refresh
/// reloads every section.
class SimklHomePage extends StatefulWidget {
  const SimklHomePage({super.key, this.preferences});

  /// Test hook; defaults to [SimklHomePreferencesCubit.instance].
  final SimklHomePreferencesCubit? preferences;

  @override
  State<SimklHomePage> createState() => _SimklHomePageState();
}

class _SimklHomePageState extends State<SimklHomePage> {
  final ScrollController _scroll = ScrollController();
  final RefreshLockController _refreshLock = RefreshLockController();

  /// Bumped by a pull to refresh: every section reloads when it changes.
  int _refresh = 0;

  SimklHomePreferencesCubit get _preferences => widget.preferences ?? SimklHomePreferencesCubit.instance;

  @override
  void initState() {
    super.initState();
    _preferences.ensureLoaded();
    // The profile's title language (once per run). Only the CDN rows are titled in it: their
    // keys carry the language, so a rebuild reads them again from the CDN cache, without a
    // request, and the other rows keep their answers.
    if (simklSignedIn) {
      SimklTitlePreference.ensureLoaded().then((_) {
        if (mounted && SimklTitlePreference.language != SimklTitleLanguage.english) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _onRefresh() async {
    HomeSectionCache.clear();
    SimklListService.forEach((s) => s.invalidate());
    SimklDiscoverService.instance.cdn.invalidate();
    SimklTmdbClient.instance.forgetLists();
    setState(() => _refresh++);
    // The spinner stays until the user's lists are read again (the sections ask for them too:
    // the requests are shared), at least 600 ms and at most 10 s.
    final lists = <Future<Object?>>[];
    if (simklSignedIn) {
      SimklListService.forEach((s) => lists.add(s.entries().then<Object?>((v) => v, onError: (Object _) => null)));
    }
    await Future.wait<Object?>([
      Future<void>.delayed(const Duration(milliseconds: 600)),
      Future.any<Object?>([Future.wait(lists), Future<void>.delayed(const Duration(seconds: 10))]),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    // Section titles read S.current: rebuild when the app language changes.
    Localizations.localeOf(context);
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: RefreshLockScope(
        controller: _refreshLock,
        child: NestedScrollView(
          controller: _scroll,
          physics: RefreshLockScrollPhysics(controller: _refreshLock, parent: const ClampingScrollPhysics()),
          headerSliverBuilder: (_, __) => [
            SliverLayoutBuilder(builder: (context, constraints) => _appBar(constraints, theme)),
          ],
          body: LockedRefreshIndicator(
            controller: _refreshLock,
            onRefresh: _onRefresh,
            child: BlocBuilder<SimklHomePreferencesCubit, SimklHomeState>(
              bloc: _preferences,
              builder: (context, state) => CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: state.loaded ? _sections(state.preferences) : const [_Loading()],
              ),
            ),
          ),
        ),
      ),
    );
  }

  SliverAppBar _appBar(SliverConstraints constraints, ThemeData theme) {
    final opacity = ((constraints.scrollOffset - kToolbarHeight) / 24.0).clamp(0.0, 1.0);
    final barBg = theme.appBarTheme.backgroundColor ?? theme.colorScheme.surface;
    return SliverAppBar(
      automaticallyImplyLeading: false,
      pinned: true,
      floating: true,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      backgroundColor: opacity <= 0 ? Colors.transparent : barBg.withValues(alpha: opacity),
      // Not empty: an empty list lets Flutter add its endDrawer button to the app bar.
      actions: const [SizedBox.shrink()],
      titleSpacing: 0,
      toolbarHeight: kToolbarHeight,
      title: const SimklAppBar(transparent: true),
    );
  }

  List<Widget> _sections(SimklHomePreferences preferences) {
    final tile = getTileSizeValues(preferences.tileSize);
    final cardHeight = tile.containerHeight;
    final cardWidth = cardHeight * (2 / 3);
    final sections = preferences.enabledSections;
    if (sections.isEmpty) {
      return [
        SliverFillRemaining(hasScrollBody: false, child: Center(child: Text(S.of(context).Hw_Empty_Items))),
      ];
    }
    return [
      SliverList.builder(
        itemCount: sections.length,
        itemBuilder: (context, i) {
          final section = sections[i];
          return RepaintBoundary(
            key: ValueKey('$i:${section.type.name}:${section.tmdbFeed?.api ?? section.kind.name}'),
            child: SimklHomeSectionView(
              section: section,
              cardWidth: cardWidth,
              cardHeight: cardHeight,
              refresh: _refresh,
            ),
          );
        },
      ),
      SliverToBoxAdapter(child: SizedBox(height: 24 + MediaQuery.paddingOf(context).bottom)),
    ];
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) => const SliverFillRemaining(
        hasScrollBody: false,
        child: Center(child: CircularProgressIndicator()),
      );
}
