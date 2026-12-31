import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/data/services/api/relations/mal_relations_service.dart';

class _MemoryGraphStore implements MalRelationsGraphStore {
  final Map<String, Map<String, dynamic>> data = {};
  int reads = 0;
  int writes = 0;

  @override
  Future<Map<String, dynamic>?> read(
    String category,
    int malId,
    Duration maxAge,
  ) async {
    reads++;
    return data['$category:$malId'];
  }

  @override
  Future<void> write(
    String category,
    int malId,
    Map<String, dynamic> json,
  ) async {
    writes++;
    data['$category:$malId'] = json;
  }
}

void main() {
  group('MalRelationsService (master MAL API walk strategy)', () {
    test('walks MAL related_anime, keeps newly announced S3, follows other only from root, skips character, and caches siblings', () async {
      final fetched = <int>[];
      final catalog = <int, Map<String, dynamic>>{
        57181: {
          'id': 57181,
          'title': 'Ao no Hako',
          'alternative_titles': {'en': 'Blue Box', 'ja': 'アオのハコ'},
          'main_picture': {'large': 'https://cdn.myanimelist.net/s1.jpg'},
          'mean': 8.32,
          'media_type': 'ona',
          'status': 'finished_airing',
          'start_date': '2024-10-03',
          'start_season': {'year': 2024, 'season': 'fall'},
          'num_episodes': 25,
          'average_episode_duration': 1440,
          'related_anime': [
            {
              'node': {'id': 61323, 'title': 'Ao no Hako Season 2'},
              'relation_type': 'sequel',
            },
            {
              'node': {'id': 60356, 'title': 'Teenage Blue'},
              'relation_type': 'other',
            },
            {
              'node': {'id': 99999, 'title': 'Crossover Cameo'},
              'relation_type': 'character',
            },
          ],
          'related_manga': [
            {
              'node': {
                'id': 135545,
                'title': 'Ao no Hako',
                'main_picture': {'large': 'https://cdn.myanimelist.net/manga.jpg'},
              },
              'relation_type': 'adaptation',
            },
          ],
        },
        61323: {
          'id': 61323,
          'title': 'Ao no Hako Season 2',
          'media_type': 'tv',
          'status': 'finished_airing',
          'start_date': '2026-10-02',
          'start_season': {'year': 2026, 'season': 'fall'},
          'num_episodes': 12,
          'average_episode_duration': 1440,
          'related_anime': [
            {
              'node': {'id': 57181, 'title': 'Ao no Hako'},
              'relation_type': 'prequel',
            },
            {
              'node': {'id': 65973, 'title': 'Ao no Hako Season 3'},
              'relation_type': 'sequel',
            },
            {
              'node': {'id': 88888, 'title': 'Unrelated Second-Hop Other'},
              'relation_type': 'other',
            },
          ],
        },
        65973: {
          'id': 65973,
          'title': 'Ao no Hako Season 3',
          'media_type': 'tv',
          'status': 'not_yet_aired',
          'related_anime': [
            {
              'node': {'id': 61323, 'title': 'Ao no Hako Season 2'},
              'relation_type': 'prequel',
            },
          ],
        },
        60356: {
          'id': 60356,
          'title': 'Teenage Blue',
          'media_type': 'music',
          'status': 'finished_airing',
          'start_date': '2024-11-01',
          'related_anime': [
            {
              'node': {'id': 57181, 'title': 'Ao no Hako'},
              'relation_type': 'other',
            },
          ],
        },
      };

      final store = _MemoryGraphStore();
      final service = MalRelationsService(
        fetch: (id, category) async {
          expect(category, 'anime');
          fetched.add(id);
          final item = catalog[id];
          return item != null ? MalGraphFetch.ok(item) : const MalGraphFetch.failed();
        },
        store: store,
        clock: () => DateTime(2026, 12, 27),
      );

      final timeline = await service.load(malId: 57181, category: 'anime');
      expect(timeline, isNotNull);
      expect(
        timeline!.mainStory.map((e) => e.title),
        ['Ao no Hako', 'Ao no Hako Season 2', 'Ao no Hako Season 3'],
      );
      expect(timeline.mainStory.first.titleEnglish, 'Blue Box');
      expect(timeline.mainStory.first.duration, 24);
      expect(timeline.mainStory.first.averageScore, 83);
      expect(timeline.mainStory.last.malId, 65973);
      expect(timeline.hasUpcoming, isTrue);
      // Music video included as a detour (not main story); character and 2nd-hop other never fetched.
      expect(fetched, isNot(contains(99999)));
      expect(fetched, isNot(contains(88888)));
      final musicEntry = timeline.entryForMalId(60356);
      expect(musicEntry, isNotNull);
      expect(musicEntry!.format, 'MUSIC');
      expect(musicEntry.isMainStory, isFalse);
      // Cross-media manga captured.
      expect(timeline.crossMedia, hasLength(1));
      expect(timeline.crossMedia.first.malId, 135545);
      expect(timeline.crossMedia.first.category, 'manga');

      // Sibling lookup (including newly announced S3 65973) hits session cache with zero extra fetches.
      final fetchedBefore = fetched.length;
      final s3Timeline = service.peek(malId: 65973, category: 'anime');
      expect(s3Timeline, isNotNull);
      expect(s3Timeline!.rootMalId, 65973);
      expect(fetched.length, fetchedBefore);

      // Disk cache persisted complete graph and restores after session clear.
      expect(store.writes, 1);
      service.clearCache();
      expect(service.peek(malId: 57181, category: 'anime'), isNull);
      final restored = await service.load(malId: 57181, category: 'anime');
      expect(restored, isNotNull);
      expect(restored!.mainStory, hasLength(3));
      expect(fetched.length, fetchedBefore);
    });

    test('stops on HTTP 429 without caching partial graph', () async {
      final store = _MemoryGraphStore();
      var calls = 0;
      final service = MalRelationsService(
        fetch: (id, category) async {
          calls++;
          if (id == 1) {
            return MalGraphFetch.ok({
              'id': 1,
              'title': 'Part 1',
              'media_type': 'tv',
              'status': 'finished_airing',
              'start_date': '2020-01-01',
              'related_anime': [
                {
                  'node': {'id': 2, 'title': 'Part 2'},
                  'relation_type': 'sequel',
                },
              ],
            });
          }
          return const MalGraphFetch.rateLimited();
        },
        store: store,
        clock: () => DateTime(2026, 12, 27),
      );

      final timeline = await service.load(malId: 1, category: 'anime');
      expect(timeline, isNotNull);
      expect(timeline!.mainStory.map((e) => e.title), ['Part 1']);
      expect(store.writes, 0);
      expect(service.peek(malId: 1, category: 'anime'), isNull);
      expect(calls, 2);
    });

    test('walks MAL related_manga with chapters, volumes, and anime cross-media', () async {
      final store = _MemoryGraphStore();
      final service = MalRelationsService(
        fetch: (id, category) async {
          expect(category, 'manga');
          if (id == 135545) {
            return MalGraphFetch.ok({
              'id': 135545,
              'title': 'Ao no Hako',
              'media_type': 'manga',
              'status': 'finished',
              'start_date': '2021-04-12',
              'num_chapters': 251,
              'num_volumes': 24,
              'related_manga': [
                {
                  'node': {'id': 128694, 'title': 'Ao no Hako (One-shot)'},
                  'relation_type': 'alternative_version',
                },
              ],
              'related_anime': [
                {
                  'node': {'id': 57181, 'title': 'Ao no Hako'},
                  'relation_type': 'adaptation',
                },
              ],
            });
          }
          return MalGraphFetch.ok({
            'id': 128694,
            'title': 'Ao no Hako (One-shot)',
            'media_type': 'one_shot',
            'status': 'finished',
            'start_date': '2020-08-03',
            'num_chapters': 1,
            'related_manga': const [],
          });
        },
        store: store,
        clock: () => DateTime(2026, 12, 27),
      );

      final timeline = await service.load(malId: 135545, category: 'manga');
      expect(timeline, isNotNull);
      expect(timeline!.category, 'manga');
      expect(timeline.mainStory.single.chapters, 251);
      expect(timeline.mainStory.single.volumes, 24);
      expect(timeline.detourEntries.single.title, 'Ao no Hako (One-shot)');
      expect(timeline.crossMedia.single.malId, 57181);
      expect(timeline.crossMedia.single.category, 'anime');
    });

    test('loadDirectNeighbors fetches only root and direct 1-hop neighbors and full load reuses those raw items without refetching', () async {
      final fetchedIds = <int>[];
      final catalog = <int, Map<String, dynamic>>{
        1: {
          'id': 1,
          'title': 'Season 1',
          'media_type': 'tv',
          'status': 'finished_airing',
          'start_date': '2013-04-07',
          'related_anime': [
            {'node': {'id': 2, 'title': 'Season 2'}, 'relation_type': 'sequel'},
          ],
        },
        2: {
          'id': 2,
          'title': 'Season 2',
          'media_type': 'tv',
          'status': 'finished_airing',
          'start_date': '2017-04-01',
          'related_anime': [
            {'node': {'id': 1, 'title': 'Season 1'}, 'relation_type': 'prequel'},
            {'node': {'id': 3, 'title': 'Season 3'}, 'relation_type': 'sequel'},
            {'node': {'id': 20, 'title': 'Lost Girls'}, 'relation_type': 'spin_off'},
          ],
        },
        3: {
          'id': 3,
          'title': 'Season 3',
          'media_type': 'tv',
          'status': 'finished_airing',
          'start_date': '2018-07-23',
          'related_anime': [
            {'node': {'id': 2, 'title': 'Season 2'}, 'relation_type': 'prequel'},
            {'node': {'id': 4, 'title': 'Season 3 Part 2'}, 'relation_type': 'sequel'},
            {'node': {'id': 30, 'title': 'Season 3 Specials'}, 'relation_type': 'side_story'},
            {'node': {'id': 99, 'title': 'Crossover Cameo'}, 'relation_type': 'character'},
          ],
        },
        4: {
          'id': 4,
          'title': 'Season 3 Part 2',
          'media_type': 'tv',
          'status': 'finished_airing',
          'start_date': '2019-04-29',
          'related_anime': [
            {'node': {'id': 3, 'title': 'Season 3'}, 'relation_type': 'prequel'},
          ],
        },
        20: {
          'id': 20,
          'title': 'Lost Girls',
          'media_type': 'ova',
          'status': 'finished_airing',
          'start_date': '2017-12-08',
          'related_anime': const [],
        },
        30: {
          'id': 30,
          'title': 'Season 3 Specials',
          'media_type': 'special',
          'status': 'finished_airing',
          'start_date': '2018-10-17',
          'related_anime': const [],
        },
      };

      final store = _MemoryGraphStore();
      final service = MalRelationsService(
        fetch: (id, category) async {
          fetchedIds.add(id);
          final item = catalog[id];
          return item != null ? MalGraphFetch.ok(item) : const MalGraphFetch.failed();
        },
        store: store,
        clock: () => DateTime(2026, 12, 27),
      );

      // Fast 1-hop load around Season 3 fetches ONLY 3 + its direct neighbors
      // (2, 4, 30) — never 2nd-hop entries (1, 20) or character links (99).
      final localTimeline = await service.loadDirectNeighbors(malId: 3, category: 'anime');
      expect(localTimeline, isNotNull);
      expect(
        localTimeline!.mainStory.map((e) => e.title),
        ['Season 2', 'Season 3', 'Season 3 Part 2'],
      );
      expect(localTimeline.detourEntries.map((e) => e.title), ['Season 3 Specials']);
      expect(fetchedIds, unorderedEquals([3, 2, 4, 30]));
      expect(service.hasFullCached(malId: 3, category: 'anime'), isFalse);
      expect(store.writes, 0);

      // Opening full Watch Order reuses cached raw items 3, 2, 4, 30 and ONLY
      // fetches the remaining franchise entries (1, 20).
      fetchedIds.clear();
      final fullTimeline = await service.load(malId: 3, category: 'anime');
      expect(fullTimeline, isNotNull);
      expect(
        fullTimeline!.mainStory.map((e) => e.title),
        ['Season 1', 'Season 2', 'Season 3', 'Season 3 Part 2'],
      );
      expect(
        fullTimeline.detourEntries.map((e) => e.title),
        unorderedEquals(['Lost Girls', 'Season 3 Specials']),
      );
      expect(fetchedIds, unorderedEquals([1, 20]));
      expect(service.hasFullCached(malId: 3, category: 'anime'), isTrue);
      expect(store.writes, 1);
    });
  });
}
