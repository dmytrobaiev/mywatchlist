import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/apps/anilist/anilist_top_bar.dart' show AnilistBarActions;
import 'package:mywatchlist/constants/constants.dart' show AccountType, getTileSizeValues;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_feeds_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_service.dart';
import 'package:mywatchlist/user/Anilist/anilist_home_preferences.dart';
import 'package:mywatchlist/user/Anilist/anilist_home_preferences_cubit.dart';
import 'package:mywatchlist/user/user_manager.dart';
import 'package:mywatchlist/widgets/Anilist/anilist_home_sections.dart';
import 'package:mywatchlist/widgets/Anilist/home/anilist_home_async.dart' show anilistHomeCachePrefix;
import 'package:mywatchlist/widgets/home/home_sections.dart' show HomeSectionCache;

/// The AniList home, laid out like MyAnimeList's home: every section of AniList's own home
/// settings ([AnilistHomePreferencesCubit], see `openAnilistHomeSettings`) in their order. The
/// user's sections (the week, up next, recently updated, following, recommended for you) show
/// only signed in. Sections load as they come near the screen, the ones built together in one
/// AniList request ([AnilistFeedsService.homePart]); each header opens the whole list. Every
/// answer is kept in the app's shared home cache ([HomeSectionCache], per account, title
/// language and adult setting): coming back to the home asks nothing until a section is older
/// than its own age limit. Pull to refresh reloads every section.
class AnilistHomePage extends StatefulWidget {
  const AnilistHomePage({
    super.key,
    this.embedded = false,
    this.service,
    this.lists,
    this.preferences,
    this.signedIn,
    this.clock,
  });

  /// Inside the AniList app's home tab, which has its own app bar.
  final bool embedded;

  /// Test hooks.
  final AnilistFeedsService? service;
  final AnilistListService? lists;
  final AnilistHomePreferencesCubit? preferences;
  final bool Function()? signedIn;
  final DateTime Function()? clock;

  @override
  State<AnilistHomePage> createState() => _AnilistHomePageState();
}

class _AnilistHomePageState extends State<AnilistHomePage> {
  /// Bumped by a pull to refresh: every section reloads when it changes.
  int _refresh = 0;

  AnilistFeedsService get _service => widget.service ?? AnilistFeedsService.instance;
  AnilistListService get _lists => widget.lists ?? AnilistListService.instance;
  AnilistHomePreferencesCubit get _preferences => widget.preferences ?? AnilistHomePreferencesCubit.instance;

  bool get _signedIn => widget.signedIn?.call() ?? UserManager.instance.isAuthenticated(AccountType.anilist);

  @override
  void initState() {
    super.initState();
    _preferences.ensureLoaded();
  }

  Future<void> _onRefresh() async {
    _service.clear();
    HomeSectionCache.clearPrefix(anilistHomeCachePrefix);
    setState(() => _refresh++);
    // The spinner stays until the user's list is read again (the sections ask for it too: the
    // requests are shared), at least 600 ms and at most 10 s.
    final lists = <Future<Object?>>[
      if (_signedIn)
        for (final category in const ['anime', 'manga'])
          if (_lists.keptEntries(category) != null)
            anilistHomeList(_lists, category, force: true).then<Object?>((v) => v, onError: (Object _) => null),
    ];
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
      body: RefreshIndicator(
        onRefresh: _onRefresh,
        edgeOffset: widget.embedded ? 0 : kToolbarHeight + MediaQuery.paddingOf(context).top,
        child: NotificationListener<ScrollNotification>(
          // While the home moves, the sections it passes ask nothing; where it stops, the
          // sections go out together.
          onNotification: (n) {
            if (n.depth != 0) return false;
            if (n is ScrollUpdateNotification) {
              _service.holdParts();
            } else if (n is ScrollEndNotification) {
              _service.releaseHold();
            }
            return false;
          },
          child: BlocBuilder<AnilistHomePreferencesCubit, AnilistHomeState>(
            bloc: _preferences,
            builder: (context, state) => ListenableBuilder(
              listenable: UserManager.instance,
              builder: (context, _) => CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                // Sections load as they come within a screen of the view: the ones that come
                // together go out in one request.
                cacheExtent: MediaQuery.sizeOf(context).height,
                slivers: [
                  if (!widget.embedded)
                    SliverAppBar(
                      automaticallyImplyLeading: false,
                      pinned: true,
                      floating: true,
                      elevation: 0,
                      scrolledUnderElevation: 0,
                      surfaceTintColor: Colors.transparent,
                      backgroundColor: theme.scaffoldBackgroundColor,
                      centerTitle: false,
                      title: const Text('AniList'),
                      actions: const [AnilistBarActions()],
                    ),
                  if (state.loaded) ..._sections(state.preferences) else const _Loading(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _sections(AnilistHomePreferences preferences) {
    final tile = getTileSizeValues(preferences.tileSize);
    final cardHeight = tile.containerHeight;
    final cardWidth = cardHeight * (2 / 3);
    final signedIn = _signedIn;
    final sections = [
      for (final s in preferences.enabledSections)
        if (signedIn || !s.type.personal) s,
    ];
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
            key: ValueKey('$i:${section.type.name}:${section.category}:${section.filter.name}'),
            child: AnilistHomeSectionView(
              section: section,
              cardWidth: cardWidth,
              cardHeight: cardHeight,
              refresh: _refresh,
              service: _service,
              lists: _lists,
              clock: widget.clock ?? DateTime.now,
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
