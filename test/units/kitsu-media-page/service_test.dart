import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_cached.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_media_detail.dart';

import '../../helpers/no_network.dart';
import 'fakes.dart';

void main() {
  setUpAll(forbidNetwork);

  FakeKitsu site() => FakeKitsu(
        graphql: {
          'findAnimeBySlug': fixtureJson('media_anime'),
          'findAnimeById': fixtureJson('media_episodes'),
          'findMangaBySlug': fixtureJson('media_manga'),
        },
        rest: {'/anime/46474': fixtureJson('rating_frequencies')},
      );

  KitsuMediaDetailService fresh(FakeKitsu fake, {Duration ttl = const Duration(minutes: 30)}) =>
      KitsuMediaDetailService(graphql: fake.gql, ttl: ttl, cache: KitsuMemoryCache());

  test('detail by slug returns the record and is then known under its id as well', () async {
    final fake = site();
    final service = fresh(fake);
    final d = await service.detail(KitsuMediaKind.anime, slug: 'sousou-no-frieren');
    expect(d, isNotNull);
    expect(d!.id, '46474');
    expect(fake.graphqlCalls, 1);
    await service.detail(KitsuMediaKind.anime, id: '46474');
    await service.detail(KitsuMediaKind.anime, slug: 'sousou-no-frieren');
    expect(fake.graphqlCalls, 1);
    expect(service.peek(KitsuMediaKind.anime, '46474'), isNotNull);
  });

  test('force asks again, an expired entry too', () async {
    final fake = site();
    final service = fresh(fake, ttl: Duration.zero);
    await service.detail(KitsuMediaKind.anime, slug: 'sousou-no-frieren');
    await service.detail(KitsuMediaKind.anime, slug: 'sousou-no-frieren');
    expect(fake.graphqlCalls, 2);
    final cached = fresh(fake);
    await cached.detail(KitsuMediaKind.anime, slug: 'sousou-no-frieren');
    await cached.detail(KitsuMediaKind.anime, slug: 'sousou-no-frieren', force: true);
    expect(fake.graphqlCalls, 4);
  });

  test('a title Kitsu does not know is null, a server error throws', () async {
    final missing = FakeKitsu(graphql: {'findAnimeBySlug': {'data': {'findAnimeBySlug': null}}});
    expect(await fresh(missing).detail(KitsuMediaKind.anime, slug: 'nope'), isNull);
    await expectLater(fresh(FakeKitsu(failAll: true)).detail(KitsuMediaKind.anime, slug: 'x'), throwsA(anything));
  });

  test('the manga record carries chapters, not episodes', () async {
    final d = await fresh(site()).detail(KitsuMediaKind.manga, slug: 'sousou-no-frieren');
    expect(d!.kind, KitsuMediaKind.manga);
    expect(d.units.nodes, isNotEmpty);
  });

  test('ratings: the histogram is requested once', () async {
    final fake = site();
    final service = fresh(fake);
    final r = await service.ratings(KitsuMediaKind.anime, '46474');
    expect(r[20], 5461);
    await service.ratings(KitsuMediaKind.anime, '46474');
    expect(fake.requests.where((r) => r.method == 'GET'), hasLength(1));
    expect(service.peekRatings(KitsuMediaKind.anime, '46474'), isNotNull);
  });

  test('units: the next page follows the cursor of the first', () async {
    final fake = site();
    final page = await fresh(fake).units(KitsuMediaKind.anime, '46474', const KitsuPageArgs(after: 'Mw'));
    expect(page.nodes.first.number, 1);
    expect(page.totalCount, 28);
    expect(fake.requests.last.body, contains('"after":"Mw"'));
  });
}
