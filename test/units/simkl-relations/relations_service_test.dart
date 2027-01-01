import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_relations_service.dart';

import 'fakes.dart';

void main() {
  const aot = 39687;
  final allAot = (relationsFixture('aot_anime.json')! as Map).keys.map((k) => int.parse(k as String)).toSet();

  group('anime relations walk', () {
    test('walks every relation once, at most 5 records at a time', () async {
      final simkl = FakeRelationsSimkl();
      final service = relationsService(simkl);
      final graph = (await service.load(aot, SimklKind.anime))!;

      expect(graph.source, SimklFranchiseSource.relations);
      expect(graph.nodes.keys.toSet(), allAot);
      expect(graph.complete, isTrue);
      expect(simkl.calls.length, simkl.calls.toSet().length, reason: 'no record asked twice');
      expect(simkl.calls.length, allAot.length);
      expect(simkl.maxRunning, lessThanOrEqualTo(5));
      expect(simkl.maxRunning, greaterThan(1), reason: 'the ring is fetched in parallel');
      // Only direct relations become edges: Season 1 -> Season 2, never Season 1 -> Season 3.
      expect(graph.edges.any((e) => e.fromId == aot && e.toId == 439744 && e.relationType == 'sequel'), isTrue);
      expect(graph.edges.any((e) => e.fromId == aot && e.toId == 694485), isFalse);
      expect(graph.edges.every((e) => e.relationType != 'character'), isTrue);
    });

    test('the same load twice, or concurrently, makes no new request', () async {
      final simkl = FakeRelationsSimkl();
      final service = relationsService(simkl);
      final a = service.load(aot, SimklKind.anime);
      final b = service.load(aot, SimklKind.anime);
      expect(identical(await a, await b), isTrue);
      final asked = simkl.calls.length;
      await service.load(aot, SimklKind.anime);
      // A sibling of the walked franchise opens the same franchise.
      expect(service.peek(694485, SimklKind.anime), isNotNull);
      await service.load(694485, SimklKind.anime);
      expect(simkl.calls.length, asked);
      expect(service.cachedTitle(1120029, SimklKind.anime)?.title, contains('Final Season'));
    });

    test('a complete franchise is kept on disk and restored without a request', () async {
      final store = MemoryRelationsStore();
      await relationsService(FakeRelationsSimkl(), store: store).load(aot, SimklKind.anime);
      expect(store.rows.keys.where((k) => !k.contains(':alias:')), ['rel:simkl:en:anime:$aot']);

      final simkl = FakeRelationsSimkl();
      final graph = (await relationsService(simkl, store: store).load(aot, SimklKind.anime))!;
      expect(simkl.calls, isEmpty);
      expect(graph.nodes.keys.toSet(), allAot);
      expect(graph.orderFor(SimklKind.anime).mainStory.first.id, aot);
    });

    test('a 429 stops the walk: partial order shown, nothing written', () async {
      final store = MemoryRelationsStore();
      final simkl = FakeRelationsSimkl(rateLimitedIds: {439744});
      final graph = (await relationsService(simkl, store: store).load(aot, SimklKind.anime))!;
      expect(graph.rateLimited, isTrue);
      expect(graph.nodes.containsKey(439744), isFalse);
      expect(store.writes, 0);
    });

    test('a 429 on the opened title is reported', () async {
      final simkl = FakeRelationsSimkl(rateLimitedIds: {aot});
      expect(relationsService(simkl).load(aot, SimklKind.anime), throwsA(isA<SimklRelationsRateLimited>()));
    });

    test('the node limit bounds the walk', () async {
      final simkl = FakeRelationsSimkl();
      final graph = (await relationsService(simkl, maxNodes: 4).load(aot, SimklKind.anime))!;
      expect(graph.bounded, isTrue);
      expect(simkl.calls.length, lessThanOrEqualTo(4));
    });

    test('an unknown title gives null', () async {
      expect(await relationsService(FakeRelationsSimkl()).load(1, SimklKind.anime), isNull);
    });
  });

  group('watch order', () {
    late SimklFranchiseGraph graph;
    setUpAll(() async {
      graph = (await relationsService(FakeRelationsSimkl()).load(aot, SimklKind.anime))!;
    });

    test('main story in release order, detours folded between the entries', () {
      final order = graph.orderFor(SimklKind.anime, now: DateTime(2026, 12, 31));
      expect([for (final e in order.mainStory) e.id], [39687, 439744, 694485, 931899, 1120029, 1579947, 1883416]);
      final detours = {for (final e in order.detourEntries) e.id: e.relationType};
      expect(detours[38688], 'side_story'); // OAD
      expect(detours[49394], 'summary'); // recap movie
      expect(detours[513950], 'alternative'); // Junior High
      expect(order.totalCount, allAot.length);
      expect(order.items.whereType<SimklTimelineToday>(), isEmpty, reason: 'everything has aired');
      // The 2014 recap movie sits after Season 1 (2013), before Season 2 (2017).
      final items = order.items;
      final s1 = items.indexWhere((i) => i is SimklTimelineMain && i.entry.id == 39687);
      final s2 = items.indexWhere((i) => i is SimklTimelineMain && i.entry.id == 439744);
      final recap = items.indexWhere((i) => i is SimklTimelineDetour && i.group.entries.any((e) => e.id == 49394));
      expect(s1 < recap && recap < s2, isTrue);
      expect(order.firstYear, 2013);
      expect(order.lastYear, 2024);
    });

    test('opened from a later season: the same order', () {
      final order = graph.orderFor(SimklKind.anime, focusId: 931899, now: DateTime(2026, 12, 31));
      expect(order.mainStory.first.id, 39687);
      expect(order.mainStory.length, 7);
    });

    test('before a release date: the title is coming up', () {
      final order = graph.orderFor(SimklKind.anime, now: DateTime(2022, 6, 1));
      final today = order.items.indexWhere((i) => i is SimklTimelineToday);
      expect(today, greaterThan(0));
      final after = order.items.sublist(today + 1);
      expect(after.any((i) => i is SimklTimelineMain && i.entry.id == 1883416), isTrue);
    });
  });

  group('movie collection', () {
    test('TMDB parts in release order, mapped to Simkl through its franchises', () async {
      final simkl = FakeRelationsSimkl();
      final tmdb = FakeTmdb();
      final service = relationsService(simkl, tmdb: tmdb);
      final graph = (await service.load(55302, SimklKind.movie))!;
      expect(graph.source, SimklFranchiseSource.collection);
      final order = graph.orderFor(SimklKind.movie, now: DateTime(2026, 12, 31));
      expect([for (final e in order.mainStory) e.tmdbId], [1726, 10138, 68721]);
      expect(order.mainStory.first.simklId, 55302);
      expect([for (final e in order.mainStory) e.simklId], [55302, 63500, 149878]);
      expect(simkl.calls, ['movie:55302'], reason: 'the parts are not asked to Simkl');
      expect(tmdb.asks, 1);
    });
  });

  group('show franchise', () {
    test("a show's Simkl franchise in release order", () async {
      final graph = (await relationsService(FakeRelationsSimkl()).load(11121, SimklKind.tv))!;
      expect(graph.source, SimklFranchiseSource.franchise);
      final order = graph.orderFor(SimklKind.tv, now: DateTime(2026, 12, 31));
      expect([for (final e in order.mainStory) e.simklId], [11121, 46614]);
    });
  });

  test('relation words are snake case', () {
    expect(simklRelationWord('alternative setting'), 'alternative_setting');
    expect(simklRelationWord('Spin-off'), 'spin_off');
    expect(simklRelationWord(null), 'other');
  });
}
