import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:mywatchlist/constants/constants.dart'
    show DisplaySubType, nullOrEmpty;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/studios/studio_screen.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_anime_videos.dart';
import 'package:mywatchlist/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/services/api/MAL/scrapper/anime_detailed_html.dart'
    show InterestStack;
import 'package:mywatchlist/services/api/MAL/scrapper/studio_page.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/utils/web_launcher.dart';
import 'package:mywatchlist/widgets/MAL/content/intereststackwidget.dart';
import 'package:mywatchlist/widgets/MAL/content/videowidget.dart';
import 'package:mywatchlist/widgets/MAL/home/animecardbar.dart';
import 'package:mywatchlist/widgets/MAL/home/animegridcard.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/forum/bbcode_widget.dart';
import 'package:mywatchlist/widgets/forum/club_html_webview.dart';
import 'package:mywatchlist/widgets/forum/forum_common.dart';
import 'package:mywatchlist/widgets/user/contenteditwidget.dart';
import 'package:mywatchlist/widgets/user/edit/edit_fields.dart' show StatusButton;
import 'package:mywatchlist/widgets/user/edit/edit_rules.dart';
import 'package:mywatchlist/widgets/user/edit/list_entry.dart';
import 'package:mywatchlist/widgets/user/edit/list_entry_service.dart';
import 'package:mywatchlist/widgets/user/list/user_list_tab.dart'
    show listGridGaps, listGridPadding;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:youtube_player_flutter/youtube_player_flutter.dart';

class _FakeYoutubeController extends YoutubePlayerController {
  _FakeYoutubeController({
    YoutubePlayerValue? initialValue,
    double initialTime = 0,
    double initialLoaded = 0.5,
  })  : _current = initialValue ??
            const YoutubePlayerValue(
              playerState: PlayerState.playing,
              metaData: YoutubeMetaData(
                videoId: 'dQw4w9WgXcQ',
                duration: Duration(seconds: 120),
              ),
            ),
        _time = initialTime,
        _loaded = initialLoaded;

  final _values = StreamController<YoutubePlayerValue>.broadcast();
  final _videoStates = StreamController<YoutubeVideoState>.broadcast();

  YoutubePlayerValue _current;
  double _time;
  final double _loaded;

  final List<double> seekCalls = [];
  int playCalls = 0;
  int pauseCalls = 0;

  @override
  Stream<YoutubePlayerValue> get stream => _values.stream;

  @override
  Stream<YoutubeVideoState> get videoStateStream => _videoStates.stream;

  @override
  YoutubePlayerValue get value => _current;

  @override
  YoutubeMetaData get metadata => _current.metaData;

  @override
  double get currentTime => _time;

  @override
  double get videoLoadedFraction => _loaded;

  void emitValue(YoutubePlayerValue next) {
    _current = next;
    _values.add(next);
  }

  void emitVideoState(Duration position, {double loadedFraction = 0.5}) {
    _time = position.inMilliseconds / 1000.0;
    _videoStates.add(
      YoutubeVideoState(position: position, loadedFraction: loadedFraction),
    );
  }

  @override
  void seekTo({required double seconds, bool allowSeekAhead = false}) {
    seekCalls.add(seconds);
    _time = seconds;
  }

  @override
  void playVideo() {
    playCalls++;
  }

  @override
  void pauseVideo() {
    pauseCalls++;
  }

  @override
  void close() {
    unawaited(_values.close());
    unawaited(_videoStates.close());
    super.close();
  }
}

class _FakeEditService implements ListEntryService {
  _FakeEditService(this.content);

  final EditableContent content;

  @override
  bool get canEdit => true;

  @override
  Future<EditableContent> load(int id, {required bool isAnime}) async => content;

  @override
  Future<EntryUpdate> update(
    int id, {
    required bool isAnime,
    required EntryPatch patch,
    ListEntry? previous,
  }) async {
    final prev = previous ?? const ListEntry(status: 'watching');
    final next = ListEntry(
      status: patch.status ?? prev.status,
      score: patch.score ?? prev.score,
      progress: patch.progress ?? prev.progress,
      volumes: patch.volumes ?? prev.volumes,
    );
    return EntryUpdate(next, next);
  }

  @override
  Future<void> delete(int id, {required bool isAnime}) async {}
}

Widget _localizedApp(
  Widget child, {
  Key? appKey,
  ThemeData? theme,
}) {
  return MaterialApp(
    key: appKey,
    theme: theme ?? ThemeData.light(useMaterial3: true),
    localizationsDelegates: const [
      S.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: S.delegate.supportedLocales,
    home: Scaffold(body: child),
  );
}

void main() {
  setUpAll(() => S.load(const Locale('en')));

  // -------------------------------------------------------------------------
  // 1. nullOrEmpty
  // -------------------------------------------------------------------------
  group('Round 10 (1) — nullOrEmpty handles String, List/Iterable, Map', () {
    test('handles String values accurately', () {
      expect(nullOrEmpty(null), isTrue);
      expect(nullOrEmpty(''), isTrue);
      expect(nullOrEmpty('   \t\n '), isTrue);
      expect(nullOrEmpty('https://img.youtube.com/vi/abc/hqdefault.jpg'), isFalse);
    });

    test('handles List, Set/Iterable, and Map values accurately', () {
      expect(nullOrEmpty(<int>[]), isTrue);
      expect(nullOrEmpty([1]), isFalse);
      expect(nullOrEmpty(<String>{}), isTrue);
      expect(nullOrEmpty({'a'}), isFalse);
      expect(nullOrEmpty(<String, dynamic>{}), isTrue);
      expect(nullOrEmpty({'k': 'v'}), isFalse);
    });
  });

  // -------------------------------------------------------------------------
  // 2. VideosWidget renders AppImage with promo thumbnail URL
  // -------------------------------------------------------------------------
  group('Round 10 (2) — VideosWidget renders AppImage thumbnails', () {
    testWidgets('renders AppImage for jikan-edge snake_case & Jikan/Tenrai promo payloads',
        (tester) async {
      final edgePromo = PromoVideo.fromJson({
        'title': 'PV 5',
        'video_url': 'https://www.youtube.com/embed/dQw4w9WgXcQ?enablejsapi=1',
        'thumbnail_url': 'https://img.youtube.com/vi/dQw4w9WgXcQ/sddefault.jpg',
      });
      final jikanPromo = PromoVideo(
        title: 'PV 4',
        trailer: Trailer(
          youtubeId: 'abc123XYZ99',
          url: 'https://www.youtube.com/watch?v=abc123XYZ99',
          images: TrailerImages(
            largeImageUrl: 'https://img.youtube.com/vi/abc123XYZ99/hqdefault.jpg',
          ),
        ),
      );
      final videos = AnimeVideos(promo: [edgePromo, jikanPromo]);

      await tester.pumpWidget(_localizedApp(
        VideosWidget(
          horizPadding: 12,
          videos: videos,
        ),
      ));
      await tester.pump();

      final appImages = tester.widgetList<AppImage>(find.byType(AppImage)).toList();
      expect(appImages, hasLength(2));
      // VideosWidget orders promos oldest -> newest (undated newest-first lists are reversed)
      // and uses BoxFit.fitHeight matching AnimePictures.
      expect(appImages[0].url, 'https://img.youtube.com/vi/abc123XYZ99/hqdefault.jpg');
      expect(appImages[1].url, 'https://img.youtube.com/vi/dQw4w9WgXcQ/sddefault.jpg');
      expect(appImages[0].fit, BoxFit.fitHeight);
      expect(appImages[1].fit, BoxFit.fitHeight);
    });

    test('VideoTile.orderOldestFirst sorts by publishedAt asc, then sortOrder asc, else reverses', () {
      final dated = [
        VideoTile('New', 'v2', 'u2', publishedAt: DateTime.utc(2025, 5, 1)),
        VideoTile('Old', 'v1', 'u1', publishedAt: DateTime.utc(2024, 1, 1)),
      ];
      expect(VideoTile.orderOldestFirst(dated).map((t) => t.title).toList(), ['Old', 'New']);

      final byId = [
        VideoTile('Ep 12', 'v12', 'u12', sortOrder: 12),
        VideoTile('Ep 1', 'v1', 'u1', sortOrder: 1),
      ];
      expect(VideoTile.orderOldestFirst(byId).map((t) => t.title).toList(), ['Ep 1', 'Ep 12']);

      final undated = [
        VideoTile('PV 3', 'v3', 'u3'),
        VideoTile('PV 2', 'v2', 'u2'),
        VideoTile('PV 1', 'v1', 'u1'),
      ];
      expect(VideoTile.orderOldestFirst(undated).map((t) => t.title).toList(), ['PV 1', 'PV 2', 'PV 3']);
    });
  });

  // -------------------------------------------------------------------------
  // 3. InterestStackPictures & InterestStackCard
  // -------------------------------------------------------------------------
  group('Round 10 (3) — InterestStackPictures Mix-style tabs & uncropped cover', () {
    testWidgets('1-image stack renders 2 themed placeholder tabs & BoxFit.contain cover (dark & light)',
        (tester) async {
      for (final brightness in [Brightness.dark, Brightness.light]) {
        final theme = ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(
            seedColor: Colors.indigo,
            brightness: brightness,
          ),
        );
        final scheme = theme.colorScheme;
        await tester.pumpWidget(_localizedApp(
          const SizedBox(
            width: 130,
            height: 198,
            child: InterestStackPictures(
              images: ['https://cdn.myanimelist.net/images/anime/1/1.jpg'],
            ),
          ),
          appKey: ValueKey(brightness),
          theme: theme,
        ));
        await tester.pump();

        final tab1Finder = find.byKey(const ValueKey('interest-stack-tab-1'));
        final tab2Finder = find.byKey(const ValueKey('interest-stack-tab-2'));
        expect(tab1Finder, findsOneWidget);
        expect(tab2Finder, findsOneWidget);

        final tab1Box = tester.widget<DecoratedBox>(tab1Finder);
        final tab2Box = tester.widget<DecoratedBox>(tab2Finder);
        final dec1 = tab1Box.decoration as BoxDecoration;
        final dec2 = tab2Box.decoration as BoxDecoration;

        final isDark = brightness == Brightness.dark;
        expect(
          dec1.color,
          Color.alphaBlend(
            scheme.onSurface.withValues(alpha: isDark ? 0.24 : 0.18),
            scheme.surfaceContainerHighest,
          ),
        );
        expect(
          dec2.color,
          Color.alphaBlend(
            scheme.onSurface.withValues(alpha: isDark ? 0.13 : 0.09),
            scheme.surfaceContainerHigh,
          ),
        );
        expect(dec1.borderRadius, BorderRadius.circular(10));
        expect(dec2.borderRadius, BorderRadius.circular(10));
        expect(dec1.border, Border.all(color: scheme.surface, width: 1.5));
        expect(dec2.border, Border.all(color: scheme.surface, width: 1.5));

        final positioned = tester
            .widgetList<Positioned>(
              find.descendant(
                of: find.byType(InterestStackPictures),
                matching: find.byType(Positioned),
              ),
            )
            .toList();
        // depth=2, depth=1, front
        expect(positioned, hasLength(3));
        expect(positioned[0].left, 16.0);
        expect(positioned[0].right, 16.0);
        expect(positioned[0].top, 0.0);
        expect(positioned[1].left, 8.0);
        expect(positioned[1].right, 8.0);
        expect(positioned[1].top, 5.0);
        expect(positioned[2].top, 10.0);

        final frontImage = tester.widget<AppImage>(find.byType(AppImage));
        expect(frontImage.fit, BoxFit.contain);
        expect(frontImage.placeholderColor, scheme.surfaceContainerLow);
      }
    });

    testWidgets('multi-image stack keeps peeking artwork for 2-3 distinct URLs',
        (tester) async {
      await tester.pumpWidget(_localizedApp(
        const SizedBox(
          width: 130,
          height: 198,
          child: InterestStackPictures(
            images: [
              'https://cdn.example/3.jpg',
              'https://cdn.example/2.jpg',
              'https://cdn.example/1.jpg',
            ],
          ),
        ),
      ));
      await tester.pump();

      expect(find.byType(AppImage), findsNWidgets(3));
      expect(find.byKey(const ValueKey('interest-stack-tab-1')), findsNothing);
      expect(find.byKey(const ValueKey('interest-stack-tab-2')), findsNothing);
    });

    testWidgets('InterestStackCard uses 130x198 vertical and 150x224 horizontal slots',
        (tester) async {
      final stack = InterestStack(
        url: '/stacks/1',
        title: 'Best Fantasy',
        username: 'MyAnimeList',
        entries: 12,
        reStacks: 34,
        imageUrls: ['https://cdn.example/1.jpg'],
      );

      await tester.pumpWidget(_localizedApp(
        InterestStackCard(stack: stack, isHoriz: false),
      ));
      expect(
        tester.getSize(find.byType(InterestStackPictures)),
        const Size(130, 198),
      );

      await tester.pumpWidget(_localizedApp(
        SizedBox(
          height: 240,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [InterestStackCard(stack: stack, isHoriz: true)],
          ),
        ),
      ));
      expect(
        tester.getSize(find.byType(InterestStackPictures)),
        const Size(150, 224),
      );
    });
  });

  // -------------------------------------------------------------------------
  // 4. StudioScreen grid spacing/padding + AnimeCardBar alignment
  // -------------------------------------------------------------------------
  group('Round 10 (4) — StudioScreen grid & AnimeCardBar consistency', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      ListStatusCache.instance.resetForTest();
      StudioPages.reset();
    });

    testWidgets('StudioScreen grid uses comfortable listGridPadding & listGridGaps',
        (tester) async {
      final html = File('test/units/studio-page/fixtures/kyoto_animation.html')
          .readAsStringSync();
      final page = parseStudioPage((html, 2))!;
      StudioPages.source = (_) async => page;

      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.6;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: const [S.delegate],
        supportedLocales: S.delegate.supportedLocales,
        home: const StudioScreen(id: 2, name: 'Kyoto Animation'),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      final expectedPadding = listGridPadding(DisplaySubType.comfortable);
      final expectedGaps = listGridGaps(DisplaySubType.comfortable);

      final gridFinder = find.byType(SliverGrid);
      expect(gridFinder, findsOneWidget);
      final sliverGrid = tester.widget<SliverGrid>(gridFinder);
      final delegate =
          sliverGrid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
      expect(delegate.crossAxisSpacing, expectedGaps.column);
      expect(delegate.mainAxisSpacing, expectedGaps.row);

      final paddingFinder = find.ancestor(
        of: gridFinder,
        matching: find.byType(SliverPadding),
      );
      expect(paddingFinder, findsOneWidget);
      final sliverPadding = tester.widget<SliverPadding>(paddingFinder);
      expect(sliverPadding.padding, expectedPadding);

      // Scroll down slightly so cards build and verify AnimeGridCard.horizPadding == 0
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -400));
      await tester.pump();
      final cards = tester.widgetList<AnimeGridCard>(find.byType(AnimeGridCard));
      expect(cards, isNotEmpty);
      for (final card in cards) {
        expect(card.horizPadding, 0);
      }
    });

    testWidgets('AnimeCardBar matches GridCardBar font, star icon, and chip padding',
        (tester) async {
      final node = Anime(
        id: 42,
        title: 'Frieren',
        imageUrl: '',
        score: 9.29,
        members: 900000,
      );
      await tester.pumpWidget(_localizedApp(
        AnimeCardBar(
          node: node,
          smallWidth: 120,
          nsv: NodeStatusValue.fromString('completed'),
          onTap: () {},
        ),
      ));

      final scoreText = tester.widget<Text>(find.text('9.29'));
      expect(scoreText.style?.fontSize, 11.5);

      final starIcon = tester.widget<Icon>(find.byIcon(Icons.star_rounded));
      expect(starIcon.size, 14.0);

      final paddings = tester
          .widgetList<Padding>(
            find.descendant(
              of: find.byType(AnimeCardBar),
              matching: find.byType(Padding),
            ),
          )
          .toList();
      expect(
        paddings.any((p) => p.padding == const EdgeInsetsDirectional.only(start: 8, end: 4)),
        isTrue,
      );
      expect(
        paddings.any((p) => p.padding == const EdgeInsets.symmetric(horizontal: 5)),
        isTrue,
      );
    });
  });

  // -------------------------------------------------------------------------
  // 5. MinimalVideoOverlay bottom preview alignment & ended state
  // -------------------------------------------------------------------------
  group('Round 10 (5) — MinimalVideoOverlay seekbar alignment & ended state', () {
    testWidgets(
        'preview seekbar uses Visibility(maintainSize: true) with exact alignment to interactive bar',
        (tester) async {
      final controller = _FakeYoutubeController(
        initialValue: const YoutubePlayerValue(
          playerState: PlayerState.playing,
          metaData: YoutubeMetaData(
            videoId: 'abc123XYZ99',
            duration: Duration(seconds: 120),
          ),
        ),
        initialTime: 30,
      );
      addTearDown(controller.close);

      await tester.pumpWidget(_localizedApp(
        SizedBox(
          width: 400,
          child: MinimalVideoOverlay(
            player: const ColoredBox(color: Colors.black),
            controller: controller,
            onOpenExternally: () {},
            onClose: () {},
          ),
        ),
      ));
      await tester.pump();

      // Measure interactive seekbar rect while controls are visible.
      final interactiveBarRect = tester.getRect(find.byType(MinimalSeekBar));

      // Double-tap on the right half to trigger the non-interactive bottom preview bar.
      final overlayRect = tester.getRect(find.byType(MinimalVideoOverlay));
      final rightPoint = Offset(overlayRect.left + overlayRect.width * 0.78, overlayRect.center.dy);
      await tester.tapAt(rightPoint);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tapAt(rightPoint);
      await tester.pump();

      // Now both the faded interactive seekbar and the preview seekbar are in tree;
      // the second MinimalSeekBar is the preview bar.
      final seekBars = find.byType(MinimalSeekBar);
      expect(seekBars, findsNWidgets(2));
      final previewBarRect = tester.getRect(seekBars.last);
      expect(previewBarRect.left, closeTo(interactiveBarRect.left, 0.01));
      expect(previewBarRect.right, closeTo(interactiveBarRect.right, 0.01));
      expect(previewBarRect.width, closeTo(interactiveBarRect.width, 0.01));

      // Verify Visibility(maintainSize: true, visible: false) wraps the hidden fullscreen button.
      final visibilities = tester
          .widgetList<Visibility>(find.byType(Visibility))
          .where((v) => !v.visible && v.maintainSize && v.maintainAnimation && v.maintainState)
          .toList();
      expect(visibilities, isNotEmpty);

      // Flush timers before tearDown.
      await tester.pump(const Duration(seconds: 4));
    });

    testWidgets('ended state shows Icons.replay_rounded, disables ±10 double-tap, and replays from 0',
        (tester) async {
      final controller = _FakeYoutubeController(
        initialValue: const YoutubePlayerValue(
          playerState: PlayerState.playing,
          metaData: YoutubeMetaData(
            videoId: 'abc123XYZ99',
            duration: Duration(seconds: 90),
          ),
        ),
        initialTime: 40,
      );
      addTearDown(controller.close);

      await tester.pumpWidget(_localizedApp(
        SizedBox(
          width: 400,
          child: MinimalVideoOverlay(
            player: const ColoredBox(color: Colors.black),
            controller: controller,
            onOpenExternally: () {},
            onClose: () {},
          ),
        ),
      ));
      await tester.pump();

      // Transition to ended state.
      controller.emitValue(const YoutubePlayerValue(
        playerState: PlayerState.ended,
        metaData: YoutubeMetaData(
          videoId: 'abc123XYZ99',
          duration: Duration(seconds: 90),
        ),
      ));
      await tester.pump();
      await tester.pump();

      expect(find.byIcon(Icons.replay_rounded), findsOneWidget);
      expect(find.byType(AnimatedIcon), findsNothing);

      // Attempt double-tap on right side while ended: must NOT seek or show ±10.
      final overlayRect = tester.getRect(find.byType(MinimalVideoOverlay));
      final rightPoint = Offset(overlayRect.left + overlayRect.width * 0.8, overlayRect.center.dy);
      await tester.tapAt(rightPoint);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tapAt(rightPoint);
      await tester.pump();

      expect(controller.seekCalls, isEmpty);
      expect(find.textContaining('10'), findsNothing);

      // Ensure controls are visible and tap the Replay button.
      if (find.byIcon(Icons.replay_rounded).evaluate().isEmpty) {
        await tester.tapAt(overlayRect.center);
        await tester.pump();
      }
      await tester.tap(find.byIcon(Icons.replay_rounded));
      await tester.pump();

      expect(controller.seekCalls, contains(0.0));
      expect(controller.playCalls, 1);

      await tester.pump(const Duration(seconds: 4));
    });
  });

  // -------------------------------------------------------------------------
  // 6. BbcodeWidget.applyTransform
  // -------------------------------------------------------------------------
  group('Round 10 (6) — BbcodeWidget.applyTransform formatting fixes', () {
    const bb = BbcodeWidget(body: '');

    test('preserves bare newlines as <br /> without duplicating after block tags', () {
      expect(bb.applyTransform('Line 1\nLine 2'), 'Line 1<br />Line 2');
      final blockOut = bb.applyTransform('[center]Hello[/center]\nWorld');
      expect(blockOut, contains('<div style="text-align: center;">Hello</div>World'));
      final codeOut = bb.applyTransform('[code]a\nb[/code]');
      expect(codeOut, '<pre><code>a\nb</code></pre>');
    });

    test('supports [size=200] and clamps to 50%..200%', () {
      expect(
        bb.applyTransform('[size=200]Big[/size]'),
        '<span style="font-size: 200%;">Big</span>',
      );
      expect(
        bb.applyTransform('[size=350]Huge[/size]'),
        '<span style="font-size: 200%;">Huge</span>',
      );
      expect(
        bb.applyTransform('[size=20]Tiny[/size]'),
        '<span style="font-size: 50%;">Tiny</span>',
      );
    });

    test('supports [img align=left|right]', () {
      expect(
        bb.applyTransform('[img align=left]https://cdn.example/a.png[/img]'),
        '<img src="https://cdn.example/a.png" align="left" />',
      );
      expect(
        bb.applyTransform('[img align=right]https://cdn.example/b.png[/img]'),
        '<img src="https://cdn.example/b.png" align="right" />',
      );
    });

    test('renders plain [quote], linked [url][img], and [yt]', () {
      expect(
        bb.applyTransform('[quote]Framed box[/quote]'),
        '<blockquote>Framed box</blockquote>',
      );
      expect(
        bb.applyTransform('[url=https://myanimelist.net/anime/1][img]https://cdn.example/c.png[/img][/url]'),
        '<a href="https://myanimelist.net/anime/1"><img src="https://cdn.example/c.png" /></a>',
      );
      expect(
        bb.applyTransform('[yt]dQw4w9WgXcQ[/yt]'),
        contains('https://www.youtube.com/embed/dQw4w9WgXcQ'),
      );
    });
  });

  // -------------------------------------------------------------------------
  // 7 (Item 7). ClubHtmlWebView & MalHtmlBody
  // -------------------------------------------------------------------------
  group('Round 10 (Item 7) — ClubHtmlWebView & MalHtmlBody', () {
    test('ClubHtmlWebView.buildHtmlDocument injects theme CSS, spoiler JS, and ResizeObserver', () {
      final scheme = ColorScheme.fromSeed(
        seedColor: Colors.teal,
        brightness: Brightness.dark,
      );
      final doc = ClubHtmlWebView.buildHtmlDocument(
        html: '<div class="spoiler"><input class="show_button" value="Show info">'
            '<span class="spoiler_content" style="display:none">Secret</span></div>',
        scheme: scheme,
      );
      expect(doc, contains(ClubHtmlWebView.cssHex(scheme.surface)));
      expect(doc, contains(ClubHtmlWebView.cssHex(scheme.onSurface)));
      expect(doc, contains(ClubHtmlWebView.cssHex(scheme.primary)));
      expect(doc, contains('ResizeObserver'));
      expect(doc, contains('ClubBridge'));
      expect(doc, contains('wireSpoilers'));
      expect(doc, contains('scaleWideCollages'));
    });

    test('ClubHtmlWebView.resolveUrl & youtubeWatchUrl handle relative and YouTube URLs', () {
      expect(
        ClubHtmlWebView.resolveUrl('/anime/52991'),
        'https://myanimelist.net/anime/52991',
      );
      expect(
        ClubHtmlWebView.youtubeWatchUrl('https://youtu.be/dQw4w9WgXcQ'),
        'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
      );
      expect(
        ClubHtmlWebView.youtubeWatchUrl('https://www.youtube.com/embed/dQw4w9WgXcQ'),
        'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
      );
      expect(
        ClubHtmlWebView.youtubeWatchUrl('https://myanimelist.net/anime/1'),
        isNull,
      );
    });

    testWidgets('ClubHtmlWebView safely falls back to MalHtmlBody when WebViewPlatform is null',
        (tester) async {
      await tester.pumpWidget(_localizedApp(
        const ClubHtmlWebView(html: '<p>Welcome to the club</p>'),
      ));
      await tester.pump();
      expect(find.byType(MalHtmlBody), findsOneWidget);
      expect(find.textContaining('Welcome to the club', findRichText: true), findsOneWidget);
    });

    test('MalHtmlBody.clampFontSizes clamps 50%..200% instead of stripping', () {
      expect(
        MalHtmlBody.clampFontSizes('<span style="font-size: 300%;">Big</span>'),
        '<span style="font-size: 200%;">Big</span>',
      );
      expect(
        MalHtmlBody.clampFontSizes('<span style="font-size: 25%">Small</span>'),
        '<span style="font-size: 50%">Small</span>',
      );
      expect(
        MalHtmlBody.clampFontSizes('<span style="font-size: 150%;">Mid</span>'),
        '<span style="font-size: 150%;">Mid</span>',
      );
    });

    testWidgets('MalHtmlBody renders interactive <div class="spoiler"> and linked inline images',
        (tester) async {
      final openedLinks = <String>[];
      final prevHandler = WebLauncher.internalLinkHandler;
      WebLauncher.internalLinkHandler = (context, link) async {
        openedLinks.add(link.uri.toString());
        return true;
      };
      addTearDown(() => WebLauncher.internalLinkHandler = prevHandler);

      const html = '''
<a href="https://myanimelist.net/anime/52991"><img src="https://cdn.example/banner.png" width="80" height="40" /></a>
<div class="spoiler">
  <input type="button" class="button show_button" value="Show rules">
  <span class="spoiler_content" style="display:none">
    <input type="button" class="button hide_button" value="Hide rules">
    Be kind to everyone
  </span>
</div>
''';
      await tester.pumpWidget(_localizedApp(const MalHtmlBody(html)));
      await tester.pump();

      // Inline image uses AppImage inside HtmlWidget; tapping linked image opens link.
      final imgFinder = find.byType(AppImage);
      expect(imgFinder, findsOneWidget);
      expect(find.byType(HtmlWidget), findsOneWidget);
      await tester.tap(imgFinder);
      await tester.pump();
      expect(openedLinks, ['https://myanimelist.net/anime/52991']);

      // Spoiler starts collapsed, reveals content on tap, hides again on second tap.
      expect(find.textContaining('Be kind to everyone', findRichText: true), findsNothing);
      expect(find.text('rules'), findsOneWidget);

      await tester.tap(find.text('rules'));
      await tester.pump();
      expect(find.textContaining('Be kind to everyone', findRichText: true), findsOneWidget);

      await tester.tap(find.textContaining('rules'));
      await tester.pump();
      expect(find.textContaining('Be kind to everyone', findRichText: true), findsNothing);
    });
  });

  // -------------------------------------------------------------------------
  // 8 (Verification item 7). ContentEditWidget Delete placement & bottom hint
  // -------------------------------------------------------------------------
  group('Round 10 (7) — ContentEditWidget Delete button & bottom gesture hint', () {
    Future<void> pumpEdit(
      WidgetTester tester, {
      required String category,
      required EditableContent content,
    }) async {
      await tester.pumpWidget(_localizedApp(
        SingleChildScrollView(
          child: ContentEditWidget(
            id: 52991,
            category: category,
            service: _FakeEditService(content),
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('anime bar layout places Delete next to Status; stepper places Delete next to Episodes',
        (tester) async {
      final animeContent = EditableContent(
        id: 52991,
        isAnime: true,
        numEpisodes: 28,
        entry: const ListEntry(status: 'watching', progress: 5, score: 9),
      );
      await pumpEdit(tester, category: 'anime', content: animeContent);

      // Bar layout: Delete button sits horizontally next to Status button.
      final statusRectBar = tester.getRect(find.byType(StatusButton));
      final deleteRectBar = tester.getRect(find.byKey(const ValueKey('edit-delete')));
      expect(deleteRectBar.left, greaterThan(statusRectBar.right));
      expect((deleteRectBar.center.dy - statusRectBar.center.dy).abs(), lessThan(4.0));

      // Switch to stepper mode using the layout toggle button.
      await tester.tap(find.byKey(const ValueKey('edit-episode-layout-toggle')));
      await tester.pumpAndSettle();

      final progressRect = tester.getRect(find.byKey(const ValueKey('edit-progress')));
      final deleteRectStepper = tester.getRect(find.byKey(const ValueKey('edit-delete')));
      expect(deleteRectStepper.left, greaterThan(progressRect.right));
      expect((deleteRectStepper.center.dy - progressRect.center.dy).abs(), lessThan(4.0));

      // Switch back to bar mode so static `_episodeBar` stays in default state.
      await tester.tap(find.byKey(const ValueKey('edit-episode-layout-toggle')));
      await tester.pumpAndSettle();
    });

    testWidgets('manga layout places Delete next to Status and hint switches on expand/collapse',
        (tester) async {
      final mangaContent = EditableContent(
        id: 126287,
        isAnime: false,
        numChapters: 130,
        numVolumes: 13,
        entry: const ListEntry(status: 'reading', progress: 10, volumes: 1, score: 9),
      );
      await pumpEdit(tester, category: 'manga', content: mangaContent);

      final statusRect = tester.getRect(find.byType(StatusButton));
      final deleteRect = tester.getRect(find.byKey(const ValueKey('edit-delete')));
      expect(deleteRect.left, greaterThan(statusRect.right));
      expect((deleteRect.center.dy - statusRect.center.dy).abs(), lessThan(4.0));

      // Collapsed bottom gesture hint.
      final hintFinder = find.byKey(const ValueKey('edit-swipe-hint'));
      expect(hintFinder, findsOneWidget);
      expect(
        tester.widget<Text>(hintFinder).data,
        'Swipe up for more options',
      );

      // Expand via the top handle button.
      await tester.tap(find.byKey(const ValueKey('edit-handle')));
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(hintFinder).data,
        'Swipe down to collapse',
      );

      // Collapse again.
      await tester.tap(find.byKey(const ValueKey('edit-handle')));
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(hintFinder).data,
        'Swipe up for more options',
      );
    });
  });
}
