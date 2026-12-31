import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/data/services/api/Jikan/jikan_anime_episode.dart';
import 'package:mywatchlist/data/services/api/MAL/scrapper/episodes_page.dart';
import 'package:mywatchlist/data/cache/session_memo.dart';

void main() {
  group('SessionMemo', () {
    var now = DateTime(2026, 12, 10, 12);
    SessionMemo<String> memo({bool Function(String)? isComplete, int max = 40}) => SessionMemo<String>(
        keepFor: const Duration(minutes: 10), maxEntries: max, isComplete: isComplete, clock: () => now);
    setUp(() => now = DateTime(2026, 12, 10, 12));

    test('an answer is kept until it is old', () async {
      final m = memo();
      var loads = 0;
      Future<String> load() async => 'v${++loads}';
      expect(await m.get('a', load), 'v1');
      expect(await m.get('a', load), 'v1');
      now = now.add(const Duration(minutes: 9));
      expect(await m.get('a', load), 'v1');
      now = now.add(const Duration(minutes: 2));
      expect(await m.get('a', load), 'v2');
    });

    test('a failure is not kept: only that key asks again', () async {
      final m = memo();
      var fail = true;
      var loads = 0;
      await m.get('ok', () async => 'fine');
      await expectLater(m.get('bad', () async {
        loads++;
        if (fail) throw Exception('MAL did not answer');
        return 'late';
      }), throwsException);
      fail = false;
      expect(await m.get('bad', () async {
        loads++;
        return 'late';
      }), 'late');
      expect(loads, 2);
      expect(await m.get('ok', () async => 'again'), 'fine');
    });

    test('an incomplete answer is shown but not kept', () async {
      final m = memo(isComplete: (v) => v.isNotEmpty);
      var loads = 0;
      expect(await m.get('a', () async => ++loads == 1 ? '' : 'full'), '');
      expect(await m.get('a', () async => ++loads == 1 ? '' : 'full'), 'full');
      expect(await m.get('a', () async => 'other'), 'full');
    });

    test('callers at once share one load; force skips the kept answer', () async {
      final m = memo();
      var loads = 0;
      Future<String> load() async {
        loads++;
        await Future<void>.delayed(const Duration(milliseconds: 5));
        return 'v$loads';
      }

      final both = await Future.wait([m.get('a', load), m.get('a', load)]);
      expect(both, ['v1', 'v1']);
      expect(loads, 1);
      expect(await m.get('a', load, force: true), 'v2');
      expect(await m.get('a', load), 'v2');
    });

    test('a load started before clear does not keep its answer', () async {
      final m = memo();
      final running = m.get('a', () async {
        await Future<void>.delayed(const Duration(milliseconds: 5));
        return 'old account';
      });
      SessionMemo.clearAll();
      expect(await running, 'old account');
      expect(m.peek('a'), isNull);
    });

    test('the oldest entries go past maxEntries', () async {
      final m = memo(max: 2);
      for (final k in ['a', 'b', 'c']) {
        await m.get(k, () async => k);
      }
      expect(m.keptCount, 2);
      expect(m.peek('a'), isNull);
      expect(m.peek('c'), 'c');
    });
  });

  group('episodes', () {
    final body = File('test/units/mal-episodes/episode_list.html').readAsStringSync();
    tearDown(MalEpisodesPage.reset);

    void sources(void Function() onMal, void Function() onJikan) {
      MalEpisodesPage.parseInline = true;
      MalEpisodesPage.fetch = (_) async {
        onMal();
        await Future<void>.delayed(const Duration(milliseconds: 5));
        return body;
      };
      MalEpisodesPage.jikanPage = (a, b) async {
        onJikan();
        await Future<void>.delayed(const Duration(milliseconds: 5));
        return [
          AnimeEpisode(malId: 1, title: 'One', filler: false, recap: false),
          AnimeEpisode(malId: 2, title: 'Two', filler: true, recap: false),
        ];
      };
    }

    test('the title and the list asked together read Tenrai/Jikan once and skip MAL HTML', () async {
      var mal = 0, jikan = 0;
      sources(() => mal++, () => jikan++);
      final pages = await Future.wait([
        MalEpisodesPage.load(1, flags: false),
        MalEpisodesPage.load(1),
      ]);
      expect((mal, jikan), (0, 1));
      expect(pages[1].episodes[1].filler, isTrue);
      await MalEpisodesPage.load(1);
      expect((mal, jikan), (0, 1));
    });

    test('the title asked while the list loads joins it', () async {
      var mal = 0, jikan = 0;
      sources(() => mal++, () => jikan++);
      await Future.wait([MalEpisodesPage.load(1), MalEpisodesPage.load(1, flags: false)]);
      expect((mal, jikan), (0, 1));
    });

    test('a failed title load lets the list load on its own', () async {
      var mal = 0, jikan = 0;
      MalEpisodesPage.parseInline = true;
      MalEpisodesPage.fetch = (_) async {
        mal++;
        await Future<void>.delayed(const Duration(milliseconds: 5));
        if (mal == 1) throw Exception('MAL did not answer');
        return body;
      };
      MalEpisodesPage.jikanPage = (a, b) async {
        jikan++;
        if (jikan == 1) throw Exception('Jikan did not answer');
        return [
          AnimeEpisode(malId: 1, title: 'One', filler: false, recap: false),
          AnimeEpisode(malId: 2, title: 'Two', filler: true, recap: false),
        ];
      };
      final title = MalEpisodesPage.load(1, flags: false);
      final list = MalEpisodesPage.load(1);
      await expectLater(title, throwsA(anything));
      expect((await list).episodes[1].filler, isTrue);
    });
  });
}
