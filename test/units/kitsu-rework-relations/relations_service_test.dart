import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/screens/Kitsu/relations/kitsu_relation_graph_screen.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_relations_service.dart';

import '../../helpers/no_network.dart';
import 'fakes.dart';

void main() {
  setUpAll(forbidNetwork);

  group('a real franchise (Attack on Titan, recorded from Kitsu)', () {
    test('walks 32 titles in 3 requests of two relation levels', () async {
      final kitsu = FakeKitsu(attackOnTitan());
      final store = MemoryStore();
      final graph = (await relationsService(kitsu, store: store).load(anime(7442)))!;
      expect(graph.complete, isTrue);
      expect(graph.nodes, hasLength(32));
      expect(kitsu.requests, hasLength(3), reason: 'two levels per request, 20 titles per request');
      expect(kitsu.requests.first.values.single, contains('findAnimeById(id: "7442")'));
      expect(graph.kinds, [KitsuRelationKind.anime, KitsuRelationKind.manga], reason: 'anime first');
      expect(store.writes, isNotEmpty, reason: 'a complete franchise is kept on disk');
    });

    test('one level per request (Kitsu refused two) walks the same titles in more requests', () async {
      final kitsu = FakeKitsu(attackOnTitan())..refuseDeep = true;
      final graph = (await relationsService(kitsu).load(anime(7442)))!;
      expect(graph.complete, isTrue);
      expect(graph.nodes, hasLength(32));
      final deepRefused = kitsu.requests.first;
      expect(deepRefused.values.single, contains('relationships('));
      expect(kitsu.requests.length, greaterThan(3));
    });

    test('the main story is the TV seasons in release order, the manga as the source', () async {
      final graph = (await relationsService(FakeKitsu(attackOnTitan())).load(anime(7442)))!;
      final order = graph.orderFor(KitsuRelationKind.anime, now: DateTime(2027, 1, 1));
      final main = order.mainStory.map((e) => e.title).toList();
      expect(main.first, 'Attack on Titan');
      expect(main.indexOf('Attack on Titan Season 2'), lessThan(main.indexOf('Attack on Titan Season 3')));
      expect(main.indexOf('Attack on Titan Season 3'), lessThan(main.indexOf('Attack on Titan: The Final Season')));
      final manga = graph.orderFor(KitsuRelationKind.manga, now: DateTime(2027, 1, 1));
      expect(manga.adaptations, isTrue);
      final source = manga.allEntries.firstWhere((e) => e.mediaId == '14916');
      expect(source.relationType, 'source');
    });

    test('the graph keeps MAL edge rules', () async {
      final graph = (await relationsService(FakeKitsu(attackOnTitan())).load(anime(7442)))!;
      final edges = kitsuGraphEdges(graph, anime(7442));
      final pairs = <(int, int)>{};
      for (final e in edges) {
        expect(pairs.add(e.fromId < e.toId ? (e.fromId, e.toId) : (e.toId, e.fromId)), isTrue,
            reason: 'one edge per pair');
        expect(graph.nodes.containsKey(e.fromId) && graph.nodes.containsKey(e.toId), isTrue,
            reason: 'no dangling edge');
        if (e.relationType == 'other') expect(e.fromId, anime(7442), reason: '"other" only from the opened title');
        expect(e.relationType, isNot('character'));
      }
      final data = kitsuGraphData(graph, rootId: anime(7442));
      expect(data.nodes.containsKey(anime(7442)), isTrue, reason: 'the opened title is a node');
      for (final e in data.edges) {
        expect(data.nodes.containsKey(e.source) && data.nodes.containsKey(e.target), isTrue);
      }
    });
  });

  group('the walk', () {
    test('MAL\'s relations: adaptation shown not walked, character never, other from the root only, adult hidden', () async {
      final kitsu = FakeKitsu(smallFranchise());
      final graph = (await relationsService(kitsu).load(anime(1)))!;
      expect(graph.nodes.keys.toSet(), {anime(1), anime(2), anime(3), anime(4), anime(5), manga(10)});
      expect(graph.nodes[manga(10)]!.mediaId, '10');
      expect(graph.nodes.containsKey(manga(1)), isFalse, reason: 'manga 1 is not anime 1');
      expect(graph.edges.where((e) => e.relationType == 'character'), isEmpty);
      expect(graph.edges.any((e) => e.fromId == anime(1) && e.toId == manga(10) && e.relationType == 'source'), isTrue);
      expect(kitsu.requests.expand((r) => r.values).where((p) => p.contains('findMangaById')), isEmpty,
          reason: 'the manga of an anime is not walked');
      final adult = (await relationsService(FakeKitsu(smallFranchise()), adult: true).load(anime(1)))!;
      expect(adult.nodes.containsKey(anime(7)), isTrue);
    });

    test('the graph: a relation to a title already placed is not drawn', () async {
      final graph = (await relationsService(FakeKitsu(smallFranchise())).load(anime(1)))!;
      final edges = kitsuGraphEdges(graph, anime(1));
      // 2 → 1 prequel and 10 → 2 adaptation reach titles placed from 1.
      expect(edges.where((e) => e.fromId == anime(2) && e.toId == anime(1)), isEmpty);
      expect(edges.where((e) => e.toId == manga(10)), hasLength(1));
      expect(edges.where((e) => e.relationType == 'other').map((e) => e.fromId).toSet(), {anime(1)});
    });

    test('memory, aliases and disk: nothing is asked again within 3 days', () async {
      final kitsu = FakeKitsu(smallFranchise());
      final store = MemoryStore();
      final service = relationsService(kitsu, store: store);
      await service.load(anime(1));
      final sent = kitsu.requests.length;
      await service.load(anime(1));
      await service.load(anime(2));
      expect(kitsu.requests, hasLength(sent), reason: 'memory, and another season of the same franchise');

      final restarted = relationsService(kitsu, store: store);
      final fromDisk = await restarted.load(anime(3));
      expect(fromDisk?.nodes, hasLength(6));
      expect(kitsu.requests, hasLength(sent), reason: 'the disk copy, under every walked title');
      expect(store.rows.keys.every((k) => k.startsWith('rel:')), isTrue);
      expect(store.rows.keys, contains('rel:ro:0:${anime(1)}'), reason: 'stable keys: language, adult, title');
    });

    test('a walk cut by a 429 shows what loaded and is never saved', () async {
      final kitsu = FakeKitsu(attackOnTitan())..rateLimitAt = {2};
      final store = MemoryStore();
      final graph = (await relationsService(kitsu, store: store).load(anime(7442)))!;
      expect(graph.rateLimited, isTrue);
      expect(graph.complete, isFalse);
      expect(graph.nodes, isNotEmpty);
      expect(store.writes, isEmpty);
    });

    test('a failed title is left out and the franchise is never saved; forgotten after a minute', () async {
      var now = DateTime(2027, 1, 1, 12);
      final kitsu = FakeKitsu(smallFranchise())..failing = {'Anime:3'};
      final store = MemoryStore();
      final service = relationsService(kitsu, store: store, batchSize: 1, now: () => now);
      final graph = (await service.load(anime(1)))!;
      expect(graph.failed, isTrue);
      expect(store.writes, isEmpty);
      expect(service.peek(anime(1)), isNotNull);
      now = now.add(const Duration(minutes: 2));
      expect(service.peek(anime(1)), isNull, reason: 'walked again next time');
    });

    test('a bounded walk is never saved', () async {
      final store = MemoryStore();
      final graph = (await relationsService(FakeKitsu(attackOnTitan()), store: store, maxNodes: 5, batchSize: 2)
          .load(anime(7442)))!;
      expect(graph.bounded, isTrue);
      expect(store.writes, isEmpty);
    });

    test('a 429 on the opened title throws', () async {
      final kitsu = FakeKitsu(smallFranchise())..rateLimitAt = {1};
      expect(relationsService(kitsu).load(anime(1)), throwsA(isA<KitsuRelationsRateLimited>()));
    });

    test('an unknown title is null', () async {
      expect(await relationsService(FakeKitsu(smallFranchise())).load(anime(999)), isNull);
    });

    test('two screens opening the same title share one walk; progress and live graph as it loads', () async {
      final kitsu = FakeKitsu(attackOnTitan());
      final service = relationsService(kitsu);
      final seen = <int>[];
      final live = <KitsuFranchiseGraph>[];
      service.progressOf(anime(7442)).addListener(() => seen.add(service.progressOf(anime(7442)).value));
      final liveOf = service.liveOf(anime(7442));
      liveOf.addListener(() {
        if (liveOf.value != null) live.add(liveOf.value!);
      });
      final a = service.load(anime(7442));
      final b = service.load(anime(7442));
      expect(identical(await a, await b), isTrue);
      expect(kitsu.requests, hasLength(3));
      expect(seen.last, 32);
      expect(live, isNotEmpty);
      expect(live.every((g) => g.inProgress && !g.complete), isTrue);
      expect(liveOf.value, isNull, reason: 'cleared once the walk is over');
    });

    test('the disk copy reads back whole', () async {
      final graph = (await relationsService(FakeKitsu(smallFranchise())).load(anime(1)))!;
      final back = KitsuFranchiseGraph.fromJson(graph.toJson())!;
      expect(back.nodes.keys.toSet(), graph.nodes.keys.toSet());
      expect(back.edges.toSet(), graph.edges.toSet());
      expect(back.nodes[manga(10)]!.kind, KitsuRelationKind.manga);
      expect(back.nodes[anime(3)]!.runtime, 110);
    });
  });
}
