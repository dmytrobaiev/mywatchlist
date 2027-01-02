import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/data/db/app_database.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_cached.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_catalog.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_disk_cache.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_explore_feed.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_media.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_search_service.dart';
import 'package:mywatchlist/widgets/Kitsu/explore/kitsu_explore_categories.dart';
import 'package:mywatchlist/widgets/Kitsu/explore/kitsu_explore_images.dart';
import 'package:mywatchlist/widgets/Kitsu/search/kitsu_search_history.dart';
import 'package:mywatchlist/widgets/Kitsu/search/kitsu_search_labels.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../helpers/no_network.dart';
import 'kitsu_search_fakes.dart';

void main() {
  setUpAll(() async {
    forbidNetwork();
    sqfliteFfiInit();
    await S.load(const Locale('en'));
  });

  group('KitsuMediaQuery', () {
    test('filters are edited as lists and ranges', () {
      var q = const KitsuMediaQuery(isAnime: true);
      q = q.withList('subtype', ['TV', 'movie']).withRange('averageRating', const KitsuRange(min: 70));
      expect(q.filters, {'subtype': 'TV,movie', 'averageRating': '70..'});
      expect(q.filterList('subtype'), ['TV', 'movie']);
      expect(q.range('averageRating'), const KitsuRange(min: 70));
      expect(q.withList('subtype', []).filters.containsKey('subtype'), isFalse);
      expect(q.filterCount, 2);
    });

    test('the season and its year count as one filter', () {
      const q = KitsuMediaQuery(isAnime: true, filters: {'season': 'winter', 'seasonYear': '2027'});
      expect(q.filterCount, 1);
    });

    test('switching to manga drops the anime filters and the subtypes', () {
      const q = KitsuMediaQuery(
        isAnime: true,
        filters: {'season': 'fall', 'subtype': 'TV', 'categories': 'comedy', 'streamers': 'Hulu'},
        sort: '-episodeCount',
      );
      final m = q.forKind(false);
      expect(m.isAnime, isFalse);
      expect(m.filters, {'categories': 'comedy'});
      expect(m.sort, '-chapterCount');
    });

    test('a text search keeps the order picked, members without one', () {
      final sorted = const KitsuMediaQuery(isAnime: true, sort: '-userCount').withText('naruto');
      expect(sorted.params(limit: 20, offset: 0)['sort'], '-userCount');
      final relevance = const KitsuMediaQuery(isAnime: true).withText('naruto');
      expect(relevance.params(limit: 20, offset: 0)['sort'], '-userCount');
    });
  });

  group('KitsuSorts', () {
    test('round trips every order', () {
      for (final key in KitsuSorts.keys(hasText: true)) {
        for (final d in [true, false]) {
          final sort = KitsuSorts.of(key, descending: d, isAnime: true);
          expect(KitsuSorts.keyOf(sort), key);
          if (key != KitsuSortKey.relevance) expect(KitsuSorts.isDescending(sort), d, reason: '$key $d');
        }
      }
      expect(KitsuSorts.of(KitsuSortKey.score, descending: true, isAnime: true), 'ratingRank');
    });
  });

  group('KitsuSearchService', () {
    test('a title search asks the card fields only, no external ids, and is cached', () async {
      final fake = FakeKitsuApi((r) async => json(page([anime(1, 'Naruto')], next: true)));
      final q = const KitsuMediaQuery(isAnime: true).withText('naruto');
      final first = await fake.service.media(q);
      expect(first.items.single.title, 'Naruto');
      expect(first.next, '1');
      final params = fake.requests.single.url.queryParameters;
      expect(params['filter[text]'], 'naruto');
      expect(params.containsKey('include'), isFalse);
      expect(params['fields[anime]'], isNot(contains('synopsis')));
      expect(params['fields[anime]'], isNot(contains('mappings')));
      await fake.service.media(q);
      expect(fake.requests, hasLength(1), reason: 'the same search again reads the cache');
    });

    test('a restart within 10 minutes reads the device copy', () async {
      final db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
      addTearDown(db.close);
      final now = DateTime(2027, 1, 1, 12);
      final disk = KitsuDiskCache(cache: QueryCache(database: db, clock: () => now), clock: () => now);
      final q = const KitsuMediaQuery(isAnime: true).withText('frieren');
      final a = FakeKitsuApi((r) async => json(page([anime(2, 'Frieren')])),
          cache: KitsuMemoryCache(disk: disk, clock: () => now));
      await a.service.media(q);
      await KitsuDiskCache.flush();
      final b = FakeKitsuApi((r) async => json(page([])), cache: KitsuMemoryCache(disk: disk, clock: () => now));
      final again = await b.service.media(q);
      expect(again.items.single.title, 'Frieren');
      expect(b.requests, isEmpty);
    });

    test('characters come from /characters by name', () async {
      final fake = FakeKitsuApi((r) async => json({
            'data': [
              {
                'id': '411',
                'type': 'characters',
                'attributes': {
                  'canonicalName': 'Luffy Monkey D.',
                  'name': 'Monkey D. Luffy',
                  'slug': 'luffy',
                  'image': {'medium': 'https://img/c.jpg'},
                },
              },
            ],
            'links': {'next': 'x'},
          }));
      final hits = await fake.service.hits(KitsuSearchKind.characters, 'luffy');
      expect(fake.requests.single.url.path, endsWith('/characters'));
      expect(fake.requests.single.url.queryParameters['filter[name]'], 'luffy');
      expect(hits.items.single.name, 'Luffy Monkey D.');
      expect(hits.items.single.detail, 'Monkey D. Luffy');
      expect(hits.next, '1');
    });

    test('people are looked up by address in both name orders, one request', () async {
      expect(KitsuSearchService.personSlugs('Kana Hanazawa'), ['kana-hanazawa', 'hanazawa-kana']);
      expect(KitsuSearchService.personSlugs('Miyazaki'), ['miyazaki']);
      final fake = FakeKitsuApi((r) async => json({
            'data': {
              'p0': {'id': '2710', 'slug': 'kana-hanazawa', 'name': 'Kana Hanazawa', 'image': null},
              'p1': null,
            },
          }));
      final hits = await fake.service.hits(KitsuSearchKind.people, 'Kana Hanazawa');
      expect(fake.requests, hasLength(1));
      final body = jsonDecode(fake.requests.single.body) as Map;
      expect(body['query'], contains('findPersonBySlug(slug: "hanazawa-kana")'));
      expect(hits.items.single.id, '2710');
      expect(hits.hasNext, isFalse);
    });

    test('users page by cursor', () async {
      final fake = FakeKitsuApi((r) async => json({
            'data': {
              'searchProfileByUsername': {
                'pageInfo': {'hasNextPage': true, 'endCursor': 'c1'},
                'nodes': [
                  {'id': '7', 'name': 'Taro', 'slug': 'taro'},
                ],
              },
            },
          }));
      final hits = await fake.service.hits(KitsuSearchKind.users, 'tar');
      expect(hits.items.single.slug, 'taro');
      expect(hits.next, 'c1');
    });

    test('trending keeps Kitsu\'s order and is cached', () async {
      final fake = FakeKitsuApi((r) async => r.url.path.contains('/trending/')
          ? json({
              'data': [
                {'id': '2', 'type': 'anime'},
                {'id': '1', 'type': 'anime'},
              ],
            })
          : json(page([anime(1, 'One'), anime(2, 'Two')])));
      final items = await fake.service.trending(isAnime: true);
      expect([for (final m in items) m.title], ['Two', 'One']);
      expect(fake.requests, hasLength(2));
      await fake.service.trending(isAnime: true);
      expect(fake.requests, hasLength(2));
    });
  });

  group('KitsuExploreFeed', () {
    Map<String, dynamic> strips() => {
          'data': {
            'reactions': {
              'nodes': [
                {
                  '__typename': 'Anime',
                  'id': '1',
                  'slug': 'a',
                  'titles': {'canonical': 'Attack on Titan'},
                  'reactions': {
                    'nodes': [
                      {
                        'id': 'r1',
                        'reaction': 'Great',
                        'progress': 3,
                        'author': {'id': '9', 'name': 'Ann'},
                        'likes': {'totalCount': 10},
                      },
                      {
                        'id': 'r2',
                        'reaction': 'Better',
                        'author': {'id': '8', 'name': 'Bob'},
                        'likes': {'totalCount': 50},
                      },
                    ],
                  },
                },
              ],
            },
            'following': {
              'nodes': [
                {
                  '__typename': 'Anime',
                  'id': '5',
                  'titles': {'canonical': 'Frieren'},
                  'averageRating': 88.4,
                  'userCount': 1200,
                  'subtype': 'TV',
                  'episodeCount': 28,
                },
              ],
            },
          },
        };

    test('the bottom strips come in one request, most liked first, then from the cache', () async {
      final fake = FakeKitsuApi((r) async => json(strips()));
      final data = await fake.feed.strips(isAnime: true, signedIn: true);
      expect(fake.requests, hasLength(1));
      final body = jsonDecode(fake.requests.single.body) as Map;
      expect(body['query'], allOf(contains('globalTrending'), contains('localTrending')));
      expect([for (final r in data.reactions) r.id], ['r2', 'r1']);
      expect(data.reactions.first.media?.titles.display, 'Attack on Titan');
      expect(data.following.single.score, 88);
      expect(data.following.single.total, 28);
      await fake.feed.strips(isAnime: true, signedIn: true);
      expect(fake.requests, hasLength(1));
    });

    test('signed out the following strip is not asked', () {
      expect(KitsuExploreFeed.stripParts(isAnime: false, signedIn: false).keys, ['reactions']);
    });

    test('the category tree keeps the parents and hides adult categories', () {
      final tree = KitsuExploreFeed.parseTree({
        'categories': {
          'nodes': [
            {'id': '231', 'slug': 'themes', 'title': {'en': 'Themes'}, 'isNsfw': false, 'parent': null},
            {'id': '180', 'slug': 'sports', 'title': {'en': 'Sports'}, 'isNsfw': false, 'parent': {'id': '231'}},
            {'id': '97', 'slug': 'netorare', 'title': {}, 'isNsfw': true, 'parent': {'id': '231'}},
            {'id': '18', 'slug': 'cooking', 'title': {'en': 'Cooking'}, 'isNsfw': false, 'parent': {'id': '231'}},
          ],
        },
      });
      expect([for (final c in tree.childrenOf('themes')) c.title], ['Cooking', 'Sports']);
      expect(tree.childrenOf('themes', adult: true), hasLength(3));
      expect(tree.titleOf('netorare'), 'Netorare');
    });
  });

  group('Explore cards', () {
    test('every picture the cards ask for is bundled', () {
      for (final f in KitsuExploreImages.allFiles) {
        expect(File(f).existsSync(), isTrue, reason: f);
      }
      for (final isAnime in [true, false]) {
        for (final r in kitsuRankings(isAnime, now: DateTime(2027, 1, 1))) {
          expect(r.asset, isNotNull, reason: '${r.id}');
        }
        for (final g in KitsuCategoryGroup.values) {
          expect(KitsuExploreImages.group(isAnime, g.name), isNotNull, reason: g.name);
        }
        for (final f in isAnime ? kKitsuAnimeSubtypes : kKitsuMangaSubtypes) {
          expect(KitsuExploreImages.format(isAnime, f), isNotNull, reason: f);
        }
      }
    });

    test('the seasons follow the calendar', () {
      expect(kitsuSeasonOf(DateTime(2027, 1, 1)), ('winter', 2027));
      expect(kitsuSeasonOf(DateTime(2027, 11, 3)), ('fall', 2027));
      expect(kitsuNextSeason('fall', 2027), ('winter', 2028));
      final season = kitsuRankings(true, now: DateTime(2027, 1, 1)).firstWhere((r) => r.id == KitsuRankingId.season);
      expect(season.query.filters, {'season': 'winter', 'seasonYear': '2027'});
    });

    test('no picked title is used twice', () {
      final picks = jsonDecode(File('tools/kitsu_explore_images/picks.json').readAsStringSync()) as Map;
      final ids = [
        for (final e in picks.entries)
          if (!'${e.key}'.startsWith('_')) '${(e.value as Map)['kind']}/${(e.value as Map)['id']}',
      ];
      expect(ids.toSet(), hasLength(ids.length));
    });
  });

  test('the search history round trips a title', () {
    const m = KitsuMedia(id: 3, isAnime: false, title: 'Berserk', posterUrl: 'p', meanScore: 8.7, userCount: 9);
    final back = KitsuSearchHistory.fromJson(jsonDecode(jsonEncode(KitsuSearchHistory.toJson(m))));
    expect(back?.title, 'Berserk');
    expect(back?.isAnime, isFalse);
    expect(back?.meanScore, 8.7);
  });

  test('active filters name each chip and remove it', () {
    const q = KitsuMediaQuery(isAnime: true, filters: {'subtype': 'TV,movie', 'averageRating': '70..'});
    final chips = activeKitsuFilters(q);
    expect(chips, hasLength(3));
    expect(chips.first.remove().filterList('subtype'), ['movie']);
  });
}
