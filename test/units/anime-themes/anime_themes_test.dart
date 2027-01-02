import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/MAL/detail/detail_data.dart';
import 'package:mywatchlist/screens/MAL/detail/sections/media_section.dart';
import 'package:mywatchlist/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/services/api/meta/meta_api.dart';
import 'package:mywatchlist/services/theme_music/theme_player.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/MAL/content/videowidget.dart';
import 'package:mywatchlist/widgets/common/theme_music/floating_theme_player.dart';
import 'package:mywatchlist/widgets/common/theme_music/theme_cards.dart';

import '../../helpers/no_network.dart';

class FakeAudio implements ThemeAudioBackend {
  final List<String> calls = [];
  final index = StreamController<int?>.broadcast();
  final playingC = StreamController<bool>.broadcast();
  final loadingC = StreamController<bool>.broadcast();
  final completed = StreamController<bool>.broadcast();
  final positions = StreamController<Duration>.broadcast();
  final durations = StreamController<Duration?>.broadcast();
  int length = 0;
  int at = 0;
  bool fail = false;

  @override
  Future<void> setQueue(List<ThemeTrack> tracks, int i) async {
    calls.add('queue ${tracks.map((t) => t.id).join(',')} @$i');
    if (fail) throw Exception('404');
    length = tracks.length;
    at = i;
  }

  @override
  Future<void> play() async => calls.add('play');
  @override
  Future<void> insert(int index, List<ThemeTrack> tracks) async =>
      calls.add('insert @$index ${tracks.map((t) => t.id).join(',')}');
  @override
  Future<void> removeAt(int index) async => calls.add('remove @$index');
  @override
  Future<void> move(int from, int to) async => calls.add('move $from>$to');
  @override
  Future<void> pause() async => calls.add('pause');
  @override
  Future<void> seek(Duration position, {int? index}) async {
    if (index != null) at = index;
    calls.add('seek ${position.inSeconds}${index == null ? '' : ' @$index'}');
  }

  @override
  Future<void> next() async {
    calls.add('next');
    at++;
    index.add(at);
  }

  @override
  Future<void> previous() async {
    calls.add('previous');
    at--;
    index.add(at);
  }

  @override
  Future<void> setShuffle(bool enabled) async => calls.add('shuffle $enabled');
  @override
  Future<void> setRepeat(ThemeRepeat repeat) async => calls.add('repeat ${repeat.name}');
  @override
  Future<void> stop() async => calls.add('stop');
  @override
  Future<void> dispose() async {}
  @override
  Stream<int?> get indexStream => index.stream;
  @override
  Stream<bool> get playingStream => playingC.stream;
  @override
  Stream<bool> get loadingStream => loadingC.stream;
  @override
  Stream<bool> get completedStream => completed.stream;
  @override
  Stream<Duration> get positionStream => positions.stream;
  @override
  Stream<Duration?> get durationStream => durations.stream;
  @override
  bool get hasNext => at + 1 < length;
  @override
  bool get hasPrevious => at > 0;
}

MetaTheme theme(String slug, {bool spoiler = false, String? cover}) => MetaTheme(
      slug: slug,
      type: slug.substring(0, 2),
      title: 'Song $slug',
      artists: const ['YOASOBI'],
      cover: cover,
      versions: [
        MetaThemeVersion(
            version: 1, video: '$slug.webm', audio: '$slug.ogg', episodes: '1-12', spoiler: spoiler),
      ],
    );

ThemeTrack track(String slug, {int anime = 1, bool spoiler = false}) => ThemeTrack(
      theme: theme(slug, spoiler: spoiler),
      animeId: anime,
      animeTitle: 'Anime $anime',
      animeCover: 'cover$anime.jpg',
    );

/// The disc spins while the music plays: wait for the moves (260 ms), not for a stillness.
Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  late FakeAudio audio;

  setUpAll(() async {
    forbidNetwork();
    await S.load(const Locale('en'));
  });
  setUp(() {
    audio = FakeAudio();
    ThemePlayer.instance = ThemePlayer(backend: () => audio);
    Preferences.reset();
  });
  tearDown(() {
    MetaApi.clearCache();
    MetaApi.client = http.Client.new;
  });

  group('API answer', () {
    test('reads themes with their cover and skips the broken ones', () {
      final list = MetaTheme.listFromJson({
        'themes': [
          {
            'slug': 'OP1', 'type': 'OP', 'title': 'Yuusha', 'artists': ['YOASOBI'],
            'cover': 'https://cdn-images.dzcdn.net/x.jpg',
            'versions': [
              {'version': 1, 'episodes': '1-16', 'video': 'v.webm', 'audio': 'a.ogg'},
            ],
          },
          {'slug': 'ED1', 'type': 'ED', 'versions': []},
          'junk',
        ],
      });
      expect(list.single.cover, 'https://cdn-images.dzcdn.net/x.jpg');
      expect(list.single.main.listenUrl, 'a.ogg');
      expect(const MetaThemeVersion(version: 1, video: 'v.webm').listenUrl, 'v.webm');
    });

    test('merges episode ranges across all versions of a song', () {
      final multi = const MetaTheme(
        slug: 'OP1',
        type: 'OP',
        versions: [
          MetaThemeVersion(version: 1, episodes: '1-7', video: 'v1.webm'),
          MetaThemeVersion(version: 2, episodes: '8', video: 'v2.webm'),
          MetaThemeVersion(version: 3, episodes: '9-', video: 'v3.webm'),
        ],
      );
      expect(multi.episodes, '1-');
      expect(MetaTheme.mergeEpisodeRanges(['1-6', '7-12']), '1-12');
      expect(MetaTheme.mergeEpisodeRanges(['1-3', '5', '6-10']), '1-3, 5-10');
      expect(MetaTheme.mergeEpisodeRanges(['1', '12']), '1, 12');
    });

    test('asks /themes once; a failure is not kept', () async {
      var calls = 0;
      MetaApi.client = () => MockClient((r) async {
            calls++;
            expect(r.url.path, '/themes/mal/52991');
            if (calls == 1) return http.Response('', 500);
            return http.Response.bytes(utf8.encode(jsonEncode({'themes': []})), 200);
          });
      expect(await MetaApi.malThemes(52991), isNull);
      expect(await MetaApi.malThemes(52991), isEmpty);
      expect(await MetaApi.malThemes(52991), isEmpty);
      expect(calls, 2);
    });

    test('a track falls back to the anime cover and title', () {
      final t = ThemeTrack(
          theme: const MetaTheme(slug: 'OP1', type: 'OP', versions: [MetaThemeVersion(version: 1, video: 'v')]),
          animeId: 3,
          animeTitle: 'Frieren',
          animeCover: 'c.jpg');
      expect(t.cover, 'c.jpg');
      expect(t.title, 'OP1');
      expect(t.subtitle, 'Frieren');
    });
  });

  group('player', () {
    final anime1 = [track('OP1'), track('OP2'), track('ED1')];

    test('a song plays its anime playlist from it; the same song pauses and resumes', () async {
      final p = ThemePlayer.instance;
      await p.playFrom(anime1, 1);
      expect(audio.calls, ['queue 1/OP1,1/OP2,1/ED1 @1', 'shuffle false', 'repeat off', 'play']);
      expect(p.current?.id, '1/OP2');
      expect(p.playing, isTrue);
      await p.playFrom(anime1, 1);
      expect(p.playing, isFalse);
      expect(audio.calls.last, 'pause');
      await p.playFrom(anime1, 1);
      expect(audio.calls.last, 'play');
    });

    test('another song of the same anime seeks in the playlist; another anime replaces it',
        () async {
      final p = ThemePlayer.instance;
      await p.playFrom(anime1, 0);
      await p.playFrom(anime1, 2);
      expect(audio.calls.sublist(audio.calls.length - 2), ['seek 0 @2', 'play']);
      await p.playFrom([track('OP1', anime: 2)], 0);
      expect(p.queue.single.id, '2/OP1');
      expect(audio.calls.where((c) => c.startsWith('queue')), hasLength(2));
    });

    test('the engine moving on updates the current song; the end goes back to the first, paused',
        () async {
      final p = ThemePlayer.instance;
      await p.playFrom(anime1, 0);
      audio.index.add(1);
      await pumpEventQueue();
      expect(p.current?.id, '1/OP2');
      audio.completed.add(true);
      await pumpEventQueue();
      expect(p.playing, isFalse);
      expect(audio.calls.sublist(audio.calls.length - 2), ['pause', 'seek 0 @0']);
    });

    test('previous restarts the song after 3 s, else goes back', () async {
      final p = ThemePlayer.instance;
      await p.playFrom(anime1, 1);
      audio.positions.add(const Duration(seconds: 20));
      await pumpEventQueue();
      await p.previous();
      expect(audio.calls.last, 'seek 0');
      await p.previous();
      expect(audio.calls.last, 'previous');
      await pumpEventQueue();
      expect(p.current?.id, '1/OP1');
    });

    test('shuffle and repeat (off, playlist, song)', () async {
      final p = ThemePlayer.instance;
      await p.playFrom(anime1, 0);
      final order = [for (final t in p.queue) t.id];
      await p.toggleShuffle();
      // Shuffle mixes the queue itself (the song playing stays first), and off puts it back.
      expect(p.shuffle, isTrue);
      expect(p.current?.id, order.first);
      expect({for (final t in p.queue) t.id}, order.toSet());
      await p.toggleShuffle();
      expect([for (final t in p.queue) t.id], order);
      await p.toggleShuffle();
      await p.cycleRepeat();
      expect(p.repeat, ThemeRepeat.all);
      await p.cycleRepeat();
      expect(audio.calls.last, 'repeat one');
      await p.cycleRepeat();
      expect(p.repeat, ThemeRepeat.off);
    });

    test('a playlist that does not load says so', () async {
      audio.fail = true;
      await ThemePlayer.instance.playFrom(anime1, 0);
      expect(ThemePlayer.instance.failed, isTrue);
      expect(ThemePlayer.instance.playing, isFalse);
    });

    test('stop empties the playlist', () async {
      final p = ThemePlayer.instance;
      await p.playFrom(anime1, 0);
      await p.stop();
      expect(p.current, isNull);
      expect(p.queue, isEmpty);
      expect(audio.calls.last, 'stop');
    });
  });

  group('cards', () {
    Future<void> pump(WidgetTester tester, Widget body) => tester.pumpWidget(
          MaterialApp(home: Scaffold(body: body)),
        );

    testWidgets('Media shows song cards instead of the MAL names', (tester) async {
      await pump(
        tester,
        VideosWidget(
          horizPadding: 10,
          tracks: [track('OP1'), track('ED1')],
          openingSongs: [ThemeSong(name: 'MAL name')],
        ),
      );
      expect(find.text(S.current.Opening_Songs), findsOneWidget);
      expect(find.text(S.current.Ending_Songs), findsOneWidget);
      expect(find.byType(ThemeCard), findsOneWidget);
      expect(find.text('Song OP1'), findsOneWidget);
      expect(find.text('MAL name'), findsNothing);
      expect(find.text(S.current.Ath_Episodes('1-12')), findsOneWidget);
    });

    testWidgets('a tap plays the whole anime from that song', (tester) async {
      final playlist = [track('OP1'), track('ED1')];
      await pump(tester, ThemeRow(tracks: [playlist[1]], playlist: playlist, horizPadding: 0));
      await tester.tap(find.byType(ThemeCard));
      await tester.pump();
      expect(audio.calls.first, 'queue 1/OP1,1/ED1 @1');
    });

    testWidgets('a spoiler stays hidden until the first tap; the second plays', (tester) async {
      final t = track('OP2', spoiler: true);
      await pump(tester, ThemeRow(tracks: [t], playlist: [t], horizPadding: 0));
      expect(find.text(S.current.Ath_Spoiler_Tap), findsOneWidget);
      await tester.tap(find.byType(ThemeCard));
      await tester.pump();
      expect(find.text(S.current.Ath_Spoiler_Tap), findsNothing);
      expect(audio.calls, isEmpty);
      await tester.tap(find.byType(ThemeCard));
      await tester.pump();
      expect(ThemePlayer.instance.current?.id, '1/OP2');
    });

    test('iOS and macOS keep the MAL song names (no WebM or OGG there)', () {
      final data = DetailData(id: 1, category: 'anime', themes: [theme('ED1'), theme('OP1')]);
      expect(themeTracks(data)!.map((t) => t.id), ['1/OP1', '1/ED1'], reason: 'openings first');
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      expect(themeTracks(data), isNull);
      debugDefaultTargetPlatformOverride = null;
    });
  });

  group('floating player', () {
    Future<void> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.6;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        builder: (context, child) => Stack(children: [
          child!,
          FloatingThemePlayer(navigator: () => null),
        ]),
        home: const Scaffold(body: SizedBox.expand()),
      ));
    }

    Finder bar() => find.byWidgetPredicate((w) => w is Container && w.constraints?.maxWidth == FloatingThemePlayer.barWidth);

    testWidgets('shows only while a playlist is loaded, and hides for the video', (tester) async {
      await pump(tester);
      expect(find.bySemanticsLabel(S.current.Next), findsNothing);
      await ThemePlayer.instance.playFrom([track('OP1'), track('OP2')], 0);
      await settle(tester);
      expect(find.byType(IgnorePointer).evaluate().any((e) => !(e.widget as IgnorePointer).ignoring), isTrue);
      ThemePlayer.instance.videoOpen.value = true;
      await tester.pump();
      await ThemePlayer.instance.stop();
      await settle(tester);
      expect(find.text('Song OP1'), findsNothing);
    });

    testWidgets('the panel shows the song and closes the player', (tester) async {
      await pump(tester);
      await ThemePlayer.instance.playFrom([track('OP1'), track('OP2')], 0);
      await settle(tester);
      await tester.tap(find.bySemanticsLabel(S.current.Ath_More));
      await settle(tester);
      expect(find.text('Song OP1'), findsOneWidget);
      expect(find.text('Anime 1'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel(S.current.Ath_Shuffle));
      await tester.pump();
      expect(ThemePlayer.instance.shuffle, isTrue);
      await tester.tap(find.bySemanticsLabel(S.current.Ath_Stop));
      await settle(tester);
      expect(ThemePlayer.instance.current, isNull);
    });

    testWidgets('a drag puts the bar in the nearest corner', (tester) async {
      await pump(tester);
      await ThemePlayer.instance.playFrom([track('OP1'), track('OP2')], 0);
      await settle(tester);
      final before = tester.getTopLeft(bar());
      expect(before.dx, lessThan(100), reason: 'bottom left by default');
      // Drag up to the top-right corner without crossing the 25% off-screen dismiss zone.
      await tester.dragFrom(before + const Offset(28, 200), const Offset(300, -520));
      await settle(tester);
      final after = tester.getTopLeft(bar());
      expect(after.dx, greaterThan(300));
      expect(after.dy, lessThan(before.dy));
    });

    testWidgets('dragging 25% of the bar past the edge dismisses the player', (tester) async {
      await pump(tester);
      await ThemePlayer.instance.playFrom([track('OP1'), track('OP2')], 0);
      await settle(tester);
      final before = tester.getTopLeft(bar());
      // Push ~40% of barHeight past the bottom edge (accounting for touch slop).
      final size = tester.view.physicalSize / tester.view.devicePixelRatio;
      final targetDy = size.height - FloatingThemePlayer.barHeight * 0.6;
      await tester.dragFrom(
        before + const Offset(28, 200),
        Offset(0, targetDy - before.dy),
      );
      await settle(tester);
      expect(ThemePlayer.instance.current, isNull);
    });
  });
}
