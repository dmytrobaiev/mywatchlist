import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_cached.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_library.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_media.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_profile.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/Kitsu/kitsu_profile_view.dart';
import 'package:mywatchlist/widgets/Kitsu/profile/kitsu_profile_lists.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/no_network.dart';
import '../kitsu-pages/kitsu_fakes.dart';
import '../kitsu-rework-foundation/fakes.dart';

/// A `/users/42` answer with every include the profile asks for. Nothing here reaches Kitsu.
Map<String, dynamic> userDoc() => {
      'data': {
        'id': '42',
        'type': 'users',
        'attributes': {
          'name': 'Patrice',
          'slug': 'patrice',
          'about': 'Hello',
          'location': 'Lomé',
          'createdAt': '2020-01-15T10:00:00.000Z',
          'coverImage': {'large': 'https://img/c.jpg'},
          'followersCount': 12,
          'followingCount': 3,
          'waifuOrHusbando': 'Husbando',
          'proTier': 'patron',
          'pastNames': ['Patrice', 'Pat'],
          'website': 'https://site.example',
        },
        'relationships': {
          'stats': {
            'data': [
              {'type': 'stats', 'id': 's1'},
              {'type': 'stats', 'id': 's2'},
              {'type': 'stats', 'id': 's3'},
            ]
          },
          'waifu': {
            'data': {'type': 'characters', 'id': 'c1'}
          },
          'favorites': {
            'data': [
              {'type': 'favorites', 'id': 'f2'},
              {'type': 'favorites', 'id': 'f1'},
              {'type': 'favorites', 'id': 'f3'},
            ]
          },
          'profileLinks': {
            'data': [
              {'type': 'profileLinks', 'id': 'l1'}
            ]
          },
          'pinnedPost': {
            'data': {'type': 'posts', 'id': 'p1'}
          },
        },
      },
      'included': [
        {
          'id': 's1',
          'type': 'stats',
          'attributes': {
            'kind': 'anime-amount-consumed',
            'statsData': {
              'media': 35,
              'units': 528,
              'completed': 30,
              'time': 762600,
              'percentiles': {'media': 0.66, 'units': 0.6, 'time': 0.62},
            },
          },
        },
        {
          'id': 's2',
          'type': 'stats',
          'attributes': {
            'kind': 'anime-activity-history',
            'statsData': {
              'days': {
                '2017-06-05': {'time': 0, 'units': 40},
                '2017-06-04': {'time': 0, 'units': 7},
              },
            },
          },
        },
        {
          'id': 's3',
          'type': 'stats',
          'attributes': {
            'kind': 'anime-favorite-year',
            'statsData': {
              'all_years': {'2006': 6, '1984': 1},
            },
          },
        },
        {
          'id': 'c1',
          'type': 'characters',
          'attributes': {'canonicalName': 'Holo', 'image': {'large': 'https://img/holo.jpg'}},
        },
        {
          'id': 'f1',
          'type': 'favorites',
          'attributes': {'favRank': 1},
          'relationships': {
            'item': {
              'data': {'type': 'anime', 'id': '100'}
            }
          },
        },
        {
          'id': 'f2',
          'type': 'favorites',
          'attributes': {'favRank': 2},
          'relationships': {
            'item': {
              'data': {'type': 'anime', 'id': '200'}
            }
          },
        },
        {
          'id': 'f3',
          'type': 'favorites',
          'attributes': {'favRank': 3},
          'relationships': {
            'item': {
              'data': {'type': 'characters', 'id': 'c1'}
            }
          },
        },
        {
          'id': '100',
          'type': 'anime',
          'attributes': {'canonicalTitle': 'Spice and Wolf', 'posterImage': {'large': 'https://img/1.jpg'}},
        },
        {
          'id': '200',
          'type': 'anime',
          'attributes': {'canonicalTitle': 'Mushishi', 'episodeCount': 26},
        },
        {
          'id': 'l1',
          'type': 'profileLinks',
          'attributes': {'url': 'https://twitter.com/pat'},
          'relationships': {
            'profileLinkSite': {
              'data': {'type': 'profileLinkSites', 'id': '29'}
            }
          },
        },
        {
          'id': '29',
          'type': 'profileLinkSites',
          'attributes': {'name': 'Twitter'},
        },
        {
          'id': 'p1',
          'type': 'posts',
          'attributes': {'content': 'Pinned!', 'postLikesCount': 4, 'commentsCount': 2},
        },
      ],
    };

KitsuProfiles profilesOver(FakeKitsu fake, {KitsuMemoryCache? cache, KitsuFollowLimit? limit, KitsuGraphql? gql}) =>
    KitsuProfiles(
      http: fake.kitsu,
      cache: cache ?? KitsuMemoryCache(),
      owner: () => 'me',
      library: KitsuLibrary(http: fake.kitsu, owner: () => 'me', viewer: kitsuTestViewer('7')),
      followLimit: limit,
      graphql: gql,
    );

void main() {
  setUpAll(() async {
    forbidNetwork();
    await initializeDateFormatting('en');
    await S.load(const Locale('en'));
  });

  test('one answer carries the whole first screen', () {
    final doc = KitsuDocument.from(userDoc());
    final p = KitsuProfiles.parse(doc.data.first, doc);
    expect(p.coverUrl, 'https://img/c.jpg');
    expect(p.isHusbando, isTrue);
    expect(p.waifuName, 'Holo');
    expect(p.waifuId, 'c1');
    expect(p.proTier, 'patron');
    expect(p.pastNames, ['Pat']);
    expect(p.anime.timePercentile, closeTo(62, 1e-9));
    expect(p.anime.mediaPercentile, closeTo(66, 1e-9));
    expect(p.anime.days.map((d) => d.units), [7, 40]);
    expect((p.anime.years.first.key, p.anime.years.first.value), (1984, 1));
    expect(p.favouritesLoaded, isTrue);
    // In the user's order (favRank), not the relationship's.
    expect(p.favouritesOf(KitsuFavouriteKind.anime).map((f) => f.name), ['Spice and Wolf', 'Mushishi']);
    expect(p.favouritesOf(KitsuFavouriteKind.character).single.name, 'Holo');
    expect(p.links.map((l) => l.site), ['', 'Twitter']);
    expect(p.pinnedPost?.content, 'Pinned!');
    expect(p.pinnedPost?.likes, 4);
  });

  group('requests', () {
    test('the profile is one request, reopening it sends none, a refresh one', () async {
      final fake = FakeKitsu((r) async => jsonResponse(userDoc()));
      final cache = KitsuMemoryCache();
      final api = profilesOver(fake, cache: cache);
      final first = await api.load(userId: '42');
      expect(first.name, 'Patrice');
      expect(fake.requests, hasLength(1));
      final q = fake.requests.single.url.queryParameters;
      expect(q['include'], contains('favorites.item'));
      expect(q['include'], contains('stats'));
      await api.load(userId: '42');
      expect(api.kept('42')?.name, 'Patrice');
      // A new screen over the same cache: still nothing.
      await profilesOver(fake, cache: cache).load(userId: '42');
      expect(fake.requests, hasLength(1));
      await api.load(userId: '42', force: true);
      expect(fake.requests, hasLength(2));
    });

    test('the own profile is read as the signed-in user, kept per account', () async {
      final fake = FakeKitsu((r) async => jsonResponse({
            'data': [userDoc()['data']],
            'included': userDoc()['included'],
          }));
      final api = profilesOver(fake);
      await api.load();
      expect(fake.requests.single.url.queryParameters['filter[self]'], 'true');
      expect(api.profileKey(null), 'profile:self:me');
      // Opening the own profile by id reuses that read.
      await api.load(userId: '42');
      expect(fake.requests, hasLength(1));
    });

    test('a tab keeps its first page, not the next ones', () async {
      final bodies = <Map<String, dynamic>>[];
      final client = MockClient((r) async {
        bodies.add(jsonDecode(r.body) as Map<String, dynamic>);
        return http.Response(
            jsonEncode({
              'data': {
                'findProfileById': {
                  'posts': {
                    'totalCount': 1,
                    'pageInfo': {'hasNextPage': true, 'endCursor': 'Mw'},
                    'nodes': [
                      {
                        'id': '5',
                        'content': 'Hi',
                        'author': {'id': '42', 'name': 'Patrice'},
                      }
                    ],
                  }
                }
              }
            }),
            200,
            headers: {'content-type': 'application/json'});
      });
      final api = KitsuProfiles(graphql: KitsuGraphql(client: client), cache: KitsuMemoryCache());
      final page = await api.posts('42', const KitsuPageArgs());
      expect(page.nodes.single.content, 'Hi');
      await api.posts('42', const KitsuPageArgs());
      expect(bodies, hasLength(1));
      expect(bodies.single['variables']['id'], '42');
      expect(bodies.single['query'], contains('findProfileById'));
      await api.posts('42', const KitsuPageArgs(after: 'Mw'));
      await api.posts('42', const KitsuPageArgs(after: 'Mw'));
      expect(bodies, hasLength(3));
    });

    test('the library is read whole, kept, and counted by Kitsu', () async {
      final fake = FakeKitsu((r) async => jsonResponse({
            'data': [
              {
                'id': 'e1',
                'type': 'libraryEntries',
                'attributes': {'status': 'completed', 'progress': 12, 'ratingTwenty': 17},
                'relationships': {
                  'anime': {
                    'data': {'type': 'anime', 'id': '9'}
                  }
                },
              }
            ],
            'included': [animeResource(9, 'Frieren')],
            'meta': {
              'statusCounts': {'completed': 1, 'current': 4}
            },
          }));
      final api = profilesOver(fake);
      final source = KitsuOtherListSource(userId: '42', profiles: api, signedIn: false);
      final all = await source.all('anime');
      expect(all.single.title, isNotEmpty);
      expect(all.single.status, ListEntryStatus.completed);
      expect(source.ratingOf('anime', 9), 17);
      final counts = await source.counts('anime');
      expect(counts[ListEntryStatus.current], 4);
      expect(fake.requests, hasLength(1));
      expect(fake.requests.single.url.queryParameters['page[limit]'], '500');
    });
  });

  group('writes', () {
    test('a reorder writes only the favourites that moved', () async {
      final fake = FakeKitsu((r) async => jsonResponse({'data': {}}));
      final api = profilesOver(fake);
      const a = KitsuProfileFavourite(id: 'fa', rank: 1, kind: KitsuFavouriteKind.anime, itemId: '1', name: 'A');
      const b = KitsuProfileFavourite(id: 'fb', rank: 2, kind: KitsuFavouriteKind.anime, itemId: '2', name: 'B');
      const c = KitsuProfileFavourite(id: 'fc', rank: 3, kind: KitsuFavouriteKind.anime, itemId: '3', name: 'C');
      final saved = await api.reorderFavourites([b, a, c]);
      expect(saved.map((f) => '${f.id}:${f.rank}'), ['fb:1', 'fa:2', 'fc:3']);
      expect(fake.requests.map((r) => '${r.method} ${r.url.path.split('/').last}'), ['PATCH fb', 'PATCH fa']);
      expect(jsonDecode(fake.requests.first.body)['data']['attributes']['favRank'], 1);
    });

    test('past 50 follows in 5 minutes nothing is sent', () async {
      var now = DateTime(2027, 1, 1, 12);
      final limit = KitsuFollowLimit(clock: () => now);
      for (var i = 0; i < KitsuFollowLimit.max; i++) {
        limit.record();
      }
      final fake = FakeKitsu((r) async => jsonResponse({
            'data': {'id': '900', 'type': 'follows'}
          }, 201));
      final api = profilesOver(fake, limit: limit);
      await expectLater(api.follow('42'), throwsA(isA<KitsuFollowLimited>()));
      expect(fake.requests, isEmpty);
      now = now.add(const Duration(minutes: 6));
      expect(await api.follow('42'), '900');
      // The state is kept: the button of the next visit asks nothing.
      expect(await api.followId('42'), '900');
      expect(fake.requests.where((r) => r.method == 'GET'), isEmpty);
    });
  });

  testWidgets('the header shows the Kitsu cover, the badge and the counts', (tester) async {
    final doc = KitsuDocument.from(userDoc());
    final profile = KitsuProfiles.parse(doc.data.first, doc);
    SharedPreferences.setMockInitialValues({});
    final bloc = PreferencesBloc(store: PreferencesStore(await SharedPreferences.getInstance()));
    addTearDown(bloc.close);
    KitsuProfileView.resetLastTab();
    await tester.pumpWidget(BlocProvider<PreferencesBloc>.value(
      value: bloc,
      child: MaterialApp(
        localizationsDelegates: const [S.delegate],
        supportedLocales: S.delegate.supportedLocales,
        home: KitsuProfileView(loader: (_) async => profile),
      ),
    ));
    await tester.pump();
    await tester.pump();
    expect(find.text('Patrice'), findsWidgets);
    expect(find.text('Kitsu Patron'), findsOneWidget);
    expect(find.text('Husbando · Holo'), findsOneWidget);
    expect(find.text('12 Followers', findRichText: true), findsOneWidget);
    // Stats comes with the profile: the time and the percentiles.
    expect(find.text('8 d 19 h'), findsOneWidget);
    expect(find.text('More than 62% of users'), findsOneWidget);
  });
}
