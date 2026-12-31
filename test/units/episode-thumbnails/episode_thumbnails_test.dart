import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/detail/sections/episode_cards.dart';
import 'package:mywatchlist/data/services/api/Jikan/jikan_anime_videos.dart';
import 'package:mywatchlist/data/services/api/MAL/scrapper/episodes_page.dart';
import 'package:mywatchlist/data/services/api/meta/meta_api.dart';
import 'package:mywatchlist/ui/features/detail/widgets/mal/videowidget.dart';
import 'package:mywatchlist/ui/core/widgets/common/app_image.dart';
import 'package:mywatchlist/ui/core/widgets/common/media_cards.dart';

import '../../helpers/no_network.dart';
import '../../helpers/pump_app.dart';

void main() {
  setUpAll(() async {
    forbidNetwork();
    await S.load(const Locale('en'));
  });

  tearDown(() {
    MetaApi.clearCache();
    MetaApi.client = http.Client.new;
    Intl.defaultLocale = 'en';
  });

  group('MetaApi', () {
    test('reads the episodes by number, in the app language', () async {
      final asked = <Uri>[];
      MetaApi.client = () => MockClient((r) async {
            asked.add(r.url);
            return http.Response.bytes(
                utf8.encode(jsonEncode({
                  'episodes': [
                    {'number': 1, 'title': 'Arrachée aux ténèbres', 'thumbnail': 'T1', 'released': '2026-10-06'},
                    {'number': 2, 'title': null, 'thumbnail': null},
                    {'number': 0, 'title': 'bad'},
                    'junk',
                  ],
                })),
                200);
          });
      Intl.defaultLocale = 'pt_BR';
      final eps = await MetaApi.malEpisodes(63382);
      expect(asked.single.toString(),
          'https://meta.mywatchlist.goddivor.dev/episodes/mal/63382?lang=pt-BR');
      expect(eps.keys, [1, 2]);
      expect(eps[1]!.title, 'Arrachée aux ténèbres');
      expect(eps[1]!.released, DateTime(2026, 10, 6));
      expect(eps[2]!.thumbnail, isNull);

      await MetaApi.malEpisodes(63382);
      expect(asked, hasLength(1), reason: 'kept for the session');
    });

    test('a failure gives nothing and is asked again next time', () async {
      var calls = 0;
      MetaApi.client = () => MockClient((_) async {
            calls++;
            return http.Response('{"error":"not_found"}', 404);
          });
      expect(await MetaApi.malEpisodes(1), isEmpty);
      expect(await MetaApi.malEpisodes(1), isEmpty);
      expect(calls, 2);
    });

    test('the locale becomes a language tag', () {
      Intl.defaultLocale = 'fr_FR';
      expect(MetaApi.language, 'fr-FR');
      Intl.defaultLocale = 'ja';
      expect(MetaApi.language, 'ja');
    });
  });

  group('EpisodeExtras', () {
    final videos = AnimeVideos(episodes: [
      EpisodeVideo.fromJson({'mal_id': 1, 'images': {'jpg': {'image_url': 'J1'}}}),
      EpisodeVideo.fromJson({'mal_id': 2, 'images': {'jpg': {'image_url': 'J2'}}}),
    ]);
    final meta = {
      1: const MetaEpisode(number: 1, title: 'Un', thumbnail: 'M1'),
      3: const MetaEpisode(number: 3, title: 'Trois'),
    };
    const mal = EpisodeEntry(number: 1, title: 'One');
    const untitled = EpisodeEntry(number: 3, title: '');

    test('the API picture first, then the Jikan source, then the cover', () {
      final x = EpisodeExtras.of(meta, videos, cover: 'C');
      expect(x.thumbnail(1), 'M1');
      expect(x.thumbnail(2), 'J2');
      expect(x.thumbnail(3), isNull);
      expect(x.cover, 'C');
      expect(x.hasPictures, isTrue);
      expect(EpisodeExtras.of(const {}, null, cover: '').hasPictures, isFalse);
    });

    test("MAL's title in English, the API's in another language", () {
      final x = EpisodeExtras.of(meta, null);
      expect(x.title(mal), 'One');
      expect(x.title(untitled), 'Trois');
      Intl.defaultLocale = 'fr';
      expect(x.title(mal), 'Un');
      expect(x.title(const EpisodeEntry(number: 9, title: '')), 'Episode 9');
    });
  });

  group('pictures', () {
    testWidgets('an episode without a picture shows the cover, else its number', (tester) async {
      await pumpInApp(
          tester,
          const EpisodePicture(
              url: null, fallbackUrl: 'COVER', number: 4, width: 160, height: 90));
      expect(find.byWidgetPredicate((w) => w is AppImage && w.url == 'COVER'), findsOneWidget);
      expect(find.text('4'), findsNothing);

      await pumpInApp(tester, const EpisodePicture(url: null, number: 4, width: 160, height: 90));
      expect(find.byType(AppImage), findsNothing);
      expect(find.text('4'), findsOneWidget);
    });

    testWidgets('an episode card shows its picture, title and score', (tester) async {
      await pumpInApp(
        tester,
        EpisodeCard(
          animeId: 1,
          episode: const EpisodeEntry(number: 2, title: 'Two', score: 4.25),
          extras: const EpisodeExtras(jikanThumbs: {2: 'J2'}, cover: 'C'),
        ),
      );
      expect(find.byWidgetPredicate((w) => w is AppImage && w.url == 'J2'), findsOneWidget);
      expect(find.text('Two'), findsOneWidget);
      expect(find.text('4.3'), findsOneWidget);
    });
  });

  testWidgets('the Media section keeps the videos, as pictures with a play button', (tester) async {
    await pumpInApp(
      tester,
      SizedBox(
        width: 800,
        child: VideosWidget(
          horizPadding: 15,
          videos: AnimeVideos(
            promo: [PromoVideo.fromJson({'title': 'PV 1', 'trailer': {'youtube_id': 'abc'}})],
            episodes: [EpisodeVideo.fromJson({'mal_id': 1, 'title': 'Ep'})],
          ),
        ),
      ),
    );
    expect(find.text('Promotional'), findsOneWidget);
    expect(find.text('Episodes'), findsNothing, reason: 'episode stills now live in Episodes');
    expect(find.text('PV 1'), findsOneWidget);
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
    expect(
        find.byWidgetPredicate(
            (w) => w is AppImage && w.url == 'https://img.youtube.com/vi/abc/hqdefault.jpg'),
        findsOneWidget);
  });
}
