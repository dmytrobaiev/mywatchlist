import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_anime_episode.dart';
import 'package:mywatchlist/services/api/MAL/scrapper/episodes_page.dart';

void main() {
  final body = File('test/units/mal-episodes/episode_list.html').readAsStringSync();

  setUpAll(() => initializeDateFormatting('en_US'));
  tearDown(MalEpisodesPage.reset);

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

  test('Tenrai/API episodes are primary and returned directly', () async {
    MalEpisodesPage.parseInline = true;
    var malFetched = false;
    MalEpisodesPage.fetch = (_) async {
      malFetched = true;
      return body;
    };
    MalEpisodesPage.jikanPage = (a, b) async => [
          AnimeEpisode(
            malId: 1,
            title: 'Asteroid Blues',
            titleRomanji: 'Asteroid Blues',
            aired: '1998-10-24T00:00:00+00:00',
            score: 4.32,
            synopsis: 'Spike and Jet chase Asimov.',
            filler: false,
            recap: false,
          ),
          AnimeEpisode(malId: 2, title: 'Stray Dog Strut', filler: true, recap: false),
        ];
    final page = await MalEpisodesPage.load(1);
    expect(malFetched, isFalse);
    expect(page.episodes[0].filler, isFalse);
    expect(page.episodes[0].synopsis, 'Spike and Jet chase Asimov.');
    expect(page.episodes[1].filler, isTrue);
  });

  test('falls back to MAL HTML when Tenrai/Jikan fails', () async {
    MalEpisodesPage.parseInline = true;
    MalEpisodesPage.jikanPage = (a, b) async => throw Exception('down');
    MalEpisodesPage.fetch = (_) async => body;
    final page = await MalEpisodesPage.load(5);
    expect(page.episodes, hasLength(2));
    expect(page.episodes.first.title, 'Asteroid Blues');
    expect(page.episodes.first.topicId, 29264);
  });
}
