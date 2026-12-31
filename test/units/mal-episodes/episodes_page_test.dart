import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/episodes/episodes_screen.dart';
import 'package:mywatchlist/data/services/api/Jikan/jikan_anime_episode.dart';
import 'package:mywatchlist/data/services/api/MAL/scrapper/episodes_page.dart';

void main() {
  final body = File('test/units/mal-episodes/episode_list.html').readAsStringSync();

  setUpAll(() async {
    await initializeDateFormatting('en_US');
    await S.load(const Locale('en'));
  });
  tearDown(() {
    MalEpisodesPage.reset();
    TenraiEpisodesStore.clearCache();
    TenraiEpisodesStore.loader = null;
  });

  test('parses rows of the saved MAL episode page', () {
    final page = parseEpisodeList(body);
    expect(page.episodes, hasLength(2));
    final e = page.episodes.first;
    expect(e.number, 1);
    expect(e.title, 'Asteroid Blues');
    expect(e.japanese, 'アステロイド・ブルース');
    expect(e.aired, DateTime(1998, 10, 24));
    expect(e.score, 4.32);
    expect(e.topicId, 29264);
    expect(e.replies, 244);
    expect(page.total, 26);
    expect(page.offsets, [0, 100]);
    expect(page.hasMore, isTrue);
  });

  test('synopsis is the text after its heading', () {
    const html = '<div><h2>Synopsis</h2>First line.<br>Second.<div>x</div></div>';
    expect(parseEpisodeSynopsis(html), contains('First line.'));
    expect(parseEpisodeSynopsis('<h2>Synopsis</h2><div>y</div>'), isNull);
  });

  test('Tenrai/Jikan is primary, preserves score/replies/flags, and seeds TenraiEpisodesStore',
      () async {
    var malHtmlCalled = false;
    MalEpisodesPage.parseInline = true;
    MalEpisodesPage.fetch = (_) async {
      malHtmlCalled = true;
      return body;
    };
    MalEpisodesPage.jikanPage = (a, b) async => [
          AnimeEpisode(
            malId: 1,
            title: 'Asteroid Blues',
            score: 4.5,
            replies: 120,
            filler: false,
            recap: false,
            synopsis: 'Inline Tenrai synopsis',
            aired: '1998-10-24T00:00:00+00:00',
            forumUrl: 'https://myanimelist.net/forum/?topicid=29264',
          ),
          AnimeEpisode(malId: 2, title: 'Stray Dog Strut', filler: true, recap: false),
        ];

    final page = await MalEpisodesPage.load(1);
    expect(malHtmlCalled, isFalse);
    expect(page.episodes, hasLength(2));
    expect(page.episodes[0].score, 4.5);
    expect(page.episodes[0].replies, 120);
    expect(page.episodes[0].topicId, 29264);
    expect(page.episodes[0].filler, isFalse);
    expect(page.episodes[1].filler, isTrue);

    // TenraiEpisodesStore is pre-seeded so opening the sheet requires 0 extra calls.
    final seeded = TenraiEpisodesStore.peekPage(1, 1);
    expect(seeded?[1]?.synopsis, 'Inline Tenrai synopsis');
  });

  test('falls back to MAL HTML when Tenrai/Jikan fails', () async {
    MalEpisodesPage.parseInline = true;
    MalEpisodesPage.jikanPage = (a, b) async => throw Exception('Tenrai down');
    MalEpisodesPage.fetch = (_) async => body;

    final page = await MalEpisodesPage.load(5);
    expect(page.episodes, hasLength(2));
    expect(page.episodes.first.title, 'Asteroid Blues');
  });

  testWidgets('showEpisodeSheet supports downward drag on header to dismiss', (tester) async {
    TenraiEpisodesStore.seedPage(1, 1, [
      AnimeEpisode(malId: 1, title: 'Pilot', synopsis: 'First episode synopsis'),
    ]);
    const ep = EpisodeEntry(number: 1, title: 'Pilot');
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: S.delegate.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showEpisodeSheet(context, 1, ep, episodes: const [ep]),
              child: const Text('Open ep'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open ep'));
    await tester.pumpAndSettle();
    expect(find.text('1. Pilot'), findsOneWidget);
    expect(find.text('First episode synopsis'), findsOneWidget);

    await tester.fling(find.byIcon(Icons.close_rounded), const Offset(0, 320), 900);
    await tester.pumpAndSettle();
    expect(find.text('1. Pilot'), findsNothing);
  });
}
