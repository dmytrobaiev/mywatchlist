import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/apps/kitsu/kitsu_top_bar.dart';
import 'package:mywatchlist/constants/constants.dart' show getTileSizeValues;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart' show KitsuMediaKind;
import 'package:mywatchlist/services/api/Kitsu/kitsu_home_service.dart';
import 'package:mywatchlist/user/Kitsu/kitsu_home_preferences.dart';
import 'package:mywatchlist/user/user_manager.dart';
import 'package:mywatchlist/widgets/Kitsu/home/kitsu_home_sections.dart';
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_my_library.dart' show KitsuMyLibrary;

/// The Kitsu home, laid out like MyAnimeList's home: every section of Kitsu's own home
/// settings ([KitsuHomePreferencesCubit], see `openKitsuHomeSettings`) in their order. The
/// user's sections (continue watching, the week, trending with people you follow, the
/// favourite categories, recently updated, following) show only signed in. Sections load as
/// they come near the screen, the GraphQL ones built together in one request
/// ([KitsuHomeService]); each header opens the whole list. Every answer is kept in memory and
/// on the device under the account, title language and adult filter: coming back to the home
/// or restarting the app asks nothing until a section is older than its own age limit. Pull
/// to refresh reloads every section.
class KitsuHomePage extends StatefulWidget {
  const KitsuHomePage({
    super.key,
    this.embedded = false,
    this.service,
    this.preferences,
    this.library,
    this.clock,
  });

  /// The Kitsu app's "Quick update" tab: its title with the Kitsu bar buttons.
  final bool embedded;

  /// Test hooks.
  final KitsuHomeService? service;
  final KitsuHomePreferencesCubit? preferences;
  final KitsuMyLibrary? library;
  final DateTime Function()? clock;

  @override
  State<KitsuHomePage> createState() => _KitsuHomePageState();
}

class _KitsuHomePageState extends State<KitsuHomePage> {
  /// Bumped by a pull to refresh: every section reloads when it changes.
  int _refresh = 0;

  KitsuHomeService get _service => widget.service ?? KitsuHomeService.instance;
  KitsuHomePreferencesCubit get _preferences => widget.preferences ?? KitsuHomePreferencesCubit.instance;

  /// The account read the cache keys wait for is on the way.
  bool _waiting = false;

  @override
  void initState() {
    super.initState();
    _preferences.ensureLoaded();
  }

  /// Reads the account settings the cache keys depend on, once per account.
  void _ensureReady() {
    if (_service.isReady || _waiting) return;
    _waiting = true;
    _service.ready().whenComplete(() {
      _waiting = false;
      if (mounted) setState(() {});
    });
  }

  Future<void> _onRefresh() async {
    // The spinner stays until the user's list is read again (the sections ask for it too: the
    // requests are shared), at least 600 ms and at most 10 s.
    final lists = <Future<Object?>>[
      if (_service.signedIn)
        _service.library(KitsuMediaKind.anime).load(true).then<Object?>((v) => v, onError: (Object _) => null),
    ];
    setState(() => _refresh++);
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
        edgeOffset: kToolbarHeight + MediaQuery.paddingOf(context).top,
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
          child: BlocBuilder<KitsuHomePreferencesCubit, KitsuHomeState>(
            bloc: _preferences,
            builder: (context, state) => ListenableBuilder(
              listenable: UserManager.instance,
              builder: (context, _) {
                _ensureReady();
                final ready = state.loaded && _service.isReady;
                return CustomScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  // Sections load as they come within a screen of the view: the ones that come
                  // together go out in one request.
                  cacheExtent: MediaQuery.sizeOf(context).height,
                  slivers: [
                    // Embedded in the Kitsu app, the shell draws the header (as on AniList).
                    if (!widget.embedded)
                    SliverAppBar(
                      automaticallyImplyLeading: false,
                      pinned: true,
                      floating: true,
                      elevation: 0,
                      scrolledUnderElevation: 0,
                      surfaceTintColor: Colors.transparent,
                      backgroundColor: theme.scaffoldBackgroundColor,
                      titleSpacing: 0,
                      // Empty actions do not suppress the automatic endDrawer button; a
                      // placeholder does.
                      actions: const [SizedBox.shrink()],
                      title: KitsuTitleRow(title: widget.embedded ? S.of(context).Kta_Quick_Update_Title : 'Kitsu'),
                    ),
                    if (ready) ..._sections(state.preferences) else const _Loading(),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _sections(KitsuHomePreferences preferences) {
    final tile = getTileSizeValues(preferences.tileSize);
    final cardHeight = tile.containerHeight;
    final cardWidth = cardHeight * (2 / 3);
    final signedIn = _service.signedIn;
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
            child: KitsuHomeSectionView(
              section: section,
              cardWidth: cardWidth,
              cardHeight: cardHeight,
              refresh: _refresh,
              service: _service,
              library: widget.library,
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
