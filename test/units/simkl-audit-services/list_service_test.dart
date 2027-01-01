import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_client.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_detail_models.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_list_service.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

import 'fakes.dart';

Map<String, dynamic> _activities(String all) => {
      'tv_shows': {'all': all, 'removed_from_list': 'r0'},
      'anime': {'all': all, 'removed_from_list': 'r0'},
      'movies': {'all': all, 'removed_from_list': 'r0'},
    };

void main() {
  group('S1 a write during a refresh', () {
    test('the next read pulls the change instead of serving the pre-write list', () async {
      var watched = 3;
      var hold = Completer<void>();
      final server = FakeSimklServer((r) async {
        if (r.path == '/sync/activities') {
          await hold.future;
          return _activities('t1');
        }
        if (r.path == '/sync/all-items/anime') {
          return {
            'anime': [listItem(1, 'watching', watched: watched)],
          };
        }
        return {'ok': true};
      });
      final service = SimklListService(client: server.client, owner: () => 'me');
      final first = service.anime();
      await Future<void>.delayed(Duration.zero);
      // The user saves while the refresh waits on the activities check.
      watched = 4;
      await service.save(const ListEntryView(id: 1, category: 'anime', title: 'T', status: ListEntryStatus.current));
      final second = service.anime();
      expect(identical(first, second), isFalse, reason: 'a read after the write does not join the old refresh');
      hold.complete();
      await first;
      final after = await second;
      expect(after.single.progress, 4);
      expect(server.count('/sync/add-to-list'), 1, reason: 'the write is sent once');
    });

    test('a removal during a refresh makes the next read download the whole list', () async {
      var hold = Completer<void>();
      var items = [listItem(1, 'watching'), listItem(2, 'plantowatch')];
      final server = FakeSimklServer((r) async {
        if (r.path == '/sync/activities') {
          await hold.future;
          return _activities('t1');
        }
        if (r.path == '/sync/all-items/anime') return {'anime': items};
        return {'ok': true};
      });
      final service = SimklListService(client: server.client, owner: () => 'me');
      final first = service.anime();
      await Future<void>.delayed(Duration.zero);
      items = [listItem(2, 'plantowatch')];
      await service.remove(const ListEntryView(id: 1, category: 'anime', title: 'T'));
      hold.complete();
      await first;
      final after = await service.anime();
      expect(after.map((e) => e.id), [2]);
      expect(service.fullPulls, 2);
      expect(server.count('/sync/remove-from-list'), 1);
    });
  });

  group('S3 shared activities', () {
    test('the three kind lists read together send one activities request', () async {
      final server = FakeSimklServer((r) {
        if (r.path == '/sync/activities') return _activities('t1');
        if (r.path.startsWith('/sync/all-items/')) return <String, dynamic>{};
        return null;
      });
      final lists = [
        for (final k in SimklKind.values) SimklListService(kind: k, client: server.client, owner: () => 'me'),
      ];
      await Future.wait([for (final l in lists) l.entries()]);
      expect(server.count('/sync/activities'), 1);
      // A write asks again.
      lists.first.invalidate();
      await Future.wait([for (final l in lists) l.entries(force: true)]);
      expect(server.count('/sync/activities'), 2);
    });

    test('another client never reuses the answer', () async {
      FakeSimklServer make() => FakeSimklServer((r) => r.path == '/sync/activities' ? _activities('t1') : <String, dynamic>{});
      final a = make();
      final b = make();
      await Future.wait([
        SimklListService(client: a.client, owner: () => 'me').entries(),
        SimklListService(kind: SimklKind.tv, client: b.client, owner: () => 'me').entries(),
      ]);
      expect(a.count('/sync/activities'), 1);
      expect(b.count('/sync/activities'), 1);
    });
  });

  group('S10 S11 check-in', () {
    test('a check-in is sent once, not marked replayable, with a deadline', () async {
      final server = FakeSimklServer((r) => {'ok': true});
      final service = SimklListService(client: server.client, owner: () => 'me');
      await service.checkIn(simklId: 1, title: 'T', episode: 2);
      final sent = server.seen.single;
      expect(sent.path, '/scrobble/checkin');
      expect(sent.idempotent, isFalse);
      expect(sent.timeout, SimklClient.authPostTimeout);
    });

    test('list writes stay replayable and reads carry a deadline', () async {
      final server = FakeSimklServer((r) => {'ok': true});
      final service = SimklListService(client: server.client, owner: () => 'me');
      await service.save(const ListEntryView(id: 1, category: 'anime', title: 'T'));
      expect(server.seen.single.idempotent, isTrue);
      await server.client.getAuth('/sync/activities');
      expect(server.seen.last.timeout, SimklClient.authGetTimeout);
    });

    test("Simkl's RATE_LIMIT answer is the lock", () async {
      final server = FakeSimklServer((r) => '{"error":"RATE_LIMIT"}', status: (_) => 400);
      final service = SimklListService(client: server.client, owner: () => 'me');
      await expectLater(
        service.checkIn(simklId: 1, title: 'T', episode: 2),
        throwsA(isA<SimklCheckInTooSoon>()),
      );
    });

    test('the lock is shared by the lists of every kind', () async {
      final server = FakeSimklServer((r) => {'ok': true});
      await SimklListService(kind: SimklKind.tv, client: server.client, owner: () => 'me')
          .checkIn(simklId: 1, title: 'T', episode: 1, season: 1);
      await expectLater(
        SimklListService(client: server.client, owner: () => 'me').checkIn(simklId: 2, title: 'A', episode: 1),
        throwsA(isA<SimklCheckInTooSoon>()),
      );
      expect(server.count('/scrobble/checkin'), 1);
    });
  });

  group('S15 show progress', () {
    test('an episode list shorter than the target sends nothing', () async {
      final server = FakeSimklServer((r) => {'ok': true});
      final service = SimklListService(
        kind: SimklKind.tv,
        client: server.client,
        owner: () => 'me',
        episodes: (_) async => [
          for (var n = 1; n <= 3; n++) SimklEpisode(title: 'E$n', season: 1, number: n, isSpecial: false, aired: true),
        ],
      );
      const entry = ListEntryView(id: 5, category: 'tv', title: 'S', status: ListEntryStatus.current, progress: 3, total: 10);
      await expectLater(service.step(entry, 1), throwsA(isA<SimklEpisodesMissing>()));
      expect(server.seen, isEmpty);
    });
  });

  group('S9 list parsed off the UI isolate', () {
    test('a large list answer is decoded and parsed in one step', () async {
      final items = [for (var i = 1; i <= 400; i++) listItem(i, i.isEven ? 'watching' : 'plantowatch', watched: 1)];
      final server = FakeSimklServer((r) {
        if (r.path == '/sync/activities') return _activities('t1');
        if (r.path == '/sync/all-items/anime') return {'anime': items};
        return null;
      });
      final service = SimklListService(client: server.client, owner: () => 'me');
      final list = await service.anime();
      expect(list, hasLength(400));
      expect(list.where((e) => e.status == ListEntryStatus.current), hasLength(200));
    });
  });
}
