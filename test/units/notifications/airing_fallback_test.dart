import 'package:flutter_test/flutter_test.dart';
import 'package:mwl_api/services/anilist_airing.dart';
import 'package:mwl_commons/mwl_commons.dart' show LiveChartEpisode;
import 'package:mywatchlist/ui/features/calendar/widgets/airing_schedule.dart';

void main() {
  final now = DateTime.utc(2026, 12, 8, 12);
  LiveChartEpisode lc(int malId, int episode, DateTime at) => LiveChartEpisode(
      timestamp: at.millisecondsSinceEpoch ~/ 1000, episode: episode, malId: malId);

  group('AniList source (backend)', () {
    test('keeps titles with a next episode, drops finished or paused ones', () {
      final parsed = AniListAiring.parse({
        'data': {
          'Page': {
            'media': [
              {'idMal': 21, 'title': {'romaji': 'ONE PIECE'}, 'nextAiringEpisode': {'episode': 1181, 'airingAt': 1798985760}},
              {'idMal': 59978, 'nextAiringEpisode': null},
              {'idMal': null, 'nextAiringEpisode': {'episode': 3, 'airingAt': 1798985760}},
            ],
          },
        },
      });
      expect(parsed, hasLength(1));
      expect(parsed.single.malId, 21);
      expect(parsed.single.episode, 1181);
      expect(parsed.single.airingAt, DateTime.utc(2027, 1, 3, 14, 16));
    });

    test('a broken answer gives nothing', () {
      expect(AniListAiring.parse(null), isEmpty);
      expect(AniListAiring.parse({'errors': []}), isEmpty);
    });
  });

  group('AiringSchedule fallback', () {
    test('asks only the titles LiveChart does not list, once per ttl', () async {
      final asked = <List<int>>[];
      final schedule = AiringSchedule(
        fetcher: ({required fromCache}) async => [lc(7, 5, now.add(const Duration(days: 1)))],
        nextFetcher: (ids) async {
          asked.add(ids);
          return [lc(21, 1181, DateTime.utc(2027, 1, 3, 14, 16))];
        },
      );
      await schedule.cover([7, 21, 59978], now: now);
      await schedule.cover([7, 21, 59978], now: now.add(const Duration(minutes: 5)));
      expect(asked, [
        [21, 59978],
      ]);
      expect(schedule.nextEpisode(21, now: now)?.episode, 1181);
      expect(schedule.nextEpisode(59978, now: now), isNull);
      expect(schedule.nextEpisode(7, now: now)?.episode, 5);
      expect(schedule.allEpisodes.map((e) => e.malId), [7, 21]);
      // The calendar keeps the LiveChart season only.
      expect(schedule.episodes.map((e) => e.malId), [7]);
    });

    test('a failure of the fallback guesses nothing and asks again later', () async {
      var calls = 0;
      final schedule = AiringSchedule(
        fetcher: ({required fromCache}) async => const [],
        nextFetcher: (ids) async {
          calls++;
          if (calls == 1) throw Exception('offline');
          return [lc(21, 1181, DateTime.utc(2027, 1, 3, 14, 16))];
        },
      );
      await schedule.cover([21], now: now);
      expect(schedule.nextEpisode(21, now: now), isNull);
      await schedule.cover([21], now: now);
      expect(schedule.nextEpisode(21, now: now)?.episode, 1181);
    });
  });
}
