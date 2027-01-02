import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/data/db/app_database.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/music/player/music_now_playing_screen.dart';
import 'package:mywatchlist/screens/music/player/music_video.dart';
import 'package:mywatchlist/services/api/meta/meta_api.dart';
import 'package:mywatchlist/services/music/music_library.dart';
import 'package:mywatchlist/services/music/music_models.dart';
import 'package:mywatchlist/services/music/music_playback.dart';
import 'package:mywatchlist/services/music/music_service.dart';
import 'package:mywatchlist/services/theme_music/theme_player.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/common/theme_music/floating_theme_player.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../music-foundation/music_fakes.dart';

/// A video that plays nothing: counts how many were made and what they were asked.
class FakeVideo extends MusicVideo {
  FakeVideo(this.url) {
    made.add(this);
  }

  static final List<FakeVideo> made = [];

  final String url;
  final ValueNotifier<Duration> at = ValueNotifier(Duration.zero);
  Duration? startedFrom;
  bool _playing = false;
  bool disposed = false;

  @override
  ValueListenable<Duration> get position => at;
  @override
  Duration? get duration => const Duration(minutes: 1, seconds: 30);
  @override
  bool get playing => _playing;
  @override
  bool get loading => false;
  @override
  bool get failed => false;
  @override
  double get aspectRatio => 16 / 9;

  @override
  Future<void> start(Duration from) async {
    startedFrom = from;
    at.value = from;
    _playing = true;
    notifyListeners();
  }

  @override
  Future<void> toggle() async {
    _playing = !_playing;
    notifyListeners();
  }

  @override
  Future<void> pause() async {
    _playing = false;
    notifyListeners();
  }

  @override
  Future<void> seek(Duration to) async => at.value = to;

  @override
  Widget view(BuildContext context) => const ColoredBox(key: Key('fake-video'), color: Colors.black);

  @override
  void dispose() {
    disposed = true;
    super.dispose();
  }
}

/// A song queued by an anime page: no music track.
ThemeTrack pageTrack() => const ThemeTrack(
      theme: MetaTheme(
        slug: 'OP2',
        type: 'OP',
        sequence: 2,
        title: 'Page song',
        artists: ['Page artist'],
        versions: [MetaThemeVersion(version: 1, video: 'page.webm')],
      ),
      animeId: 77,
      animeTitle: 'Page anime',
    );

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await S.load(const Locale('en'));
  });

  late AppDatabase db;
  late FakeMusicAudio audio;
  late List<MusicTrack> tracks;

  setUp(() async {
    db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
    audio = FakeMusicAudio();
    ThemePlayer.instance = ThemePlayer(backend: () => audio);
    MusicLibrary.instance = MusicLibrary(db: db);
    final api = FixtureAnimeThemes(noImages: true);
    MusicService.instance = MusicService(client: api.client, cache: QueryCache(database: db));
    MusicPlayback.instance = MusicPlayback(
      player: ThemePlayer.instance,
      library: MusicLibrary.instance,
      service: MusicService.instance,
    );
    await MusicLibrary.instance.ensureLoaded();
    tracks = MusicTrack.ofAnime(jsonDecode(fixtureNoImages('animeBySlug'))['data']['anime']);
    FakeVideo.made.clear();
    MusicNowPlayingScreen.createVideo = FakeVideo.new;
    Preferences.reset();
  });
  tearDown(() => db.close());

  ThemePlayer player() => ThemePlayer.instance;

  Future<void> frames(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> pumpScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: MusicNowPlayingScreen()));
    await frames(tester);
  }

  Future<void> play(WidgetTester tester, {int index = 0}) async {
    await tester.runAsync(() => MusicPlayback.instance.play(tracks, index: index));
    await tester.pump();
  }

  Future<void> showQueue(WidgetTester tester) async {
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -700));
    await frames(tester);
  }

  testWidgets('shows the song playing, its artist, anime and tag', (tester) async {
    await play(tester);
    await pumpScreen(tester);
    final song = tracks.first;
    expect(find.text(song.title), findsOneWidget);
    expect(find.text(song.anime.title), findsOneWidget);
    expect(find.text(song.theme.slug), findsOneWidget);
    for (final p in song.performers) {
      expect(find.textContaining(p.name), findsWidgets);
    }
  });

  testWidgets('play/pause, next, previous, shuffle and repeat drive the player', (tester) async {
    await play(tester);
    await pumpScreen(tester);
    expect(player().playing, isTrue);

    await tester.tap(find.byTooltip(S.current.Ath_Pause));
    await frames(tester);
    expect(player().playing, isFalse);
    await tester.tap(find.byTooltip(S.current.Ath_Play));
    await frames(tester);
    expect(player().playing, isTrue);

    await tester.tap(find.byTooltip(S.current.Next));
    await frames(tester);
    expect(player().current?.id, tracks[1].toThemeTrack().id);
    expect(find.text(tracks[1].title), findsWidgets);

    await tester.tap(find.byTooltip(S.current.Previous));
    await frames(tester);
    expect(audio.calls, contains('previous'));
    expect(player().current?.id, tracks[0].toThemeTrack().id);

    await tester.tap(find.byTooltip(S.current.Ath_Shuffle));
    await frames(tester);
    expect(player().shuffle, isTrue);

    await tester.tap(find.byTooltip(S.current.Ath_Repeat_Off));
    await frames(tester);
    expect(player().repeat, ThemeRepeat.all);
    await tester.tap(find.byTooltip(S.current.Ath_Repeat_All));
    await frames(tester);
    expect(player().repeat, ThemeRepeat.one);
    expect(find.byIcon(Icons.repeat_one_rounded), findsOneWidget);
  });

  testWidgets('the queue lists the next songs, with an anime page song', (tester) async {
    await play(tester);
    await tester.runAsync(() => player().addToQueue([pageTrack()]));
    await pumpScreen(tester);
    await showQueue(tester);
    expect(find.text(S.current.Mn_Up_Next), findsOneWidget);
    expect(find.text(tracks[1].title), findsOneWidget);
    expect(find.text(tracks[2].title), findsOneWidget);
    expect(find.text('Page song'), findsOneWidget);
    expect(find.text('Page artist'), findsOneWidget);
  });

  testWidgets('a tap in the queue plays that song', (tester) async {
    await play(tester);
    await pumpScreen(tester);
    await showQueue(tester);
    await tester.tap(find.text(tracks[2].title));
    await frames(tester);
    expect(player().current?.id, tracks[2].toThemeTrack().id);
    // The play is written to the history (SQLite): let it land.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a swipe takes a song out of the queue', (tester) async {
    await play(tester);
    await pumpScreen(tester);
    await showQueue(tester);
    await tester.drag(find.text(tracks[1].title), const Offset(-500, 0));
    await frames(tester);
    expect(player().queue.map((t) => t.id), isNot(contains(tracks[1].toThemeTrack().id)));
    expect(audio.calls, contains('remove @1'));
    expect(find.text(tracks[1].title), findsNothing);
  });

  testWidgets('the menu of a queued song takes it out', (tester) async {
    await play(tester);
    await tester.runAsync(() => player().addToQueue([pageTrack()]));
    await pumpScreen(tester);
    await showQueue(tester);
    await tester.longPress(find.text('Page song'));
    await frames(tester);
    await tester.tap(find.text(S.current.Mn_Remove_Queue));
    await frames(tester);
    expect(player().queue.map((t) => t.id), isNot(contains(pageTrack().id)));
  });

  testWidgets('the handle drags a song to another place', (tester) async {
    await play(tester);
    await pumpScreen(tester);
    await showQueue(tester);
    final handles = find.byIcon(Icons.drag_handle_rounded);
    expect(handles, findsNWidgets(2));
    final from = tester.getCenter(handles.last);
    final gesture = await tester.startGesture(from);
    await tester.pump(const Duration(milliseconds: 50));
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(0, -15));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await frames(tester);
    expect(player().queue.map((t) => t.id).toList(),
        [tracks[0], tracks[2], tracks[1]].map((t) => t.toThemeTrack().id).toList());
    expect(audio.calls, contains('move 2>1'));
  });

  testWidgets('the video loads only when asked, the sound pauses and comes back', (tester) async {
    await play(tester);
    await pumpScreen(tester);
    await tester.runAsync(() => player().seek(const Duration(seconds: 10)));
    await tester.pump();
    expect(FakeVideo.made, isEmpty, reason: 'sound first');
    expect(find.byKey(const Key('fake-video')), findsNothing);

    await tester.tap(find.text(S.current.Mn_Show_Video));
    await frames(tester);
    expect(FakeVideo.made, hasLength(1));
    final video = FakeVideo.made.single;
    expect(video.url, tracks.first.theme.main.video);
    expect(video.startedFrom, const Duration(seconds: 10));
    expect(player().playing, isFalse, reason: 'never both at once');
    expect(find.byKey(const Key('fake-video')), findsOneWidget);

    // The play button drives the video while it shows.
    await tester.tap(find.byTooltip(S.current.Ath_Pause));
    await frames(tester);
    expect(video.playing, isFalse);
    expect(player().playing, isFalse);
    await tester.tap(find.byTooltip(S.current.Ath_Play));
    await frames(tester);
    expect(video.playing, isTrue);

    video.at.value = const Duration(seconds: 42);
    audio.calls.clear();
    await tester.tap(find.text(S.current.Mn_Hide_Video));
    await frames(tester);
    expect(video.disposed, isTrue);
    expect(find.byKey(const Key('fake-video')), findsNothing);
    expect(audio.calls, containsAllInOrder(['seek 42', 'play']));
    expect(player().playing, isTrue);
  });

  testWidgets('like toggles the song in the liked songs', (tester) async {
    await play(tester);
    await pumpScreen(tester);
    await tester.tap(find.byTooltip(S.current.Music_Like));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await frames(tester);
    expect(MusicLibrary.instance.isLiked(tracks.first.key), isTrue);
    expect(find.byTooltip(S.current.Music_Unlike), findsOneWidget);
    await tester.tap(find.byTooltip(S.current.Music_Unlike));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await frames(tester);
    expect(MusicLibrary.instance.isLiked(tracks.first.key), isFalse);
  });

  testWidgets('a song from an anime page shows what its ThemeTrack knows', (tester) async {
    await tester.runAsync(() => player().playFrom([pageTrack()], 0));
    await pumpScreen(tester);
    expect(find.text('Page song'), findsOneWidget);
    expect(find.text('Page artist'), findsOneWidget);
    expect(find.text('Page anime'), findsOneWidget);
    expect(find.byTooltip(S.current.Music_Like), findsNothing, reason: 'not a music track');
    expect(find.text(S.current.Mn_Show_Video), findsOneWidget);
  });

  testWidgets('radio shows its badge', (tester) async {
    await tester.runAsync(() => MusicPlayback.instance.playRadio());
    await pumpScreen(tester);
    expect(find.text(S.current.Mn_Radio), findsOneWidget);
  });

  testWidgets('nothing plays: an empty state leading to the music', (tester) async {
    await pumpScreen(tester);
    expect(find.text(S.current.Mn_Nothing_Playing), findsOneWidget);
    expect(find.text(S.current.Mn_Browse_Music), findsOneWidget);
  });

  testWidgets('the floating player opens the full player, which hides it meanwhile', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(
      navigatorKey: navigator,
      builder: (context, child) => Stack(children: [
        child!,
        FloatingThemePlayer(navigator: () => navigator.currentState),
      ]),
      home: const Scaffold(body: SizedBox.expand()),
    ));
    await play(tester);
    await frames(tester);
    await tester.tap(find.bySemanticsLabel(S.current.Ath_More));
    await frames(tester);
    await tester.tap(find.bySemanticsLabel(S.current.Mn_Open_Player));
    await frames(tester);
    expect(find.byType(MusicNowPlayingScreen), findsOneWidget);
    expect(player().videoOpen.value, isTrue, reason: 'the floating player steps aside');

    await tester.tap(find.byTooltip(S.current.Close));
    await frames(tester);
    expect(find.byType(MusicNowPlayingScreen), findsNothing);
    expect(player().videoOpen.value, isFalse);
    expect(player().current, isNotNull, reason: 'closing the full player keeps the music');
  });
}
