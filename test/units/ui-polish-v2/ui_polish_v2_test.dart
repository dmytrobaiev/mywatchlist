import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mywatchlist/domain/models/constants.dart'
    show DisplaySubType, DisplayType, HomePageTileSize, getTileSizeValues;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/detail/sections/episode_cards.dart' show EpisodeExtras;
import 'package:mywatchlist/ui/features/detail/views/mal/episodes/episodes_screen.dart'
    show TenraiEpisodesStore, showEpisodeSheet;
import 'package:mywatchlist/data/services/api/Jikan/jikan_anime_episode.dart' show AnimeEpisode;
import 'package:mywatchlist/data/services/api/Jikan/jikan_anime_review.dart' show AnimeReview;
import 'package:mywatchlist/data/services/api/Jikan/jikan_anime_videos.dart' show AnimeVideos;
import 'package:mywatchlist/data/services/api/MAL/mal_anime.dart' show Picture;
import 'package:mywatchlist/data/services/api/MAL/scrapper/anime_detailed_html.dart'
    show CharacterNode, Link;
import 'package:mywatchlist/data/services/api/MAL/scrapper/episodes_page.dart' show EpisodeEntry;
import 'package:mywatchlist/data/services/api/meta/meta_api.dart' show MetaEpisode;
import 'package:mywatchlist/ui/core/widgets/common/app_image.dart' show AppImage;
import 'package:mywatchlist/data/services/user/MAL/mal_home_page_preferences.dart';
import 'package:mywatchlist/data/services/user/preferences/preferences.dart';
import 'package:mywatchlist/ui/features/detail/widgets/mal/animepictures.dart';
import 'package:mywatchlist/ui/features/detail/widgets/mal/intereststackwidget.dart' show InterestStackPictures;
import 'package:mywatchlist/ui/features/profile/views/user_profile_view.dart'
    show ProfileTabStrip, UserProfileTab;
import 'package:mywatchlist/ui/features/home/widgets/mal/animecharacterwidget.dart'
    show
        StaffCrewSection,
        emptyAvatarIconColor,
        formatPersonName,
        primaryStaffRole,
        sortStaffBySeniority,
        staffRoleSeniority;
import 'package:mywatchlist/ui/core/widgets/common/app_popup_menu.dart';
import 'package:mywatchlist/ui/features/reviews/widgets/blocked_reviewers.dart';
import 'package:mywatchlist/ui/features/reviews/widgets/review_detail_page.dart' show ReviewDetailPage;
import 'package:mywatchlist/ui/features/reviews/widgets/review_logic.dart'
    show formatReviewRelativeTime, malReviewAllTags, malReviewTagIds;
import 'package:mywatchlist/ui/features/calendar/widgets/calendar_models.dart';
import 'package:mywatchlist/ui/core/widgets/common/app_colors.dart';
import 'package:mywatchlist/ui/core/widgets/common/image_preview.dart'
    show previewDampedDragOffset, previewDragScale, zoomInImageList;
import 'package:mywatchlist/ui/core/widgets/common/category_toggle.dart';
import 'package:mywatchlist/ui/core/widgets/common/list_sort_filter.dart';
import 'package:mywatchlist/ui/core/widgets/common/select/select_option.dart';
import 'package:mywatchlist/ui/core/widgets/common/sheet_top_bounce.dart';
import 'package:mywatchlist/ui/features/home/widgets/home_airing_calendar.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/cards/entry_cards.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/cards/entry_parts.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/list_entry_view.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/list_query.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/plan_to_watch_picker.dart'
    show pickablePlanEntries;
import 'package:mywatchlist/ui/features/library/widgets/list/rapid_step_controller.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/user_list_tab.dart';

ListEntryView _sampleEntry({
  int id = 1,
  String title = 'Frieren',
  String category = 'anime',
  String? mediaType = 'tv',
  ReleaseState releaseState = ReleaseState.releasing,
  int total = 12,
  int progress = 10,
  int score = 0,
  double? meanScore = 8.9,
  int? members = 500000,
  ListEntryStatus? status = ListEntryStatus.current,
  int timesRewatched = 0,
  String? releaseStart = '2024-04-06',
  String? startSeason = 'spring',
  int? startSeasonYear = 2024,
  int episodeSeconds = 1440,
  String? source = 'manga',
  List<String> genres = const ['Action', 'Drama'],
  List<String> studios = const ['Madhouse'],
  DateTime? nextAiringAt,
}) =>
    ListEntryView(
      id: id,
      malId: id,
      category: category,
      title: title,
      mediaType: mediaType,
      releaseState: releaseState,
      total: total,
      progress: progress,
      score: score,
      meanScore: meanScore,
      members: members,
      status: status,
      timesRewatched: timesRewatched,
      releaseStart: releaseStart,
      startSeason: startSeason,
      startSeasonYear: startSeasonYear,
      episodeSeconds: episodeSeconds,
      source: source,
      genres: genres,
      studios: studios,
      nextAiringAt: nextAiringAt,
      nextEpisode: nextAiringAt != null ? 11 : null,
    );

Widget _wrap(Widget child) => MaterialApp(
      theme: ThemeData(
        useMaterial3: true,
        extensions: [AppColors.fromScheme(ThemeData.light().colorScheme)],
      ),
      localizationsDelegates: const [S.delegate],
      home: Scaffold(body: child),
    );

void main() {
  setUpAll(() => S.load(const Locale('en')));

  group('Item 1: AnimePictures 4:3 adaptive height', () {
    test('stripHeightFor adapts to 4:3 width with min 200 and max 280', () {
      expect(AnimePictures.stripHeightFor(390), closeTo(256, 0.01));
      expect(AnimePictures.stripHeightFor(280), 200);
      expect(AnimePictures.stripHeightFor(600), 280);
    });
  });

  group('Item 3: Episode countdown without space between value and unit', () {
    test('formats days+hours, hours+minutes, and minutes cleanly', () {
      final now = DateTime.utc(2026, 4, 1, 12, 0);
      final inDays = _sampleEntry(nextAiringAt: now.add(const Duration(days: 6, hours: 5, minutes: 10)));
      final inHours = _sampleEntry(nextAiringAt: now.add(const Duration(hours: 16, minutes: 16)));
      final inMins = _sampleEntry(nextAiringAt: now.add(const Duration(minutes: 9)));

      expect(airingCountdownText(inDays, now), 'in 6d 5h');
      expect(airingCountdownText(inHours, now), 'in 16h 16m');
      expect(airingCountdownText(inMins, now), 'in 9m');
    });
  });

  group('Item 4: New Comfortable Grid & A/B preference', () {
    test('ListPreferences persists newComfortableGrid (default true)', () {
      const defaults = ListPreferences();
      expect(defaults.newComfortableGrid, isTrue);
      final off = defaults.copyWith(newComfortableGrid: false);
      expect(ListPreferences.fromJson(off.toJson()).newComfortableGrid, isFalse);
    });

    test('dynamicGridCardHeightForWidth uses 2-line title footer without GridCardBar for newComfortableGrid', () {
      final poster = (120 * gridPosterAspectRatio).roundToDouble();
      final redesigned = dynamicGridCardHeightForWidth(
        tileWidth: 120,
        subType: DisplaySubType.comfortable,
        newComfortableGrid: true,
      );
      expect(
        redesigned,
        poster +
            gridCardTextBlockHeight(
              TextScaler.noScaling,
              titleMaxLines: 2,
              compactSpacing: true,
            ).roundToDouble(),
      );
    });

    testWidgets('EntryGridCard A/B switches between Classic and New Comfortable', (tester) async {
      final entry = _sampleEntry(
        progress: 4,
        total: 12,
        releaseState: ReleaseState.finished,
      );
      final actions = EntryActions(
        onOpen: (_) {},
        onEdit: (_) {},
        onStep: null,
        canStep: (_) => false,
        busy: EntryActions.idleBusy,
      );

      await tester.pumpWidget(_wrap(SizedBox(
        width: 140,
        height: 290,
        child: EntryGridCard(
          entry: entry,
          subType: DisplaySubType.comfortable,
          actions: actions,
          style: const EntryCardStyle(newComfortableGrid: true),
          now: DateTime.utc(2026, 4, 1),
        ),
      )));
      expect(find.byType(GridCardBar), findsNothing);
      expect(find.byType(GridEditButton), findsOneWidget);
      expect(find.byType(EntryProgressBar), findsOneWidget);
      expect(find.text('4/12 ep.'), findsOneWidget);
      // Title allows up to 2 lines in New Comfortable Grid.
      final titleWidget = tester.widget<Text>(find.text('Frieren'));
      expect(titleWidget.maxLines, 2);
      // Genres/tags are replaced with neutral avg. score + members below title.
      expect(find.text('Action, Drama'), findsNothing);
      expect(find.text('8.90'), findsOneWidget);
      expect(find.text('500K'), findsOneWidget);
      expect(find.byIcon(Icons.star_rounded), findsOneWidget);
      expect(find.byIcon(Icons.people_alt_rounded), findsOneWidget);
      // Blue "episodes aired" badge ('12') is hidden; red unseen badge ('+8') stays.
      expect(find.text('12'), findsNothing);
      expect(find.text('+8'), findsOneWidget);

      await tester.pumpWidget(_wrap(SizedBox(
        width: 140,
        height: 290,
        child: EntryGridCard(
          entry: entry,
          subType: DisplaySubType.comfortable,
          actions: actions,
          style: const EntryCardStyle(newComfortableGrid: false),
          now: DateTime.utc(2026, 4, 1),
        ),
      )));
      expect(find.byType(GridCardBar), findsOneWidget);
      expect(find.byType(GridEditButton), findsNothing);
    });
  });

  group('Item 5: Rapid +1 optimistic stepping & error rollback', () {
    test('coalesces rapid taps while first commit is in flight and rolls back on failure', () async {
      final entry = _sampleEntry(progress: 5, total: 12);
      final sentDeltas = <int>[];
      final completers = <Completer<ListEntryView>>[];
      final optimisticHistory = <int>[];
      ListEntryView? rolledBack;
      Object? errorSeen;

      final controller = RapidStepController(
        onCommit: (confirmed, delta) {
          sentDeltas.add(delta);
          final c = Completer<ListEntryView>();
          completers.add(c);
          return c.future;
        },
        onOptimistic: (opt, {required old}) => optimisticHistory.add(opt.progress),
        onCommitted: (_, {required old}) {},
        onRollback: (reverted, {required from}) => rolledBack = reverted,
        onError: (e) => errorSeen = e,
      );

      // 4 rapid taps in a row while request #1 is still in flight.
      controller.step(entry, 1); // 5 -> 6 (sends +1 immediately)
      controller.step(entry, 1); // 6 -> 7 (queued)
      controller.step(entry, 1); // 7 -> 8 (coalesced)
      controller.step(entry, 1); // 8 -> 9 (coalesced)

      expect(optimisticHistory, [6, 7, 8, 9]);
      expect(sentDeltas, [1]);

      // Complete first request (+1); controller should immediately flush remaining +3.
      completers.first.complete(entry.copyWith(progress: 6));
      await Future<void>.delayed(Duration.zero);
      expect(sentDeltas, [1, 3]);

      // Fail second request; controller rolls back to confirmed (6) and emits error.
      completers[1].completeError(Exception('network'));
      await Future<void>.delayed(Duration.zero);
      expect(rolledBack?.progress, 6);
      expect(errorSeen, isNotNull);

      controller.dispose();
    });

    testWidgets('EntryPlusOnePill never disables or shows CircularProgressIndicator when busy',
        (tester) async {
      var taps = 0;
      final busy = ValueNotifier<Set<int>>({1});
      addTearDown(busy.dispose);
      final actions = EntryActions(
        onOpen: (_) {},
        onEdit: (_) {},
        onStep: (_, __) => taps++,
        canStep: (_) => true,
        busy: busy,
      );

      await tester.pumpWidget(_wrap(EntryPlusOnePill(entry: _sampleEntry(), actions: actions)));
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('+1'), findsOneWidget);

      await tester.tap(find.text('+1'));
      await tester.tap(find.text('+1'));
      await tester.tap(find.text('+1'));
      expect(taps, 3);
    });
  });

  group('Item 6 & 7: List metadata, accented episode badge & Rewatched cover badge', () {
    test('mediaLine omits episode count when includeCount is false', () {
      final entry = _sampleEntry(mediaType: 'tv', total: 24, releaseStart: '2024-01-01');
      expect(mediaLine(entry), 'TV · 24 ep. · 2024');
      expect(mediaLine(entry, includeCount: false), 'TV · 2024');
    });

    testWidgets('ProgressText accents current progress with w800 weight', (tester) async {
      await tester.pumpWidget(_wrap(ProgressText(entry: _sampleEntry(progress: 10, total: 12))));
      final rich = tester.widget<RichText>(find.byType(RichText));
      final root = rich.text as TextSpan;
      expect(root.toPlainText(), '10/12 ep.');
      final leaves = <TextSpan>[];
      root.visitChildren((span) {
        if (span is TextSpan && span.text != null) leaves.add(span);
        return true;
      });
      expect(leaves.first.text, '10');
      expect(leaves.first.style?.fontWeight, FontWeight.w800);
    });

    testWidgets('RewatchPill appears inside cover Stack in Grid (including Compact) and List',
        (tester) async {
      final entry = _sampleEntry(timesRewatched: 2, releaseState: ReleaseState.finished);
      final actions = EntryActions(
        onOpen: (_) {},
        onEdit: (_) {},
        onStep: null,
        canStep: (_) => false,
        busy: EntryActions.idleBusy,
      );

      // Compact Grid now displays RewatchPill at top-right of cover.
      await tester.pumpWidget(_wrap(SizedBox(
        width: 140,
        height: 200,
        child: EntryGridCard(
          entry: entry,
          subType: DisplaySubType.compact,
          actions: actions,
          style: const EntryCardStyle(),
          now: DateTime.utc(2026, 4, 1),
        ),
      )));
      expect(find.byType(RewatchPill), findsOneWidget);

      // Comfortable List places RewatchPill inside the cover Stack.
      await tester.pumpWidget(_wrap(SizedBox(
        height: listRowExtent(DisplaySubType.comfortable),
        child: EntryListTile(
          entry: entry,
          subType: DisplaySubType.comfortable,
          actions: actions,
          style: const EntryCardStyle(),
          now: DateTime.utc(2026, 4, 1),
          locale: 'en',
        ),
      )));
      expect(find.byType(RewatchPill), findsOneWidget);
      // Metadata line omits "12 ep." and only prints "TV · 2024".
      expect(find.text('TV · 2024'), findsOneWidget);
    });
  });

  group('Item 8 & 11: Range filters, 4-season chips, and legacy custom Display coercion', () {
    test('ListDisplay.fromJson coerces legacy custom subtype to comfortable', () {
      final display = ListDisplay.fromJson({
        'type': 'list_vert',
        'subType': 'custom',
        'gridColumns': 3,
      });
      expect(display.subType, DisplaySubType.comfortable);
    });

    test('facetsFor builds ordered facets and filters ranges (year, episodes, length, score) + season',
        () {
      final entries = [
        _sampleEntry(
          id: 1,
          title: 'Short Classic',
          startSeason: 'winter',
          startSeasonYear: 1998,
          total: 12,
          episodeSeconds: 1440,
          meanScore: 8.8,
          source: 'original',
        ),
        _sampleEntry(
          id: 2,
          title: 'Long Modern',
          startSeason: 'fall',
          startSeasonYear: 2023,
          total: 64,
          episodeSeconds: 480,
          meanScore: 6.5,
          source: 'manga',
        ),
      ];

      final facets = facetsFor(entries, isAnime: true, now: DateTime.utc(2026, 4, 1));
      final keys = facets.map((f) => f.key).toList();
      expect(keys.indexOf(ListFacetKeys.genre), lessThan(keys.indexOf(ListFacetKeys.year)));
      expect(keys.indexOf(ListFacetKeys.year), lessThan(keys.indexOf(ListFacetKeys.episodes)));
      expect(keys.indexOf(ListFacetKeys.episodes),
          lessThan(keys.indexOf(ListFacetKeys.episodeLength)));
      expect(keys.indexOf(ListFacetKeys.episodeLength), lessThan(keys.indexOf(ListFacetKeys.score)));
      // Removed facets are absent; Source is restored.
      expect(keys, isNot(contains(ListFacetKeys.season)));
      expect(keys, contains(ListFacetKeys.source));
      expect(keys, isNot(contains(ListFacetKeys.rating)));
      expect(keys, isNot(contains(ListFacetKeys.repeating)));
      expect(keys, isNot(contains(ListFacetKeys.unseen)));
      // Format and Status do not allow negative selection.
      final formatFacet = facets.firstWhere((f) => f.key == ListFacetKeys.media);
      expect(formatFacet.allowExclude, isFalse);
      final statusFacet = facets.where((f) => f.key == ListFacetKeys.release).firstOrNull;
      expect(statusFacet?.allowExclude ?? false, isFalse);

      // Renamed Sort by labels & direction pills.
      final sorts = standardSortOptions(isAnime: true);
      final byKey = {for (final s in sorts) s.key: s};
      expect(byKey[ListSortKeys.updated]!.label, 'Updated');
      expect(byKey[ListSortKeys.score]!.label, 'Your score');
      expect(byKey[ListSortKeys.progress]!.label, 'Progress');
      expect(byKey[ListSortKeys.unseen]!.label, 'Unwatched');
      expect(byKey[ListSortKeys.nextAiring]!.label, 'Next airing');
      expect(byKey[ListSortKeys.nextAiring]!.ascendingLabel, 'Soonest');
      expect(byKey[ListSortKeys.nextAiring]!.descendingLabel, 'Latest');
      expect(byKey[ListSortKeys.mean]!.label, 'Average score');
      expect(byKey[ListSortKeys.scorers]!.label, 'Scored by');
      expect(byKey[ListSortKeys.releaseStart]!.label, 'Release date');
      expect(byKey[ListSortKeys.releaseEnd]!.label, 'End date');
      expect(byKey[ListSortKeys.listStart]!.label, 'Date started');

      // Year 1990s filter.
      final fYear = ListFilter.none.setRange(
        ListFacetKeys.year,
        const ListRangeFilter(min: 1990, max: 1999),
      );
      expect(filterEntries(entries, fYear).map((e) => e.id), [1]);

      // Season Fall filter.
      final fSeason = ListFilter.none.toggle(ListFacetKeys.season, 'fall');
      expect(filterEntries(entries, fSeason).map((e) => e.id), [2]);

      // Episodes Long 50+ filter.
      final fLong = ListFilter.none.setRange(
        ListFacetKeys.episodes,
        const ListRangeFilter(min: 50),
      );
      expect(filterEntries(entries, fLong).map((e) => e.id), [2]);

      // Episode length Under 10 min filter.
      final fShortLen = ListFilter.none.setRange(
        ListFacetKeys.episodeLength,
        const ListRangeFilter(max: 10),
      );
      expect(filterEntries(entries, fShortLen).map((e) => e.id), [2]);

      // Score 8+ filter.
      final fScore = ListFilter.none.setRange(
        ListFacetKeys.score,
        const ListRangeFilter(min: 8),
      );
      expect(filterEntries(entries, fScore).map((e) => e.id), [1]);
    });

    testWidgets('ListSortFilterSheet navigates inline to Sort and Display and shows live count',
        (tester) async {
      await tester.pumpWidget(_wrap(
        ListSortFilterSheet(
          settings: const ListViewSettings(
            sortKey: ListSortKeys.updated,
            display: ListDisplay(type: DisplayType.grid, gridColumns: 3),
          ),
          options: ListSortFilterOptions(
            sorts: standardSortOptions(isAnime: true),
            facets: facetsFor([_sampleEntry()], isAnime: true),
            displayTypes: const [DisplayType.list_vert, DisplayType.grid],
            matchCount: (_) => 9,
          ),
        ),
      ));

      expect(find.text('Show 9 titles'), findsOneWidget);
      expect(find.text(S.current.UserList_Sort), findsOneWidget);
      expect(find.text(S.current.UserList_Display), findsOneWidget);
      expect(find.text('Grid · Comfortable'), findsOneWidget);
      expect(find.textContaining('3 cols'), findsNothing);

      await tester.tap(find.text(S.current.UserList_Sort));
      await tester.pumpAndSettle();
      expect(find.text(S.current.Upv2_Filter_Sort_By), findsOneWidget);

      await tester.tap(find.byIcon(Icons.chevron_left_rounded));
      await tester.pumpAndSettle();

      await tester.tap(find.text(S.current.UserList_Display));
      await tester.pumpAndSettle();
      expect(find.text(S.current.UserList_Card_Style), findsOneWidget);
      expect(find.text(S.current.Upv2_New_Comfortable_Grid), findsOneWidget);
      expect(find.text(S.current.Upv2_New_Badge), findsOneWidget);
      final naturalPos = tester.getTopLeft(find.text(S.current.Upv2_New_Comfortable_Grid));
      final comfortablePos = tester.getTopLeft(find.text(S.current.UserList_Comfortable));
      expect(
        naturalPos.dy < comfortablePos.dy ||
            (naturalPos.dy == comfortablePos.dy && naturalPos.dx < comfortablePos.dx),
        isTrue,
      );
      expect(find.byType(SwitchListTile), findsNothing);
    });

    testWidgets('Range slider has no tooltips and suppresses preset match while dragging',
        (tester) async {
      const spec = ListRangeSpec(
        min: 1940,
        max: 2027,
        divisions: 87,
        presets: [ListRangePreset('2000s', min: 2000, max: 2009)],
      );
      expect(spec.formatRange(const ListRangeFilter(min: 2000, max: 2009)), '2000s');
      expect(
        spec.formatRange(const ListRangeFilter(min: 2000, max: 2009), matchPresets: false),
        '2000 to 2009',
      );

      await tester.pumpWidget(_wrap(
        ListSortFilterSheet(
          settings: const ListViewSettings(sortKey: ListSortKeys.updated),
          options: ListSortFilterOptions(
            sorts: standardSortOptions(isAnime: true),
            facets: facetsFor([_sampleEntry()], isAnime: true),
            displayTypes: const [],
          ),
        ),
      ));

      await tester.tap(find.text(S.current.Upv2_Filter_Score));
      await tester.pumpAndSettle();
      final slider = tester.widget<RangeSlider>(find.byType(RangeSlider));
      expect(slider.labels, isNull);
    });

    testWidgets('3+ selections show "N in" for Genres and "Item1, Item2 +1" for Format/Status',
        (tester) async {
      final entries = [
        _sampleEntry(
          id: 1,
          mediaType: 'tv',
          genres: const ['Action', 'Drama', 'Comedy'],
        ),
        _sampleEntry(id: 2, mediaType: 'movie', releaseState: ReleaseState.finished),
        _sampleEntry(id: 3, mediaType: 'ova', releaseState: ReleaseState.notYetReleased),
      ];
      final initialFilter = ListFilter.none
          .toggle(ListFacetKeys.genre, 'Action')
          .toggle(ListFacetKeys.genre, 'Drama')
          .toggle(ListFacetKeys.genre, 'Comedy')
          .toggle(ListFacetKeys.media, 'tv')
          .toggle(ListFacetKeys.media, 'movie')
          .toggle(ListFacetKeys.media, 'ova');

      await tester.pumpWidget(_wrap(
        ListSortFilterSheet(
          settings: ListViewSettings(sortKey: ListSortKeys.updated, filter: initialFilter),
          options: ListSortFilterOptions(
            sorts: standardSortOptions(isAnime: true),
            facets: facetsFor(entries, isAnime: true),
            displayTypes: const [],
          ),
        ),
      ));

      expect(find.text('3 in'), findsOneWidget);
      expect(find.text('TV, Movie +1'), findsOneWidget);
    });

    testWidgets('FilterSheetIcon uses no stroke shadows and Display value matches Sort color',
        (tester) async {
      await tester.pumpWidget(_wrap(
        ListSortFilterSheet(
          settings: const ListViewSettings(sortKey: ListSortKeys.updated),
          options: ListSortFilterOptions(
            sorts: standardSortOptions(isAnime: true),
            facets: facetsFor([_sampleEntry()], isAnime: true),
          ),
        ),
      ));

      final sortIcon = tester
          .widgetList<Icon>(find.descendant(
            of: find.byType(FilterSheetIcon),
            matching: find.byType(Icon),
          ))
          .first;
      expect(sortIcon.shadows, isNull);

      final sortValue = tester.widget<Text>(find.text(S.current.UserList_Sort_Updated));
      final displayValue = tester.widget<Text>(find.text('List · Comfortable'));
      expect(displayValue.style?.color, sortValue.style?.color);
    });
  });

  group('Item 10: Home Airing this week calendar strip & preferences migration', () {
    test('MalHomePreferences.withCalendarRow inserts airingCalendar at top once', () {
      final legacy = MalHomePreferences.fromJson({
        'sections': [
          {'type': SectionType.news.index, 'enabled': true, 'itemCount': 10},
        ],
        'friendsActivityAdded': true,
      });
      expect(legacy.sections.first.type, SectionType.airingCalendar);

      // Once marked added, removing it stays removed.
      final removed = MalHomePreferences.fromJson({
        'sections': [
          {'type': SectionType.news.index, 'enabled': true, 'itemCount': 10},
        ],
        'friendsActivityAdded': true,
        'airingCalendarAdded': true,
      });
      expect(removed.sections.any((s) => s.type == SectionType.airingCalendar), isFalse);
    });

    testWidgets('HomeAiringCalendarSection shows 7 days, +N badge, and taps open weekday',
        (tester) async {
      int? tappedWeekday;
      final sundayEntry1 = CalendarEntry(
        malId: 101,
        title: 'Blue Box',
        imageUrl: '',
        episode: 35,
        airingAt: DateTime.utc(2026, 4, 5, 14, 0),
        listStatus: 'watching',
      );
      final sundayEntry2 = CalendarEntry(
        malId: 102,
        title: 'Dragon Ball',
        imageUrl: '',
        episode: 10,
        airingAt: DateTime.utc(2026, 4, 5, 16, 0),
        listStatus: 'watching',
      );

      await tester.pumpWidget(_wrap(HomeAiringCalendarSection(
        section: HomeSectionPreference(type: SectionType.airingCalendar, itemCount: 7),
        nowOverride: DateTime.utc(2026, 4, 5, 10, 0), // Sunday
        weekOverride: {
          DateTime.sunday: [sundayEntry1, sundayEntry2],
        },
        onOpenCalendar: (day) => tappedWeekday = day,
      )));

      expect(find.text('Airing this week'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_forward_rounded), findsOneWidget);
      expect(find.text('+1'), findsOneWidget);
      await tester.tap(find.text('+1'));
      expect(tappedWeekday, DateTime.sunday);
    });

    test('groupAiringForCalendarWeek excludes next-week premieres from past weekdays of this week', () {
      // Saturday Dec 26, 2026 00:08 UTC -> current Mon..Sun week is Dec 21..Dec 27.
      final now = DateTime.utc(2026, 12, 26, 0, 8);
      final sundayShow = CalendarEntry(
        malId: 1,
        title: 'Ao no Hako Season 2',
        imageUrl: '',
        episode: 12,
        airingAt: DateTime.utc(2026, 12, 27, 7, 30), // Sunday this week
        listStatus: 'watching',
      );
      final nextFridayPremiere = CalendarEntry(
        malId: 2,
        title: 'Zombie no Afureta Sekai de Ore dake ga Osowarenai',
        imageUrl: '',
        episode: 1,
        airingAt: DateTime.utc(2027, 1, 1, 16, 0), // Friday NEXT week
        listStatus: 'plan_to_watch',
      );
      final ongoingFridayShow = CalendarEntry(
        malId: 3,
        title: 'Ongoing Friday Show',
        imageUrl: '',
        episode: 5,
        airingAt: DateTime.utc(2027, 1, 1, 15, 0), // Ep 5 next Fri -> Ep 4 aired Fri Dec 25
        listStatus: 'watching',
      );

      final grouped = groupAiringForCalendarWeek(
        [sundayShow, nextFridayPremiere, ongoingFridayShow],
        now: now,
        pref: TimezonePref.utc,
      );

      expect(grouped[DateTime.sunday]?.map((e) => e.malId), [1]);
      // Next Friday's Ep 1 premiere is NOT in this week's Friday slot.
      expect(grouped[DateTime.friday]?.map((e) => e.malId), [3]);
      expect(grouped[DateTime.friday]?.single.episode, 4);
    });
  });

  group('Round 6: Pick for me unaired filter, Creative review tag & M tile size', () {
    test('pickablePlanEntries excludes notYetReleased entries', () {
      final entries = [
        _sampleEntry(id: 1, releaseState: ReleaseState.finished),
        _sampleEntry(id: 2, releaseState: ReleaseState.notYetReleased),
        _sampleEntry(id: 3, releaseState: ReleaseState.releasing),
      ];
      expect(pickablePlanEntries(entries).map((e) => e.id).toList(), [1, 3]);
    });

    test('Details review filter tags include Creative', () {
      expect(malReviewAllTags, contains('Creative'));
      expect(malReviewTagIds['Creative'], 7);
    });

    test('Home M tile size stays 160x120 / 237', () {
      final m = getTileSizeValues(HomePageTileSize.m);
      expect(m.contentHeight, 160);
      expect(m.contentWidth, 120);
      expect(m.containerHeight, 237);
    });

    test('Source facet is restored in facetsFor when entries carry a source', () {
      final entry = _sampleEntry().copyWith();
      final withSource = ListEntryView(
        id: entry.id,
        category: entry.category,
        title: entry.title,
        mediaType: entry.mediaType,
        releaseState: entry.releaseState,
        source: 'manga',
      );
      final facets = facetsFor([withSource], isAnime: true);
      expect(facets.any((f) => f.key == ListFacetKeys.source), isTrue);
    });

    testWidgets('Redesigned Episode sheet loads Tenrai details, navigates prev/next, and omits bottom buttons',
        (tester) async {
      TenraiEpisodesStore.clearCache();
      TenraiEpisodesStore.loader = (animeId, page) async => {
            1: AnimeEpisode.fromJson({
              'mal_id': 1,
              'title': "The Journey's End",
              'title_romanji': 'Bouken no Owari',
              'duration': 1559,
              'aired': '2023-09-29T00:00:00+00:00',
              'score': 4.28,
              'synopsis': 'Episode 1 synopsis text.',
            }),
            2: AnimeEpisode.fromJson({
              'mal_id': 2,
              'title': "It Didn't Have to Be Magic...",
              'title_romanji': 'Betsu ni Mahou ja Nakutatte...',
              'duration': 1560,
              'aired': '2023-09-29T00:00:00+00:00',
              'score': 4.32,
              'synopsis': 'Episode 2 synopsis text.',
            }),
          };
      addTearDown(() {
        TenraiEpisodesStore.loader = null;
        TenraiEpisodesStore.clearCache();
      });

      const eps = [
        EpisodeEntry(number: 1, title: "The Journey's End"),
        EpisodeEntry(number: 2, title: "It Didn't Have to Be Magic..."),
      ];

      await tester.pumpWidget(_wrap(Builder(
        builder: (context) => TextButton(
          onPressed: () => showEpisodeSheet(context, 52991, eps[0], episodes: eps),
          child: const Text('Open'),
        ),
      )));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text("1. The Journey's End"), findsOneWidget);
      expect(find.text('Bouken no Owari'), findsOneWidget);
      expect(find.text('Episode 1 synopsis text.'), findsOneWidget);
      expect(find.text(S.current.Ep_Discussion), findsNothing);
      expect(find.text(S.current.Ep_Open_Mal), findsNothing);

      await tester.tap(find.byIcon(Icons.chevron_right_rounded));
      await tester.pumpAndSettle();

      expect(find.text("2. It Didn't Have to Be Magic..."), findsOneWidget);
      expect(find.text('Betsu ni Mahou ja Nakutatte...'), findsOneWidget);
      expect(find.text('Episode 2 synopsis text.'), findsOneWidget);
    });
  });

  group('Round 8: Episode sheet meta priority, pendingMeta, Airing pill & Grid My Score', () {
    test('EpisodeExtras suppresses Tenrai video thumbnails while pendingMeta is true', () {
      final videos = AnimeVideos.fromJson({
        'episodes': [
          {
            'mal_id': 1,
            'episode': 'Episode 1',
            'images': {
              'jpg': {'image_url': 'https://tenrai.example/ep1.jpg'},
            },
          },
        ],
      });
      final pending = EpisodeExtras.of(const {}, videos, pendingMeta: true);
      expect(pending.hasPictures, isTrue);
      expect(pending.thumbnail(1), isNull);

      final ready = EpisodeExtras.of(
        const {
          1: MetaEpisode(
            number: 1,
            thumbnail: 'https://meta.example/ep1.jpg',
          ),
        },
        videos,
        pendingMeta: false,
      );
      expect(ready.thumbnail(1), 'https://meta.example/ep1.jpg');
    });

    testWidgets(
        'Episode sheet prefers meta thumbnail, uses w500 Synopsis heading, and falls back to meta overview',
        (tester) async {
      TenraiEpisodesStore.clearCache();
      TenraiEpisodesStore.loader = (animeId, page) async => {
            1: AnimeEpisode.fromJson({
              'mal_id': 1,
              'title': 'First Step',
              'image_url': 'https://tenrai.example/ep1.jpg',
              'synopsis': '',
            }),
          };
      addTearDown(() {
        TenraiEpisodesStore.loader = null;
        TenraiEpisodesStore.clearCache();
      });

      const ep = EpisodeEntry(number: 1, title: 'First Step');
      const meta = MetaEpisode(
        number: 1,
        thumbnail: 'https://meta.example/ep1.jpg',
        overview: 'Fallback overview from meta API.',
      );

      await tester.pumpWidget(_wrap(Builder(
        builder: (context) => TextButton(
          onPressed: () => showEpisodeSheet(
            context,
            52991,
            ep,
            meta: meta,
            episodes: const [ep],
          ),
          child: const Text('Open'),
        ),
      )));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      final img = tester.widget<AppImage>(find.byType(AppImage).first);
      expect(img.url, 'https://meta.example/ep1.jpg');
      final heading = tester.widget<Text>(find.text(S.current.Ep_Synopsis));
      expect(heading.style?.fontWeight, FontWeight.w500);
      expect(find.text('Fallback overview from meta API.'), findsOneWidget);
    });

    testWidgets('HomeAiringCalendarSection +N pill has no border', (tester) async {
      final e1 = CalendarEntry(
        malId: 101,
        title: 'Blue Box',
        imageUrl: '',
        episode: 1,
        airingAt: DateTime.utc(2026, 4, 5, 14, 0),
        listStatus: 'watching',
      );
      final e2 = CalendarEntry(
        malId: 102,
        title: 'Frieren',
        imageUrl: '',
        episode: 2,
        airingAt: DateTime.utc(2026, 4, 5, 16, 0),
        listStatus: 'watching',
      );

      await tester.pumpWidget(_wrap(HomeAiringCalendarSection(
        section: HomeSectionPreference(type: SectionType.airingCalendar, itemCount: 7),
        nowOverride: DateTime.utc(2026, 4, 5, 10, 0),
        weekOverride: {
          DateTime.sunday: [e1, e2],
        },
        onOpenCalendar: (_) {},
      )));

      final badgeBox = tester.widget<Container>(
        find.ancestor(of: find.text('+1'), matching: find.byType(Container)).first,
      );
      final deco = badgeBox.decoration! as BoxDecoration;
      expect(deco.shape, BoxShape.circle);
      expect(deco.border, isNull);
    });

    testWidgets(
        'New Comfortable Grid shows My Score pill instead of avg score + members when scored',
        (tester) async {
      final actions = EntryActions(
        onOpen: (_) {},
        onEdit: (_) {},
        onStep: null,
        canStep: (_) => false,
        busy: EntryActions.idleBusy,
      );

      await tester.pumpWidget(_wrap(SizedBox(
        width: 140,
        height: 290,
        child: EntryGridCard(
          entry: _sampleEntry(
            score: 9,
            meanScore: 8.9,
            members: 500000,
            progress: 4,
            total: 12,
            timesRewatched: 2,
            releaseState: ReleaseState.finished,
          ),
          subType: DisplaySubType.comfortable,
          actions: actions,
          style: const EntryCardStyle(newComfortableGrid: true),
          now: DateTime.utc(2026, 4, 1),
        ),
      )));
      expect(find.text('9'), findsOneWidget);
      expect(find.byIcon(Icons.person_rounded), findsOneWidget);
      expect(find.text('8.90'), findsOneWidget);
      expect(find.text('500K'), findsOneWidget);
      expect(find.text('8.90 | 500K'), findsNothing);
      // Swapped corners: rewatch + unseen badge at top-start, my score at top-end.
      final rewatchX = tester.getTopLeft(find.byType(RewatchPill)).dx;
      final myScoreX = tester.getTopLeft(find.text('9')).dx;
      expect(rewatchX, lessThan(myScoreX));

      await tester.pumpWidget(_wrap(SizedBox(
        width: 140,
        height: 290,
        child: EntryGridCard(
          entry: _sampleEntry(
            score: 0,
            meanScore: 8.9,
            members: 500000,
            releaseState: ReleaseState.finished,
          ),
          subType: DisplaySubType.comfortable,
          actions: actions,
          style: const EntryCardStyle(newComfortableGrid: true),
          now: DateTime.utc(2026, 4, 1),
        ),
      )));
      expect(find.text('8.90'), findsOneWidget);
      expect(find.text('500K'), findsOneWidget);
      expect(find.text('8.90 | 500K'), findsNothing);
    });

    testWidgets('Comfortable list puts MeanScore inline on the metadata row below title',
        (tester) async {
      final actions = EntryActions(
        onOpen: (_) {},
        onEdit: (_) {},
        onStep: null,
        canStep: (_) => false,
        busy: EntryActions.idleBusy,
      );
      await tester.pumpWidget(_wrap(SizedBox(
        width: 390,
        height: listRowExtent(DisplaySubType.comfortable),
        child: EntryListTile(
          entry: _sampleEntry(
            meanScore: 9.24,
            mediaType: 'tv',
            releaseStart: '2023-09-29',
            releaseState: ReleaseState.finished,
          ),
          subType: DisplaySubType.comfortable,
          actions: actions,
          style: const EntryCardStyle(),
          now: DateTime.utc(2026, 4, 1),
          locale: 'en',
        ),
      )));
      final titleY = tester.getTopLeft(find.text('Frieren')).dy;
      final scoreY = tester.getTopLeft(find.text('9.24')).dy;
      final mediaY = tester.getTopLeft(find.text('TV · 2023')).dy;
      expect(scoreY, greaterThan(titleY));
      expect((scoreY - mediaY).abs(), lessThan(4.0));
    });

    test('EntryActions.primaryStatusAction routes unlisted cards to onQuickAdd', () {
      var quickAdded = 0;
      var edited = 0;
      final actions = EntryActions(
        onOpen: (_) {},
        onEdit: (_) => edited++,
        onQuickAdd: (_) => quickAdded++,
        onStep: null,
        canStep: (_) => false,
        busy: EntryActions.idleBusy,
      );
      final unlisted = _sampleEntry(status: null);
      final listed = _sampleEntry(status: ListEntryStatus.current);
      actions.primaryStatusAction(unlisted)!(unlisted);
      actions.primaryStatusAction(listed)!(listed);
      expect(quickAdded, 1);
      expect(edited, 1);
    });

    test('SheetTopBounce scales downward bounce amplitude with scroll speed', () {
      expect(SheetTopBounce.amplitudeForSpeed(100), 0.0);
      final slow = SheetTopBounce.amplitudeForSpeed(400);
      final medium = SheetTopBounce.amplitudeForSpeed(1800);
      final fast = SheetTopBounce.amplitudeForSpeed(4200);
      expect(slow, greaterThan(3.0));
      expect(slow, lessThan(8.0));
      expect(medium, greaterThan(slow * 2));
      expect(fast, closeTo(56.0, 0.01));
      expect(SheetTopBounce.amplitudeForSpeed(9000), closeTo(56.0, 0.01));
    });

    testWidgets('Comfortable Grid with gridShowsGenres displays relation tags instead of score/members',
        (tester) async {
      final actions = EntryActions(
        onOpen: (_) {},
        onEdit: (_) {},
        onStep: null,
        canStep: (_) => false,
        busy: EntryActions.idleBusy,
      );
      await tester.pumpWidget(_wrap(SizedBox(
        width: 140,
        height: 290,
        child: EntryGridCard(
          entry: _sampleEntry(
            genres: const ['Sequel', 'TV'],
            meanScore: 8.9,
            members: 500000,
            releaseState: ReleaseState.finished,
          ),
          subType: DisplaySubType.comfortable,
          actions: actions,
          style: const EntryCardStyle(
            newComfortableGrid: true,
            gridShowsGenres: true,
          ),
          now: DateTime.utc(2026, 4, 1),
        ),
      )));
      expect(find.text('Sequel, TV'), findsOneWidget);
      expect(find.text('500K'), findsNothing);
    });
  });

  group('Round 9: CategoryToggle, InterestStackPictures, Relative time & BlockedReviewers', () {
    testWidgets('InterestStackPictures renders 1 image by default and 2 when showBackImages is true',
        (tester) async {
      const urls = [
        'https://example.com/3.jpg',
        'https://example.com/2.jpg',
        'https://example.com/1.jpg',
      ];
      await tester.pumpWidget(_wrap(const SizedBox(
        width: 112,
        height: 154,
        child: InterestStackPictures(images: urls),
      )));
      expect(find.byType(AppImage), findsOneWidget);
      expect(find.byKey(const ValueKey('interest-stack-tab-1')), findsOneWidget);
      expect(find.byKey(const ValueKey('interest-stack-tab-2')), findsNothing);

      await tester.pumpWidget(_wrap(const SizedBox(
        width: 112,
        height: 154,
        child: InterestStackPictures(images: urls, showBackImages: true),
      )));
      expect(find.byType(AppImage), findsNWidgets(2));
    });

    testWidgets('CategoryToggle switches selection cleanly in underlined and editorial styles',
        (tester) async {
      var selected = 'anime';
      await tester.pumpWidget(_wrap(StatefulBuilder(
        builder: (context, setState) => CategoryToggle<String>(
          items: const [
            CategoryToggleItem(value: 'anime', label: 'Anime'),
            CategoryToggleItem(value: 'manga', label: 'Manga'),
          ],
          selected: selected,
          onSelected: (v) => setState(() => selected = v),
        ),
      )));
      await tester.tap(find.text('Manga'));
      await tester.pumpAndSettle();
      expect(selected, 'manga');

      var editorialSelected = 'anime';
      await tester.pumpWidget(_wrap(StatefulBuilder(
        builder: (context, setState) => CategoryToggle<String>(
          style: CategoryToggleStyle.editorial,
          items: const [
            CategoryToggleItem(value: 'anime', label: 'Anime'),
            CategoryToggleItem(value: 'manga', label: 'Manga'),
          ],
          selected: editorialSelected,
          onSelected: (v) => setState(() => editorialSelected = v),
        ),
      )));
      await tester.tap(find.text('Manga'));
      await tester.pumpAndSettle();
      expect(editorialSelected, 'manga');
    });

    test('formatReviewRelativeTime formats compact relative durations', () {
      final now = DateTime.utc(2026, 6, 18, 12, 0);
      expect(formatReviewRelativeTime('2026-06-18T11:55:00Z', now: now), '5m');
      expect(formatReviewRelativeTime('2026-06-18T09:00:00Z', now: now), '3h');
      expect(formatReviewRelativeTime('2026-06-14T12:00:00Z', now: now), '4d');
      expect(formatReviewRelativeTime('2026-05-15T12:00:00Z', now: now), '1mo');
      expect(formatReviewRelativeTime('2024-06-18T12:00:00Z', now: now), '2y');
    });

    test('BlockedReviewers blocks and unblocks case-insensitively', () async {
      SharedPreferences.setMockInitialValues({});
      BlockedReviewers.instance.resetForTest();
      await BlockedReviewers.instance.block('SpamUser');
      expect(BlockedReviewers.instance.isBlocked('spamuser'), isTrue);
      await BlockedReviewers.instance.unblock('SPAMUSER');
      expect(BlockedReviewers.instance.isBlocked('SpamUser'), isFalse);
      BlockedReviewers.instance.resetForTest();
    });

    test('ReviewDetailPage.reportUrlFor builds external MAL review report URL', () {
      expect(
        ReviewDetailPage.reportUrlFor(AnimeReview(malId: 12345)),
        'https://myanimelist.net/modules.php?go=report&type=review&id=12345',
      );
    });
  });

  group('Round 10: Staff crew layout & Display description', () {
    testWidgets('StaffCrewSection renders circular avatars, formatted medium names, primary roles, and sorts by seniority',
        (tester) async {
      final staff = [
        CharacterNode(
          name: Link(name: 'Yamada, Assistant', url: '/people/10/a'),
          role: 'Assistant Producer',
          image: '',
        ),
        CharacterNode(
          name: Link(name: 'Tanaka, Producer', url: '/people/11/p'),
          role: 'Producer',
          image: '',
        ),
        CharacterNode(
          name: Link(name: 'Saito, Director 1', url: '/people/1/dir_1'),
          role: 'Episode Director (eps 1, 8), Director',
          image: 'https://cdn.myanimelist.net/images/voiceactors/1.jpg',
        ),
        CharacterNode(
          name: Link(name: 'Call, Composer', url: '/people/12/m'),
          role: 'Music',
          image: '',
        ),
        CharacterNode(
          name: Link(name: 'Suzuki, Writer', url: '/people/13/w'),
          role: 'Series Composition',
          image: '',
        ),
        CharacterNode(
          name: Link(name: 'Nagasawa, Designer', url: '/people/14/d'),
          role: 'Character Design',
          image: '',
        ),
      ];
      await tester.pumpWidget(_wrap(SizedBox(
        width: 400,
        child: StaffCrewSection(staffList: staff),
      )));

      expect(find.text('Director 1 Saito'), findsOneWidget);
      expect(find.text('Assistant Yamada'), findsOneWidget);
      expect(find.byType(ClipOval), findsNWidgets(6));
      final nameWidget = tester.widget<Text>(find.text('Director 1 Saito'));
      expect(nameWidget.style?.fontWeight, FontWeight.w500);
      expect(nameWidget.style?.fontSize, 12);
      final roleWidget = tester.widget<Text>(find.text('Director').first);
      expect(roleWidget.style?.fontWeight, FontWeight.w400);
      expect(roleWidget.style?.fontSize, 11);
      expect(roleWidget.style?.color, const Color(0xFF858585));

      // Verify Director is placed at the very top-left (before Producer / Assistant Producer).
      final dirTop = tester.getTopLeft(find.text('Director 1 Saito')).dy;
      final asstTop = tester.getTopLeft(find.text('Assistant Yamada')).dy;
      expect(dirTop, lessThan(asstTop));
    });

    test('formatPersonName, primaryStaffRole & staffRoleSeniority follow AniList RELEVANCE order', () {
      expect(formatPersonName('Takezaki, Tadashi'), 'Tadashi Takezaki');
      expect(formatPersonName('Tadashi Takezaki'), 'Tadashi Takezaki');
      expect(formatPersonName('Kamiya, Hiroshi'), 'Hiroshi Kamiya');
      expect(primaryStaffRole('Director, Episode Director (eps 1, 8)'), 'Director');
      expect(primaryStaffRole('Episode Director (eps 1, 8), Director'), 'Director');
      expect(primaryStaffRole('Producer'), 'Producer');

      // AniList RELEVANCE hierarchy (verified against Sousou no Frieren, media 154587):
      expect(staffRoleSeniority('Original Story'), lessThan(staffRoleSeniority('Original Character Design')));
      expect(staffRoleSeniority('Original Character Design'), lessThan(staffRoleSeniority('Director')));
      expect(staffRoleSeniority('Director'), lessThan(staffRoleSeniority('Series Composition')));
      expect(staffRoleSeniority('Series Composition'), lessThan(staffRoleSeniority('Character Design')));
      expect(staffRoleSeniority('Character Design'), lessThan(staffRoleSeniority('Art Director')));
      expect(staffRoleSeniority('Art Director'), lessThan(staffRoleSeniority('Music')));
      expect(staffRoleSeniority('Music'), lessThan(staffRoleSeniority('Executive Producer')));
      expect(staffRoleSeniority('Executive Producer'), lessThan(staffRoleSeniority('Producer')));
      expect(staffRoleSeniority('Producer'), lessThan(staffRoleSeniority('Theme Song Performance (OP1)')));
      expect(staffRoleSeniority('Script (eps 1-28)'), lessThan(staffRoleSeniority('Episode Director (ep 1)')));
      expect(staffRoleSeniority('Episode Director (ep 1)'), lessThan(staffRoleSeniority('Storyboard (ep 1)')));
      expect(staffRoleSeniority('Storyboard (ep 1)'), lessThan(staffRoleSeniority('Chief Animation Director (OP2, eps 2-27)')));
      expect(staffRoleSeniority('Chief Animation Director (OP2, eps 2-27)'), lessThan(staffRoleSeniority('Animation Director (ep 2)')));
      expect(staffRoleSeniority('Animation Director (ep 2)'), lessThan(staffRoleSeniority('Key Animation (ep 4)')));

      final frierenSample = const [
        'Key Animation (ep 4)',
        'Producer',
        'Music',
        'Character Design',
        'Director',
        'Original Story',
        'Series Composition',
        'Original Character Design',
        'Art Director',
        'Executive Producer',
        'Episode Director (ep 1)',
      ];
      final sorted = sortStaffBySeniority(frierenSample, (r) => r);
      expect(sorted, [
        'Original Story',
        'Original Character Design',
        'Director',
        'Series Composition',
        'Character Design',
        'Art Director',
        'Music',
        'Executive Producer',
        'Producer',
        'Episode Director (ep 1)',
        'Key Animation (ep 4)',
      ]);
    });

    testWidgets('ProfileTabStrip syncs pill expansion in real time with TabController offset',
        (tester) async {
      late TabController controller;
      const tabs = [UserProfileTab.stats, UserProfileTab.friends, UserProfileTab.about];
      await tester.pumpWidget(_wrap(
        DefaultTabController(
          length: tabs.length,
          child: Builder(builder: (context) {
            controller = DefaultTabController.of(context);
            return ProfileTabStrip(controller: controller, tabs: tabs);
          }),
        ),
      ));
      await tester.pumpAndSettle();

      // Initially only Stats label is expanded.
      expect(find.text(S.current.Prof_Tab_Stats), findsOneWidget);
      expect(find.text(S.current.Prof_Tab_Friends), findsNothing);

      // Mid-gesture swipe (offset = 0.5, index still 0): BOTH tabs immediately show progress.
      controller.offset = 0.5;
      await tester.pump();
      expect(find.text(S.current.Prof_Tab_Stats), findsOneWidget);
      expect(find.text(S.current.Prof_Tab_Friends), findsOneWidget);
      final statsAlign = tester.widget<Align>(
        find.ancestor(of: find.text(S.current.Prof_Tab_Stats), matching: find.byType(Align)).first,
      );
      final friendsAlign = tester.widget<Align>(
        find.ancestor(of: find.text(S.current.Prof_Tab_Friends), matching: find.byType(Align)).first,
      );
      expect(statsAlign.widthFactor, closeTo(0.5, 0.01));
      expect(friendsAlign.widthFactor, closeTo(0.5, 0.01));
    });

    testWidgets('emptyAvatarIconColor adapts to light and dark themes', (tester) async {
      Color? lightColor;
      Color? darkColor;
      await tester.pumpWidget(Theme(
        data: ThemeData.light(),
        child: Builder(builder: (c) {
          lightColor = emptyAvatarIconColor(c);
          return const SizedBox.shrink();
        }),
      ));
      await tester.pumpWidget(Theme(
        data: ThemeData.dark(),
        child: Builder(builder: (c) {
          darkColor = emptyAvatarIconColor(c);
          return const SizedBox.shrink();
        }),
      ));
      expect(lightColor, Colors.black);
      expect(darkColor, Colors.white);
    });

    testWidgets('AppPopupMenu opens custom trigger and invokes onSelected', (tester) async {
      String? picked;
      await tester.pumpWidget(_wrap(Center(
        child: AppPopupMenu<String>(
          onSelected: (v) => picked = v,
          itemBuilder: (_) => const [
            AppMenuHeader('Sort'),
            AppMenuItem(value: 'a', label: 'Alpha', selected: true),
            AppMenuDivider(),
            AppMenuItem(value: 'b', label: 'Beta', destructive: true),
          ],
          child: const Text('Open Menu'),
        ),
      )));
      await tester.tap(find.text('Open Menu'));
      await tester.pumpAndSettle();
      expect(find.text('Sort'), findsOneWidget);
      expect(find.text('Alpha'), findsOneWidget);
      expect(find.text('Beta'), findsOneWidget);
      await tester.tap(find.text('Beta'));
      await tester.pumpAndSettle();
      expect(picked, 'b');
    });
  });

  group('Round 11: Unified Comfortable Grid highlight & damped picture drag', () {
    test('previewDampedDragOffset decreases sensitivity as drag grows and is symmetric', () {
      const h = 800.0;
      final d1 = previewDampedDragOffset(50, h);
      final d2 = previewDampedDragOffset(150, h);
      final d3 = previewDampedDragOffset(400, h);
      expect(d1, greaterThan(0));
      expect(d2, greaterThan(d1));
      expect(d3, greaterThan(d2));
      // Diminishing sensitivity: gain per raw pixel strictly decreases.
      expect(d1 / 50, greaterThan(d2 / 150));
      expect(d2 / 150, greaterThan(d3 / 400));
      // Symmetric for upward drags.
      expect(previewDampedDragOffset(-150, h), closeTo(-d2, 1e-9));
    });

    test('previewDragScale shrinks smoothly with drag and floors at 70%', () {
      const h = 800.0;
      expect(previewDragScale(0, h), 1.0);
      final s1 = previewDragScale(80, h);
      final s2 = previewDragScale(240, h);
      final sHuge = previewDragScale(10000, h);
      expect(s1, lessThan(1.0));
      expect(s2, lessThan(s1));
      expect(s2, greaterThanOrEqualTo(0.70));
      expect(sHuge, closeTo(0.70, 1e-9));
    });

    testWidgets('Comfortable Grid (classic & new) uses one unified InkWell across poster and metadata',
        (tester) async {
      var opened = 0;
      final actions = EntryActions(
        onOpen: (_) => opened++,
        onEdit: null,
        onStep: null,
        canStep: (_) => false,
        busy: EntryActions.idleBusy,
      );

      for (final isNew in [false, true]) {
        opened = 0;
        await tester.pumpWidget(_wrap(SizedBox(
          width: 150,
          height: 270,
          child: EntryGridCard(
            entry: _sampleEntry(title: 'Frieren', genres: const ['Adventure', 'Fantasy']),
            subType: DisplaySubType.comfortable,
            actions: actions,
            style: EntryCardStyle(newComfortableGrid: isNew),
            now: DateTime.utc(2026, 4, 1),
          ),
        )));

        // Exactly one active card-level InkWell (GridCardBar/GridEditButton sit
        // separately with onEdit == null), using black highlight/splash on images,
        // and its rect spans the entire card.
        final activeInkWells = find.byWidgetPredicate(
          (w) => w is InkWell && w.onTap != null,
        );
        expect(activeInkWells, findsOneWidget);
        final inkWell = tester.widget<InkWell>(activeInkWells);
        expect(inkWell.highlightColor, AppColors.imageHighlight);
        expect(inkWell.splashColor, AppColors.imageSplash);
        expect(tester.getRect(activeInkWells), tester.getRect(find.byType(EntryGridCard)));
        // Tapping both the poster and metadata opens the entry via that single InkWell.
        await tester.tapAt(tester.getTopLeft(find.byType(EntryGridCard)) + const Offset(40, 40));
        await tester.tapAt(tester.getCenter(find.text('Frieren')));
        await tester.pump(const Duration(seconds: 1));
        expect(opened, 2);
      }
    });

    testWidgets('zoomInImageList keeps only the active page Hero mounted while swiping',
        (tester) async {
      await tester.pumpWidget(_wrap(Builder(
        builder: (context) => ElevatedButton(
          onPressed: () => zoomInImageList(
            context,
            const [
              'assets/images/anime-icon.png',
              'assets/images/anilist-icon.png',
              'assets/images/error_image.png',
            ],
            0,
            const ['tag-0', 'tag-1', 'tag-2'],
          ),
          child: const Text('Open'),
        ),
      )));

      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      // Initially only page 0 has an active Hero.
      var heroes = tester.widgetList<Hero>(find.byType(Hero)).toList();
      expect(heroes, hasLength(1));
      expect(heroes.single.tag, 'tag-0');

      // Mid-swipe toward page 1 (both page 0 and page 1 mounted in PageView):
      // still strictly ONE Hero (never both previous and current simultaneously).
      await tester.drag(find.byType(PageView), const Offset(-500, 0));
      await tester.pump();
      heroes = tester.widgetList<Hero>(find.byType(Hero)).toList();
      expect(heroes, hasLength(1));
      expect(heroes.single.tag, 'tag-1');

      await tester.pump(const Duration(milliseconds: 400));
      heroes = tester.widgetList<Hero>(find.byType(Hero)).toList();
      expect(heroes, hasLength(1));
      expect(heroes.single.tag, 'tag-1');
    });

    testWidgets('zoomInImageList invokes onClosed after pop animation finishes', (tester) async {
      var closed = 0;
      var lastPage = 0;
      await tester.pumpWidget(_wrap(Builder(
        builder: (context) => ElevatedButton(
          onPressed: () => zoomInImageList(
            context,
            const [
              'assets/images/anime-icon.png',
              'assets/images/anilist-icon.png',
            ],
            0,
            const ['close-tag-0', 'close-tag-1'],
            null,
            (next) => lastPage = next,
            () => closed++,
          ),
          child: const Text('Open'),
        ),
      )));

      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      await tester.drag(find.byType(PageView), const Offset(-500, 0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(lastPage, 1);
      expect(closed, 0);

      await tester.tap(find.byKey(const ValueKey('preview-close')));
      // maybePop() resolves asynchronously before starting the reverse ticker.
      await tester.pump();
      await tester.pump();
      // Not yet fired mid-pop while Hero is still flying back.
      await tester.pump(const Duration(milliseconds: 110));
      expect(closed, 0);
      // Fires on the frame the 220ms reverse animation finishes (isDone uses
      // strict time > duration, so >220ms), and only once even after
      // route.completed settles.
      await tester.pump(const Duration(milliseconds: 130));
      expect(closed, 1);
      await tester.pump(const Duration(seconds: 1));
      expect(closed, 1);
    });

    testWidgets('zoomInImageList invokes onClosed once when route is removed without animation',
        (tester) async {
      var closed = 0;
      late BuildContext hostContext;
      await tester.pumpWidget(_wrap(Builder(
        builder: (context) {
          hostContext = context;
          return ElevatedButton(
            onPressed: () => zoomInImageList(
              context,
              const ['assets/images/anime-icon.png'],
              0,
              const ['remove-tag-0'],
              null,
              null,
              () => closed++,
            ),
            child: const Text('Open'),
          );
        },
      )));

      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(closed, 0);

      // Remove the top preview route directly (no reverse animation).
      final nav = Navigator.of(hostContext, rootNavigator: true);
      Route<dynamic>? previewRoute;
      nav.popUntil((route) {
        previewRoute = route;
        return true;
      });
      nav.removeRoute(previewRoute!);
      await tester.pump();
      expect(closed, 1);
      await tester.pump(const Duration(seconds: 1));
      expect(closed, 1);
    });

    Future<void> seedCachedPicture(
      WidgetTester tester,
      String url, {
      required int width,
      required int height,
      required Size surfaceSize,
    }) async {
      final dpr = tester.view.devicePixelRatio;
      final stripHeight = AnimePictures.stripHeightFor(surfaceSize.width);
      final img = (await tester.runAsync(() async {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        canvas.drawRect(
          Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
          Paint()..color = const Color(0xFF4488CC),
        );
        final picture = recorder.endRecording();
        try {
          return await picture.toImage(width, height);
        } finally {
          picture.dispose();
        }
      }))!;

      for (final provider in [
        AppImage.provider(
          url,
          logicalHeight: stripHeight,
          devicePixelRatio: dpr,
          fit: BoxFit.contain,
        ),
        AppImage.provider(
          url,
          logicalWidth: surfaceSize.width * 2,
          logicalHeight: surfaceSize.height * 2,
          devicePixelRatio: dpr,
          fit: BoxFit.contain,
        ),
      ]) {
        final key = await provider.obtainKey(ImageConfiguration.empty);
        PaintingBinding.instance.imageCache.putIfAbsent(
          key,
          () => OneFrameImageStreamCompleter(
            SynchronousFuture(ImageInfo(image: img.clone())),
          ),
        );
      }
      img.dispose();
    }

    testWidgets('AnimePictures filters empty URLs and caps wide tiles at 4:3 while keeping portrait ratio',
        (tester) async {
      const surface = Size(600, 800);
      await tester.binding.setSurfaceSize(surface);
      addTearDown(() async {
        PaintingBinding.instance.imageCache.clear();
        PaintingBinding.instance.imageCache.clearLiveImages();
        await tester.binding.setSurfaceSize(null);
      });

      const portraitUrl = 'https://example.test/portrait.jpg';
      const wideUrl = 'https://example.test/wide.jpg';
      await seedCachedPicture(tester, portraitUrl, width: 200, height: 400, surfaceSize: surface);
      await seedCachedPicture(tester, wideUrl, width: 800, height: 400, surfaceSize: surface);

      await tester.pumpWidget(_wrap(AnimePictures(
        pictures: [
          Picture(large: null),
          Picture(large: ''),
          Picture(large: portraitUrl),
          Picture(large: wideUrl),
        ],
      )));
      await tester.pump();

      final tiles = find.descendant(
        of: find.byType(AnimePictures),
        matching: find.byType(ClipRRect),
      );
      expect(tiles, findsNWidgets(2));

      final stripHeight = AnimePictures.stripHeightFor(surface.width);
      final portraitSize = tester.getSize(tiles.at(0));
      final wideSize = tester.getSize(tiles.at(1));
      expect(portraitSize.height, closeTo(stripHeight, 0.5));
      expect(portraitSize.width, closeTo(stripHeight * 0.5, 1.0));
      expect(wideSize.height, closeTo(stripHeight, 0.5));
      expect(wideSize.width, closeTo(stripHeight * (4 / 3), 1.0));
    });

    testWidgets('AnimePictures avoids tap/close blank frames and swaps hidden tile on swipe',
        (tester) async {
      const surface = Size(600, 800);
      await tester.binding.setSurfaceSize(surface);
      addTearDown(() async {
        PaintingBinding.instance.imageCache.clear();
        PaintingBinding.instance.imageCache.clearLiveImages();
        await tester.binding.setSurfaceSize(null);
      });

      const url0 = 'https://example.test/pic-0.jpg';
      const url1 = 'https://example.test/pic-1.jpg';
      await seedCachedPicture(tester, url0, width: 200, height: 400, surfaceSize: surface);
      await seedCachedPicture(tester, url1, width: 200, height: 400, surfaceSize: surface);

      await tester.pumpWidget(_wrap(AnimePictures(
        pictures: [
          Picture(large: url0),
          Picture(large: url1),
        ],
      )));
      await tester.pump();

      List<Visibility> tileVisibilities() => tester
          .widgetList<Visibility>(
            find.descendant(
              of: find.byType(AnimePictures),
              matching: find.byType(Visibility),
            ),
          )
          .toList();

      // Before tap: both tiles visible.
      expect(tileVisibilities().map((v) => v.visible).toList(), [true, true]);

      // Tap tile 0: on the very first frame before the Hero flight takes over,
      // the Hero child's Visibility stays visible so tile 0 never flashes blank.
      final firstTile = find
          .descendant(
            of: find.byType(AnimePictures),
            matching: find.byType(ClipRRect),
          )
          .first;
      await tester.tap(firstTile);
      await tester.pump();
      expect(
        tester.widget<Hero>(find.descendant(
          of: find.byType(AnimePictures),
          matching: find.byType(Hero),
        ).first).child,
        isA<Visibility>().having((v) => v.visible, 'visible', isTrue),
      );

      // Once open: Hero placeholder hides tile 0 while tile 1 remains visible.
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(PageView), findsOneWidget);
      expect(tileVisibilities().map((v) => v.visible).toList(), [false, true]);

      // Swipe preview to page 1: tile 0's placeholder becomes visible again and
      // tile 1 is hidden instead.
      await tester.drag(find.byType(PageView), const Offset(-500, 0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(tileVisibilities().map((v) => v.visible).toList(), [true, false]);

      // Close preview: on the frame the 220ms reverse animation lands, both
      // tiles are immediately visible again (no post-flight blank frame).
      await tester.tap(find.byKey(const ValueKey('preview-close')));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 240));
      expect(tileVisibilities().map((v) => v.visible).toList(), [true, true]);
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(PageView), findsNothing);
    });
  });

  group('Quick-add button action preference', () {
    test('ContentPreferences persists quickAddAction with addToList default', () {
      const defaults = ContentPreferences();
      expect(defaults.quickAddAction, QuickAddAction.addToList);
      final openSheet = defaults.copyWith(quickAddAction: QuickAddAction.openSheet);
      expect(
        ContentPreferences.fromJson(openSheet.toJson()).quickAddAction,
        QuickAddAction.openSheet,
      );
    });

    test('EntryActions.primaryStatusAction follows QuickAddAction preference', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final bloc = PreferencesBloc(store: PreferencesStore(prefs));
      addTearDown(() async {
        await bloc.close();
        Preferences.reset();
      });

      var quickAdds = 0;
      var edits = 0;
      final actions = EntryActions(
        onOpen: (_) {},
        onEdit: (_) => edits++,
        onQuickAdd: (_) => quickAdds++,
        onStep: null,
        canStep: (_) => false,
        busy: EntryActions.idleBusy,
      );
      final unlisted = _sampleEntry(status: null);

      actions.primaryStatusAction(unlisted)?.call(unlisted);
      expect(quickAdds, 1);
      expect(edits, 0);

      bloc.add(
        ContentPreferencesChanged((p) => p.copyWith(quickAddAction: QuickAddAction.openSheet)),
      );
      await bloc.stream.firstWhere((s) => s.content.quickAddAction == QuickAddAction.openSheet);

      actions.primaryStatusAction(unlisted)?.call(unlisted);
      expect(quickAdds, 1);
      expect(edits, 1);
    });
  });

  group('Compact List other-user alignment & Related card hiding', () {
    testWidgets('Compact List aligns other-user mark to bottom-end and omits ProgressText',
        (tester) async {
      final entry = _sampleEntry(
        status: ListEntryStatus.completed,
        progress: 12,
        total: 12,
        score: 9,
        releaseState: ReleaseState.finished,
      );
      final actions = EntryActions(
        onOpen: (_) {},
        onEdit: null,
        onStep: null,
        canStep: (_) => false,
        busy: EntryActions.idleBusy,
      );
      const markKey = ValueKey('other-user-mark');
      await tester.pumpWidget(_wrap(SizedBox(
        width: 390,
        height: listRowExtent(DisplaySubType.compact),
        child: EntryListTile(
          entry: entry,
          subType: DisplaySubType.compact,
          actions: actions,
          style: const EntryCardStyle(colorScoreByStatus: true),
          now: DateTime.utc(2026, 4, 1),
          locale: 'en',
          mark: const SizedBox(key: markKey, width: 40, height: 18),
        ),
      )));

      expect(find.byType(ProgressText), findsNothing);
      final coverRect = tester.getRect(find.byType(EntryCover));
      final markRect = tester.getRect(find.byKey(markKey));
      expect(markRect.bottom, closeTo(coverRect.bottom, 1.0));
    });

    testWidgets('EntryGridCard hides user score, progress count, and progress bar when hideUserScoreAndProgress is true',
        (tester) async {
      final entry = _sampleEntry(
        status: ListEntryStatus.current,
        progress: 4,
        total: 12,
        score: 9,
        releaseState: ReleaseState.finished,
      );
      final actions = EntryActions(
        onOpen: (_) {},
        onEdit: (_) {},
        onStep: null,
        canStep: (_) => false,
        busy: EntryActions.idleBusy,
      );
      await tester.pumpWidget(_wrap(SizedBox(
        width: 140,
        height: 290,
        child: EntryGridCard(
          entry: entry,
          subType: DisplaySubType.comfortable,
          actions: actions,
          style: const EntryCardStyle(
            newComfortableGrid: true,
            gridShowsGenres: true,
            hideUserScoreAndProgress: true,
          ),
          now: DateTime.utc(2026, 4, 1),
        ),
      )));

      expect(find.byType(GridEditButton), findsOneWidget);
      expect(find.byType(EntryProgressBar), findsNothing);
      expect(find.text('4/12 ep.'), findsNothing);
      expect(find.text('9'), findsNothing);
      expect(find.text('+8'), findsNothing);
    });

    testWidgets('Filters sheet never dismisses or resets sub-view when flinging back up to the top',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final genres = [for (var i = 0; i < 40; i++) 'Genre $i'];
      await tester.pumpWidget(_wrap(Builder(
        builder: (context) => ElevatedButton(
          onPressed: () {
            showListSortFilterSheet(
              context,
              settings: const ListViewSettings(sortKey: ListSortKeys.updated),
              options: ListSortFilterOptions(
                sorts: standardSortOptions(isAnime: true),
                facets: [
                  ListFilterFacet(
                    key: ListFacetKeys.genre,
                    label: 'Genres',
                    picker: true,
                    options: [
                      for (final g in genres) SelectOption(g, g),
                    ],
                  ),
                ],
                displayTypes: const [DisplayType.grid, DisplayType.list_vert],
              ),
            );
          },
          child: const Text('Open Filters'),
        ),
      )));

      await tester.tap(find.text('Open Filters'));
      await tester.pumpAndSettle();
      expect(find.byType(ListSortFilterSheet), findsOneWidget);

      // Navigate into the Genres sub-view and select Genre 0.
      await tester.tap(find.text('Genres'));
      await tester.pumpAndSettle();
      expect(find.text('Genre 0'), findsOneWidget);
      await tester.tap(find.text('Genre 0'));
      await tester.pumpAndSettle();

      final scrollFinder = find.descendant(
        of: find.byType(ListSortFilterSheet),
        matching: find.byType(SingleChildScrollView),
      );
      // Scroll well down into the Genres list.
      await tester.drag(scrollFinder, const Offset(0, -400));
      await tester.pumpAndSettle();

      // Fling aggressively back up to hit the top edge: SheetTopBounce must
      // remain purely visual — never dismiss the sheet, never kick back to
      // main view, and never lose sub-view state.
      await tester.fling(scrollFinder, const Offset(0, 600), 3500);
      await tester.pumpAndSettle();
      expect(find.byType(ListSortFilterSheet), findsOneWidget);
      expect(find.text('Genre 0'), findsOneWidget);
      expect(
        tester
            .widget<FilterSheetPillChip>(
              find.ancestor(
                of: find.text('Genre 0'),
                matching: find.byType(FilterSheetPillChip),
              ),
            )
            .included,
        isTrue,
      );
      final chipMaterial = tester.widget<Material>(
        find
            .ancestor(of: find.text('Genre 0'), matching: find.byType(Material))
            .first,
      );
      final scheme = Theme.of(tester.element(find.text('Genre 0'))).colorScheme;
      expect(chipMaterial.color, scheme.primary.withValues(alpha: 0.16));
      expect(
        chipMaterial.shape,
        StadiumBorder(side: BorderSide(color: scheme.primary, width: 1.4)),
      );
    });
  });
}
