import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/data/db/app_database.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_disk_cache.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_graphql.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_service.dart';
import 'package:mywatchlist/widgets/Anilist/anilist_user_list_adapter.dart';
import 'package:mywatchlist/widgets/common/list_sort_filter.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:mywatchlist/widgets/user/list/list_query.dart' show ListSortKeys;
import 'package:mywatchlist/widgets/user/list/user_list_controller.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../helpers/no_network.dart';

// Fakes only: AniList is answered in memory, the database is an in-memory SQLite one; nothing
// reaches AniList and no account is read or written.

http.Response _ok(Map<String, dynamic> data) => http.Response.bytes(
    utf8.encode(jsonEncode({'data': data})), 200,
    headers: {'content-type': 'application/json; charset=utf-8'});

Map<String, dynamic> _media(int id, {String status = 'FINISHED'}) => {
      'id': id,
      'idMal': id,
      'type': 'ANIME',
      'format': 'TV',
      'status': status,
      'episodes': 12,
      'duration': 24,
      'genres': ['Drama', 'Action'],
      'weightedScore': 80,
      'popularity': 10,
      'isAdult': false,
      'title': {'romaji': 'Title $id', 'english': 'English $id', 'native': 'タイトル$id'},
      'synonyms': ['Other $id'],
      'coverImage': {'large': 'https://x/$id.jpg', 'extraLarge': 'https://x/xl/$id.jpg'},
      'bannerImage': 'https://x/banner/$id.jpg',
      'nextAiringEpisode': null,
      'startDate': {'year': 2020, 'month': 1, 'day': null},
    };

Map<String, dynamic> _entry(int id, {int progress = 3, int updatedAt = 1700000000, String notes = ''}) => {
      'id': 900 + id,
      'status': id.isEven ? 'COMPLETED' : 'CURRENT',
      'progress': progress,
      'progressVolumes': 0,
      'repeat': 0,
      'priority': 0,
      'private': false,
      'notes': notes,
      'hiddenFromStatusLists': false,
      'updatedAt': updatedAt,
      'createdAt': 1690000000,
      'scoreRaw': 70,
      'score': 7,
      'customLists': [],
      'advancedScores': {},
      'startedAt': {'year': 2021, 'month': 2, 'day': 3},
      'completedAt': {'year': null, 'month': null, 'day': null},
      'media': _media(id),
    };

/// AniList answering the list reads: the whole list, or what changed ([changed]) with the
/// account's entry count. [sent] logs every query.
class _FakeAnilist {
  _FakeAnilist({required this.entries});

  List<Map<String, dynamic>> entries;
  List<Map<String, dynamic>> changed = const [];
  final List<String> sent = [];

  int get fullReads => sent.where((q) => q.contains('MediaListCollection')).length;
  int get deltaReads => sent.where((q) => q.contains('UPDATED_TIME_DESC')).length;

  late final AnilistGraphql client = AnilistGraphql(sender: (body, {required auth}) async {
    final query = (jsonDecode(body) as Map)['query'] as String;
    sent.add(query);
    final stats = {
      'statistics': {
        'anime': {'count': entries.length},
      },
    };
    if (query.contains('MediaListCollection')) {
      return _ok({
        'MediaListCollection': {
          'hasNextChunk': false,
          'user': {'mediaListOptions': {'scoreFormat': 'POINT_100'}},
          'lists': [
            {'entries': entries},
          ],
        },
        'stats': stats,
      });
    }
    if (query.contains('UPDATED_TIME_DESC')) {
      return _ok({
        'changed': {
          'pageInfo': {'hasNextPage': false},
          'mediaList': changed,
        },
        'user': {'mediaListOptions': {'scoreFormat': 'POINT_100'}, ...stats},
      });
    }
    throw StateError('unexpected query');
  });
}

/// What a row shows, to compare two reads of the same list.
String _shown(ListEntryView e) => [
      e.id, e.title, e.otherTitles.join('/'), e.status, e.progress, e.score, e.total,
      e.imageUrl, e.largeImageUrl, e.genres.join('/'), e.releaseStart, e.listStartDate,
      e.listFinishDate, e.updatedAt, e.episodeSeconds, e.meanScore,
    ].join('|');

void main() {
  setUpAll(() {
    forbidNetwork();
    sqfliteFfiInit();
  });

  late AppDatabase db;
  late DateTime now;
  late AnilistDiskCache disk;

  setUp(() async {
    db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
    now = DateTime(2027, 1, 1, 12);
    disk = AnilistDiskCache(cache: QueryCache(database: db, clock: () => now), clock: () => now);
  });

  tearDown(() async {
    await AnilistDiskCache.flush();
    await db.close();
  });

  /// A new process: nothing in memory, the same database.
  AnilistListService lists(_FakeAnilist api) => AnilistListService(
        client: api.client,
        owner: () => 'me',
        titleLang: () => 'ro',
        clock: () => now,
        disk: disk,
      );

  final key = AnilistListService.diskKey('me', 'anime');

  /// The saved list's rows: cache key → payload size in bytes.
  Future<Map<String, int>> savedRows() async {
    final rows = await db.raw.query('query_cache',
        columns: ['cache_key', 'byte_size'], where: 'cache_key LIKE ?', whereArgs: ['al:$key%']);
    return {for (final r in rows) r['cache_key'] as String: r['byte_size'] as int};
  }

  Future<String?> payloadOf(String rowKey) async {
    final rows = await db.raw.query('query_cache', where: 'cache_key = ?', whereArgs: ['al:$rowKey']);
    return rows.isEmpty ? null : rows.first['payload'] as String;
  }

  group('coming back to the list', () {
    UserListTabController tab(AnilistUserListAdapter adapter, {ListEntryStatus? status}) =>
        UserListTabController(
          adapter: adapter,
          category: 'anime',
          status: status,
          settings: ListViewSettings(sortKey: ListSortKeys.updated, direction: SortDirection.descending),
        );

    Future<void> open(UserListTabController c) async {
      c.activate();
      await c.refresh();
    }

    test('a second first-page read sends nothing within keepFor, one small delta after', () async {
      final api = _FakeAnilist(entries: [_entry(1), _entry(2), _entry(3)]);
      final service = lists(api);
      final adapter = AnilistUserListAdapter(service: service, clock: () => now);

      final first = tab(adapter);
      await open(first);
      await service.settled;
      expect(first.loaded, hasLength(3));
      expect(api.sent, hasLength(1));
      expect(api.fullReads, 1);

      // The user comes back to the My List tab (another tab, a new list page).
      now = now.add(const Duration(seconds: 20));
      final again = tab(adapter);
      await open(again);
      await open(tab(adapter, status: ListEntryStatus.current));
      expect(again.loaded, hasLength(3));
      expect(api.sent, hasLength(1), reason: 'within keepFor: no request at all');

      // Later in the session: the kept list is brought up to date with one small request.
      now = now.add(const Duration(minutes: 5));
      api.changed = [_entry(1, progress: 9, updatedAt: 1700000900)];
      final later = tab(adapter);
      await open(later);
      await service.settled;
      expect(api.fullReads, 1, reason: 'never the whole list');
      expect(api.deltaReads, 1);
      expect(later.loaded.firstWhere((e) => e.id == 1).progress, 9);
    });

    test('a pull to refresh still reads the whole list', () async {
      final api = _FakeAnilist(entries: [_entry(1)]);
      final service = lists(api);
      final adapter = AnilistUserListAdapter(service: service, clock: () => now);
      final c = tab(adapter);
      await open(c);
      expect(api.fullReads, 1);

      api.entries = [_entry(1), _entry(3)];
      await c.pullToRefresh();
      expect(api.fullReads, 2);
      expect(c.loaded.map((e) => e.id), unorderedEquals([1, 3]));

      // Only the pull forces: the next quiet reload reads the kept list.
      await c.refresh(quiet: true);
      expect(api.fullReads, 2);
    });
  });

  group('saved list in parts', () {
    test('a 3000-entry list is saved in several rows under the limit and read back identical',
        () async {
      final api = _FakeAnilist(entries: [for (var i = 1; i <= 3000; i++) _entry(i)]);
      final first = lists(api);
      final loaded = await first.all('anime');
      await first.settled;

      final rows = await savedRows();
      expect(rows.length, greaterThanOrEqualTo(11), reason: 'a header and 10 parts of 300');
      for (final size in rows.values) {
        expect(size, lessThanOrEqualTo(AnilistListService.chunkBytes));
      }
      // Trimmed: no banner, no null fields.
      final part = (await payloadOf(AnilistListService.chunkKey(key, 0)))!;
      expect(part, isNot(contains('bannerImage')));
      expect(part, isNot(contains('null')));

      now = now.add(const Duration(seconds: 30));
      final restart = _FakeAnilist(entries: const []);
      final back = await lists(restart).all('anime');
      expect(restart.sent, isEmpty);
      expect([for (final e in back) _shown(e)], [for (final e in loaded) _shown(e)]);
    });

    test('long entries are cut by size, each row under the limit', () async {
      final notes = 'n' * 3000;
      final api = _FakeAnilist(entries: [for (var i = 1; i <= 3000; i++) _entry(i, notes: notes)]);
      final first = lists(api);
      await first.all('anime');
      await first.settled;
      final rows = await savedRows();
      // 3000 entries of ~4 KB: more parts than 300 per row would give.
      expect(rows.length, greaterThan(11));
      for (final size in rows.values) {
        expect(size, lessThanOrEqualTo(AnilistListService.chunkBytes));
      }
      now = now.add(const Duration(seconds: 30));
      final restart = _FakeAnilist(entries: const []);
      final back = await lists(restart).all('anime');
      expect(restart.sent, isEmpty);
      expect(back, hasLength(3000));
    });

    test('a shorter list deletes the parts it no longer uses', () async {
      final api = _FakeAnilist(entries: [for (var i = 1; i <= 1000; i++) _entry(i)]);
      final service = lists(api);
      await service.all('anime');
      await service.settled;
      expect((await savedRows()).length, 5);

      api.entries = [_entry(1), _entry(2)];
      await service.all('anime', force: true);
      await service.settled;
      expect((await savedRows()).keys, unorderedEquals(['al:$key', 'al:${AnilistListService.chunkKey(key, 0)}']));
    });

    test('an old single-row save is read once, then saved in parts', () async {
      await disk.write(
        key,
        {
          'v': 1,
          'owner': 'me',
          'fullAt': now.millisecondsSinceEpoch,
          'count': 2,
          'options': {'scoreFormat': 'POINT_100'},
          'entries': [_entry(1), _entry(2)],
        },
        maxAge: const Duration(minutes: 1),
      );
      await AnilistDiskCache.flush();

      final api = _FakeAnilist(entries: const []);
      final service = lists(api);
      final shown = await service.all('anime');
      expect(shown.map((e) => e.id), unorderedEquals([1, 2]));
      expect(api.sent, isEmpty);
      await service.settled;

      final header = jsonDecode((await payloadOf(key))!) as Map;
      expect(header['v'], 2);
      expect(header['chunks'], 1);
      expect(header.containsKey('entries'), isFalse);
      expect(await payloadOf(AnilistListService.chunkKey(key, 0)), isNotNull);

      // Keeps its age: still within the minute, the next start sends nothing either.
      now = now.add(const Duration(seconds: 20));
      final restart = _FakeAnilist(entries: const []);
      final again = await lists(restart).all('anime');
      expect(again.map((e) => e.id), unorderedEquals([1, 2]));
      expect(restart.sent, isEmpty);
    });

    test('a missing part means a whole read, not a crash', () async {
      final api = _FakeAnilist(entries: [for (var i = 1; i <= 700; i++) _entry(i)]);
      final first = lists(api);
      await first.all('anime');
      await first.settled;
      await db.raw.delete('query_cache',
          where: 'cache_key = ?', whereArgs: ['al:${AnilistListService.chunkKey(key, 1)}']);

      now = now.add(const Duration(seconds: 20));
      final restart = _FakeAnilist(entries: [for (var i = 1; i <= 700; i++) _entry(i)]);
      final shown = await lists(restart).all('anime');
      expect(shown, hasLength(700));
      expect(restart.fullReads, 1);
    });

    test('a part of another write means a whole read', () async {
      final api = _FakeAnilist(entries: [for (var i = 1; i <= 400; i++) _entry(i)]);
      final first = lists(api);
      await first.all('anime');
      await first.settled;
      final part = (await payloadOf(AnilistListService.chunkKey(key, 0)))!;
      final other = jsonDecode(part) as Map<String, dynamic>..['id'] = 'older-write';
      await db.raw.update('query_cache', {'payload': jsonEncode(other)},
          where: 'cache_key = ?', whereArgs: ['al:${AnilistListService.chunkKey(key, 0)}']);

      final restart = _FakeAnilist(entries: [_entry(1)]);
      final shown = await lists(restart).all('anime');
      expect(shown.map((e) => e.id), [1]);
      expect(restart.fullReads, 1);
    });
  });
}
