import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/MAL/featured_screen.dart';
import 'package:mywatchlist/screens/explore/explore_data.dart';
import 'package:mywatchlist/screens/search/search_service.dart';
import 'package:mywatchlist/screens/studios/studios_pager.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_characterfull.dart' as ch;
import 'package:mywatchlist/services/api/Jikan/jikan_client.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_personfull.dart' as pf;
import 'package:mywatchlist/services/api/Jikan/jikan_producer.dart' as pr;
import 'package:mywatchlist/services/api/MAL/scrapper/anime_detailed_html.dart';
import 'package:mywatchlist/services/api/Tenrai/tenrai_detail_supplement.dart';
import 'package:mywatchlist/services/api/Tenrai/tenrai_response.dart';
import 'package:mywatchlist/widgets/MAL/home/animecharacterwidget.dart' show StaffCrewSection;

import '../../helpers/pump_app.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en_US');
    await S.load(const Locale('en'));
  });

  group('TenraiDetailSupplement', () {
    test('fetches /full, /characters, and /staff in parallel and maps up to 18 staff + adaptation media_type',
        () async {
      final requestedPaths = <String>[];
      final mockClient = MockClient((req) async {
        requestedPaths.add(req.url.path);
        if (req.url.path.endsWith('/full')) {
          return http.Response(
            jsonEncode({
              'data': {
                'title': 'Frieren',
                'relations': [
                  {
                    'relation': 'Adaptation',
                    'entry': [
                      {
                        'mal_id': 126287,
                        'type': 'manga',
                        'media_type': 'Manga',
                        'name': 'Sousou no Frieren',
                        'url': 'https://myanimelist.net/manga/126287',
                        'images': {
                          'jpg': {'image_url': 'https://cdn.myanimelist.net/manga.jpg'}
                        },
                      }
                    ],
                  }
                ],
              },
            }),
            200,
          );
        }
        if (req.url.path.endsWith('/staff')) {
          return http.Response(
            jsonEncode({
              'data': [
                for (var i = 1; i <= 25; i++)
                  {
                    'person': {
                      'mal_id': i,
                      'name': 'Staff $i',
                      'url': 'https://myanimelist.net/people/$i',
                    },
                    'positions': ['Director'],
                  }
              ],
            }),
            200,
          );
        }
        return http.Response(jsonEncode({'data': []}), 200);
      });

      final client = JikanClient(client: mockClient, minInterval: Duration.zero);
      final map = await TenraiDetailSupplement.fetch(
        category: 'anime',
        id: 52991,
        client: client,
      );

      expect(requestedPaths, hasLength(3));
      expect(map, isNotNull);
      final staff = map!['staff'] as List;
      expect(staff, hasLength(18));
      final adaptations = map['adaptation'] as List;
      expect(adaptations, hasLength(1));
      expect((adaptations.first as Map)['relation'], 'Adaptation (Manga)');
      expect((adaptations.first as Map)['image'], 'https://cdn.myanimelist.net/manga.jpg');
    });

    test('derives favicon URLs for streaming and external links (unwrapping JustWatch r=)', () {
      final map = TenraiDetailSupplement.fromPayloads(
        category: 'anime',
        full: {
          'title': 'Frieren',
          'streaming': [
            {
              'name': 'Crunchyroll',
              'url':
                  'https://click.justwatch.com/a?cx=abc&r=https%3A%2F%2Fwww.crunchyroll.com%2Fseries%2FG9VHN9QXQ',
            },
          ],
          'external': [
            {'name': 'Wikipedia', 'url': 'https://en.wikipedia.org/wiki/Frieren'},
          ],
        },
      );
      final streamIcon =
          ((map['streamingPlatforms'] as List).single as Map)['imageUrl'] as String;
      expect(streamIcon, contains('www.crunchyroll.com'));
      expect(streamIcon, contains('s2/favicons'));
      final resIcon = ((map['resources'] as List).single as Map)['imageUrl'] as String;
      expect(resIcon, contains('en.wikipedia.org'));
    });
  });

  group('StaffCrewSection', () {
    testWidgets('renders 18 staff in compact 2x3 pages', (tester) async {
      final nodes = [
        for (var i = 1; i <= 18; i++)
          CharacterNode(
            image: '',
            name: Link(name: 'Creator $i', url: 'https://myanimelist.net/people/$i'),
            role: 'Director',
          ),
      ];
      await pumpInApp(
        tester,
        SizedBox(width: 400, child: StaffCrewSection(staffList: nodes)),
      );
      expect(find.text('Creator 1'), findsOneWidget);
      expect(find.text('Creator 6'), findsOneWidget);
    });
  });

  group('Tenrai mappers', () {
    test('newsArticleFromTenrai extracts content, date, relations, and forum topicId', () {
      final article = newsArticleFromTenrai(77, {
        'mal_id': 77,
        'title': 'Season 2 Announced',
        'excerpt': 'Big news',
        'author_username': 'NewsBot',
        'date': '2026-10-15T12:00:00+00:00',
        'forum_url': 'https://myanimelist.net/forum/?topicid=987654',
        'content': {'html': '<p>Full news HTML</p>'},
        'relations': {
          'anime': [
            {'mal_id': 52991, 'name': 'Frieren'},
          ],
        },
      });
      expect(article, isNotNull);
      expect(article!.category, 'news');
      expect(article.topicId, 987654);
      expect(article.content, '<p>Full news HTML</p>');
      expect(article.relatedDatabaseEntries['anime']?.single.id, 52991);
    });

    test('ExploreData.exploreReviewsFromTenrai maps entry, reactions, and tags', () {
      final reviews = ExploreData.exploreReviewsFromTenrai(
        TenraiResponse({
          'data': [
            {
              'mal_id': 10,
              'review': 'Great show!',
              'score': 9,
              'date': '2026-09-01T10:00:00+00:00',
              'tags': ['Recommended'],
              'is_spoiler': true,
              'reactions': {'nice': 5, 'love_it': 12},
              'user': {'username': 'reviewer1'},
              'entry': {
                'mal_id': 52991,
                'title': 'Sousou no Frieren',
                'images': {
                  'jpg': {'image_url': 'https://cdn.myanimelist.net/frieren.jpg'}
                },
              },
            },
          ],
        }),
        category: 'anime',
      );
      expect(reviews, hasLength(1));
      expect(reviews.single.relatedNode?.id, 52991);
      expect(reviews.single.relatedNode?.title, 'Sousou no Frieren');
      expect(reviews.single.reactions['Love it'], 12);
      expect(reviews.single.tags, containsAll(['Recommended', 'Spoiler']));
    });

    test('ExploreData.topCharactersFromTenrai & topPeopleFromTenrai compute page ranks', () {
      final chars = ExploreData.topCharactersFromTenrai(
        [
          ch.CharacterFull(malId: 1, name: 'Lelouch', nameKanji: 'ルルーシュ', favorites: 150000),
        ],
        page: 2,
        pageSize: 25,
      );
      expect(chars.single.rank, 26);
      expect(chars.single.otherName, 'ルルーシュ');

      final people = ExploreData.topPeopleFromTenrai(
        [
          pf.PersonFull(malId: 2, name: 'Kana Hanazawa', favorites: 120000, birthday: '1989-02-25'),
        ],
        page: 1,
        pageSize: 25,
      );
      expect(people.single.rank, 1);
      expect(people.single.birthday, isNotEmpty);
    });

    test('SearchService.tenraiArticlesToSearchResult maps news/articles and pagination', () {
      final res = SearchService.tenraiArticlesToSearchResult(
        TenraiResponse({
          'pagination': {'has_next_page': true},
          'data': [
            {
              'mal_id': 501,
              'title': 'Article Title',
              'excerpt': 'Short summary',
              'tags': ['Anime', 'PV'],
              'url': 'https://myanimelist.net/news/501',
              'images': {
                'jpg': {'image_url': 'https://cdn.myanimelist.net/a.jpg'}
              },
            },
          ],
        }),
        page: 1,
      );
      expect(res.newsorfeatured, hasLength(1));
      expect(res.newsorfeatured.single.tags, 'Anime, PV');
      expect(res.paging.next, 'p=2');
    });

    test('StudiosPager.producersToCompanyPage maps titles, logo, count, favorites, and hasNext', () {
      final page = StudiosPager.producersToCompanyPage(
        pr.ProducersResponse(
          data: [
            pr.Producer(
              malId: 11,
              titles: [
                pr.Title(type: 'Default', title: 'Madhouse'),
                pr.Title(type: 'Japanese', title: 'マッドハウス'),
              ],
              images: pr.Images(jpg: pr.ImageFormat(imageUrl: 'https://cdn.myanimelist.net/m.jpg')),
              count: 400,
              favorites: 50000,
            ),
          ],
          pagination: pr.Pagination(hasNextPage: true),
        ),
      );
      expect(page.hasNext, isTrue);
      expect(page.items.single.name, 'Madhouse');
      expect(page.items.single.japaneseName, 'マッドハウス');
      expect(page.items.single.animeCount, 400);
      expect(page.items.single.favorites, 50000);
    });
  });
}
