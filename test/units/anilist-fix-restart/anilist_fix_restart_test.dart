import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/data/db/app_database.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_discover_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_disk_cache.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_feeds_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_graphql.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_service.dart';
import 'package:mywatchlist/widgets/Anilist/anilist_home_sections.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../helpers/no_network.dart';

// Fakes only: AniList is answered in memory, the database is an in-memory SQLite one shared
// by the "launches" (a new service = a new process); nothing reaches AniList.

http.Response _ok(Map<String, dynamic> data) => http.Response(jsonEncode({'data': data}), 200);

Map<String, dynamic> _media(int id, {String status = 'RELEASING'}) => {
      'id': id,
      'idMal': id,
      'type': 'ANIME',
      'format': 'TV',
      'status': status,
      'episodes': 12,
      'duration': 24,
      'title': {'romaji': 'Title $id'},
      'coverImage': {'large': 'https://x/$id.jpg'},
    };

Map<String, dynamic> _entry(int id, {int progress = 3, int updatedAt = 1700000000}) => {
      'id': 900 + id,
      'status': 'CURRENT',
      'progress': progress,
      'progressVolumes': 0,
      'repeat': 0,
      'priority': 0,
      'private': false,
      'notes': '',
      'hiddenFromStatusLists': false,
      'updatedAt': updatedAt,
      'createdAt': 1690000000,
      'scoreRaw': 70,
      'score': 7,
      'customLists': [],
      'advancedScores': {},
      'media': _media(id),
    };

/// AniList answering the Viewer, the whole list and the changes; [sent] logs every query.
class _FakeAnilist {
  _FakeAnilist({required this.entries, this.changed = const []});

  final List<Map<String, dynamic>> entries;
  final List<Map<String, dynamic>> changed;
  final List<String> sent = [];

  int get fullReads => sent.where((q) => q.contains('MediaListCollection')).length;
  int get deltaReads => sent.where((q) => q.contains('UPDATED_TIME_DESC')).length;
  int get viewerReads => sent.where((q) => q.contains('Viewer')).length;
  int get weekReads => sent.where((q) => q.contains('airingSchedules')).length;

  late final AnilistGraphql client = AnilistGraphql(sender: (body, {required auth}) async {
    final query = (jsonDecode(body) as Map)['query'] as String;
    sent.add(query);
    final stats = {
      'statistics': {
        'anime': {'count': entries.isEmpty ? 2 : entries.length},
      },
    };
    if (query.contains('Viewer')) {
      return _ok({
        'Viewer': {'id': 7, 'name': 'Sample_user01', 'unreadNotificationCount': 0},
      });
    }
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
        'airing0': {'media': [_media(1), _media(2)]},
      });
    }
    if (query.contains('airingSchedules')) {
      return _ok({
        'p0': {
          'airingSchedules': [
            {'episode': 4, 'airingAt': 1798804800, 'media': _media(2)},
          ],
        },
      });
    }
    return _ok({});
  });
}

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
    now = DateTime(2027, 1, 1, 14, 18, 55);
    disk = AnilistDiskCache(cache: QueryCache(database: db, clock: () => now), clock: () => now);
  });

  tearDown(() async {
    await AnilistDiskCache.flush();
    await db.close();
  });

  /// A new process: nothing in memory, the same database. [owner] is the account name the
  /// app holds (`UserAnilistV2.username`), read on every call as the real service does.
  AnilistListService launch(_FakeAnilist api, String? Function() owner) => AnilistListService(
        client: api.client,
        owner: owner,
        titleLang: () => 'ro',
        clock: () => now,
        disk: disk,
      );

  group('restart with a saved list', () {
    test('the reminders asking the list at startup send no whole read', () async {
      // Launch 1, empty device: the home reads the whole list and saves it.
      final first = _FakeAnilist(entries: [_entry(1), _entry(2)]);
      final one = launch(first, () => 'Sample_user01');
      await one.all('anime');
      // The reminders 5 s after the start share the read on the way.
      await one.airingCandidates();
      await one.settled;
      expect(first.fullReads, 1);

      // Launch 2, 25 s later: the home shows the saved list, then the reminders' startup
      // refresh (5 s after the start) asks the list for the airing titles.
      now = now.add(const Duration(seconds: 25));
      final second = _FakeAnilist(entries: [_entry(1), _entry(2)]);
      final two = launch(second, () => 'Sample_user01');
      expect([for (final e in await two.all('anime')) e.id], unorderedEquals([1, 2]));
      now = now.add(const Duration(seconds: 5));
      final candidates = await two.airingCandidates();
      expect([for (final c in candidates) c.malId], unorderedEquals([1, 2]));
      // Within the minute the saved list is kept for: nothing at all.
      expect(second.sent, isEmpty);
    });

    test('later, the reminders wait for the small refresh, never a whole read', () async {
      final first = _FakeAnilist(entries: [_entry(1), _entry(2)]);
      final one = launch(first, () => 'Sample_user01');
      await one.all('anime');
      await one.settled;

      now = now.add(const Duration(hours: 3));
      final second = _FakeAnilist(
        entries: [_entry(1), _entry(2)],
        changed: [_entry(1, progress: 8, updatedAt: 1700000900)],
      );
      final two = launch(second, () => 'Sample_user01');
      final candidates = await two.airingCandidates();
      expect(candidates, hasLength(2));
      expect(second.fullReads, 0);
      expect(second.deltaReads, 1);
      expect(second.sent, hasLength(1));
      // The reminders read the list brought up to date.
      expect(two.keptEntries('anime')!.firstWhere((e) => e.id == 1).progress, 8);
    });

    test('the account name unknown at the first read still finds the saved list', () async {
      final first = _FakeAnilist(entries: [_entry(1), _entry(2)]);
      final one = launch(first, () => 'Sample_user01');
      await one.all('anime');
      await one.settled;

      // Launch 2: the name is not known yet when the list is first asked (it is known a
      // moment later); the saved copy is shown, the name from the shared Viewer read.
      now = now.add(const Duration(seconds: 25));
      String? name;
      final second = _FakeAnilist(entries: [_entry(1), _entry(2)]);
      final two = launch(second, () => name);
      expect([for (final e in await two.all('anime')) e.id], unorderedEquals([1, 2]));
      expect(second.fullReads, 0);
      expect(second.viewerReads, 1);
      name = 'Sample_user01';
      await two.all('anime');
      expect(second.fullReads, 0);
    });
  });

  group('stable disk keys', () {
    test('the week part key is the same in every run and in any order', () {
      final start = DateTime(2027, 1, 1);
      // A fixed value: it cannot depend on a per-process hash seed.
      expect(anilistWeekPartKey(start, [1, 2, 3]), 'week:2027-1-1:3:3204b421');
      expect(anilistWeekPartKey(start, [3, 1, 2]), anilistWeekPartKey(start, [1, 2, 3]));
      expect(anilistWeekPartKey(start, [1, 2, 4]), isNot(anilistWeekPartKey(start, [1, 2, 3])));
      expect(AnilistDiskCache.stableIdsHash([12, 3]), isNot(AnilistDiskCache.stableIdsHash([1, 23])));
    });

    test('the week part is read back after a restart', () async {
      AnilistFeedsService feeds(_FakeAnilist api) => AnilistFeedsService(
            client: api.client,
            discover: AnilistDiscoverService(
                client: api.client, signedIn: () => false, appAdult: () => false, titleLang: () => 'ro'),
            signedIn: () => false,
            titleLang: () => 'ro',
            adultHint: () => false,
            clock: () => now,
            disk: disk,
          );
      final start = DateTime(2027, 1, 1);
      String build(bool adult) =>
          AnilistFeedsService.airingPart(start, start.add(const Duration(days: 7)), mediaIds: const [2, 1]);

      final first = _FakeAnilist(entries: const []);
      final one = feeds(first);
      addTearDown(one.dispose);
      await one.homePart(anilistWeekPartKey(start, [2, 1]), build);
      expect(first.weekReads, 1);
      await AnilistDiskCache.flush();

      now = now.add(const Duration(seconds: 25));
      final second = _FakeAnilist(entries: const []);
      final two = feeds(second);
      addTearDown(two.dispose);
      // The list came back in another order: the same key all the same.
      await two.homePart(anilistWeekPartKey(start, [1, 2]), build);
      expect(second.sent, isEmpty);
    });
  });
}
