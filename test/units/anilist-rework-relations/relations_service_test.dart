import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_relations_service.dart';

import '../../helpers/no_network.dart';
import 'fakes.dart';

void main() {
  setUpAll(forbidNetwork);
  final now = DateTime(2026, 12, 31);

  test('the walk follows the same media type, two rings per request', () async {
    final anilist = FakeAnilist();
    final graph = (await relationsService(anilist).load(1))!;
    expect(anilist.requests, [
      [1],
      [3],
    ], reason: 'the answer for 1 holds the relations of 2, 10 and 11: only 3 is left');
    expect(graph.nodes.keys.toSet(), {1, 2, 3, 10, 11, 100},
        reason: 'no character, no OTHER past the opened title, no adult title');
    expect(anilist.askedIds.contains(100), isFalse, reason: 'the source manga is shown, never walked');
    expect(graph.complete, isTrue);
    expect(graph.kinds, [AnilistRelationKind.anime, AnilistRelationKind.manga]);
    expect(graph.nodes[1]!.title, 'Show', reason: 'the English title when asked');
  });

  test('the adult setting shows adult titles', () async {
    final graph = (await relationsService(FakeAnilist(), adult: true).load(1))!;
    expect(graph.nodes.containsKey(13), isTrue);
  });

  test('watch order: main story, detours by date, coming up, manga as adaptations', () async {
    final graph = (await relationsService(FakeAnilist()).load(1))!;
    final order = graph.orderFor(AnilistRelationKind.anime, now: now);
    expect([for (final e in order.mainStory) e.id], [1, 2, 3]);
    final detours = order.detourEntries;
    expect({for (final d in detours) d.id: d.relationType}, {10: 'side_story', 11: 'other'});
    expect(order.items.whereType<AnilistTimelineToday>(), hasLength(1));
    expect((order.items.last as AnilistTimelineMain).entry.id, 3);

    final manga = graph.orderFor(AnilistRelationKind.manga, now: now);
    expect(manga.adaptations, isTrue);
    expect([for (final e in manga.mainStory) (e.id, e.relationType)], [(100, 'source')]);
  });

  test('a 429 on the opened title throws, later ones keep what loaded and are never kept', () async {
    expect(relationsService(FakeAnilist(rateLimitFrom: 1)).load(1),
        throwsA(isA<AnilistRelationsRateLimited>()));

    final store = MemoryRelationsStore();
    final anilist = FakeAnilist(rateLimitFrom: 2);
    final graph = (await relationsService(anilist, store: store).load(1))!;
    expect(graph.rateLimited, isTrue);
    expect(graph.complete, isFalse);
    expect(graph.nodes.keys.toSet(), {1, 2, 10, 11, 100});
    expect(store.writes, 0);
  });

  test('a title that cannot be read makes the franchise partial', () async {
    final graph = (await relationsService(FakeAnilist(missing: {})).load(1))!;
    expect(graph.failed, isFalse);
    expect(await relationsService(FakeAnilist(missing: {1})).load(1), isNull);
  });

  test('bounded walk', () async {
    final anilist = FakeAnilist();
    final graph = (await relationsService(anilist, maxNodes: 1).load(1))!;
    expect(graph.bounded, isTrue);
    expect(anilist.asked, 1);
  });

  test('AniList refusing the deep query: one level for the session, batch size splits the asks', () async {
    final anilist = FakeAnilist(refuseDeep: true);
    final service = relationsService(anilist, batchSize: 2);
    final graph = (await service.load(1))!;
    expect(anilist.requests, [
      [1], // deep, refused
      [1],
      [2, 10],
      [11, 3],
    ]);
    expect(graph.complete, isTrue);
    expect(graph.nodes.keys.toSet(), {1, 2, 3, 10, 11, 100});

    final before = anilist.requests.length;
    await service.load(2, force: true);
    expect(anilist.requests[before], [2], reason: 'no deep query again in the session');
  });

  test('memory, in-flight sharing, disk and aliases; the title language is in the key', () async {
    final store = MemoryRelationsStore();
    final anilist = FakeAnilist();
    final service = relationsService(anilist, store: store);
    final a = service.load(1);
    final b = service.load(1);
    expect(identical(await a, await b), isTrue);
    expect(anilist.requests, hasLength(2));
    expect(service.peek(2), isNotNull, reason: 'another season finds the franchise');
    expect(service.peek(100), isNull, reason: 'the manga walks its own franchise');

    final fresh = FakeAnilist();
    final next = relationsService(fresh, store: store);
    expect((await next.load(1))!.nodes.length, 6);
    expect((await next.load(3))!.rootId, 1);
    expect(fresh.requests, isEmpty, reason: 'read from disk, the other seasons through aliases');

    final romaji = FakeAnilist();
    final other = relationsService(romaji, store: store, lang: 'ro');
    final graph = (await other.load(1))!;
    expect(romaji.requests, hasLength(2));
    expect(graph.nodes[1]!.title, 'Romaji 1');
  });

  test('graph survives JSON', () async {
    final graph = (await relationsService(FakeAnilist()).load(1))!;
    final back = AnilistFranchiseGraph.fromJson(graph.toJson())!;
    expect(back.nodes.length, graph.nodes.length);
    expect(back.edges.toSet(), graph.edges.toSet());
    expect(back.rootKind, AnilistRelationKind.anime);
    expect(back.nodes[100]!.kind, AnilistRelationKind.manga);
    expect(back.nodes[100]!.episodes, 139);
  });

  test('relation words', () {
    expect(anilistRelationWord('PARENT'), 'parent_story');
    expect(anilistRelationWord('ALTERNATIVE'), 'alternative_version');
    expect(anilistRelationWord('COMPILATION'), 'summary');
    expect(anilistRelationWord('SOURCE'), 'source');
    expect(anilistRelationWord(null), 'other');
  });
}
