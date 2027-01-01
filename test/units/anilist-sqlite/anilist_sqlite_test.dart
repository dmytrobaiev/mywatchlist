import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/data/db/app_database.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_catalog.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_discover_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_disk_cache.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_feeds_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_graphql.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_media_detail.dart';
import 'package:mywatchlist/user/preferences/content_preferences.dart' show TimezonePref;
import 'package:mywatchlist/user/session_scoped_caches.dart';
import 'package:mywatchlist/widgets/Anilist/calendar/anilist_calendar_source.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../helpers/no_network.dart';

// Fakes only: AniList is answered in memory, the database is an in-memory SQLite one; nothing
// reaches AniList and no account is read or written.

http.Response _ok(Map<String, dynamic> data) => http.Response(jsonEncode({'data': data}), 200);

Map<String, dynamic> _media(int id, {String status = 'FINISHED'}) => {
      'id': id,
      'idMal': id,
      'type': 'ANIME',
      'format': 'TV',
      'status': status,
      'episodes': 12,
      'duration': 24,
      'genres': ['Drama'],
      'weightedScore': 80,
      'popularity': 10,
      'title': {'romaji': 'Title $id'},
      'coverImage': {'large': 'https://x/$id.jpg'},
    };

Map<String, dynamic> _entry(int id, {String status = 'CURRENT', int progress = 3, int updatedAt = 1700000000, String media = 'FINISHED'}) => {
      'id': 900 + id,
      'status': status,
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
      'media': _media(id, status: media),
    };

/// AniList answering the list reads: the whole list, or what changed ([changed]) with the
/// account's entry count ([count]). [sent] logs every query.
class _FakeAnilist {
  _FakeAnilist({required this.entries, this.changed = const [], int? count}) : count = count ?? entries.length;

  List<Map<String, dynamic>> entries;
  List<Map<String, dynamic>> changed;
  int count;
  final List<String> sent = [];

  int get fullReads => sent.where((q) => q.contains('MediaListCollection')).length;
  int get deltaReads => sent.where((q) => q.contains('UPDATED_TIME_DESC')).length;

  late final AnilistGraphql client = AnilistGraphql(sender: (body, {required auth}) async {
    final query = (jsonDecode(body) as Map)['query'] as String;
    sent.add(query);
    final stats = {
      'statistics': {
        'anime': {'count': count},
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
    if (query.contains('Media(id:')) {
      return _ok({
        'media': _media(1)..['description'] = 'A title',
        'threads': {'pageInfo': {'hasNextPage': false}, 'threads': []},
      });
    }
    if (query.contains('airingSchedules')) {
      return _ok({
        'w0p1': {
          'pageInfo': {'hasNextPage': false},
          'airingSchedules': [
            {'episode': 4, 'airingAt': 1798804800, 'media': _media(8, status: 'RELEASING')},
          ],
        },
      });
    }
    if (query.contains('GenreCollection')) {
      return _ok({'genres': ['Action'], 'tags': [], 'anime': [], 'manga': []});
    }
    return _ok({
      'p0': {'media': [_media(5)]},
    });
  });
}

void main() {
  setUpAll(() {
    forbidNetwork();
    sqfliteFfiInit();
  });

  late AppDatabase db;
  late DateTime now;
  late QueryCache cache;
  late AnilistDiskCache disk;

  setUp(() async {
    db = await AppDatabase.inMemoryForTest(databaseFactoryFfi);
    now = DateTime(2027, 1, 1, 12);
    cache = QueryCache(database: db, clock: () => now);
    disk = AnilistDiskCache(cache: cache, clock: () => now);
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

  Future<int> rows({AccountType? tracker}) async => (await db.raw.query('query_cache',
          where: tracker == null ? null : 'tracker = ?', whereArgs: tracker == null ? null : [tracker.name]))
      .length;

  group('user lists', () {
    test('a cold start within the minute shows the saved list and sends nothing', () async {
      final api = _FakeAnilist(entries: [_entry(1), _entry(2)]);
      final first = lists(api);
      await first.all('anime');
      await first.settled;
      expect(api.fullReads, 1);

      now = now.add(const Duration(seconds: 30));
      final restart = _FakeAnilist(entries: const []);
      final shown = await lists(restart).all('anime');
      expect([for (final e in shown) e.id], unorderedEquals([1, 2]));
      expect(restart.sent, isEmpty);
    });

    test('a later cold start shows the saved list at once, then asks only what changed', () async {
      final api = _FakeAnilist(entries: [_entry(1), _entry(2, media: 'RELEASING')]);
      final first = lists(api);
      await first.all('anime');
      await first.settled;

      now = now.add(const Duration(hours: 3));
      final restart = _FakeAnilist(
        entries: const [],
        changed: [_entry(1, progress: 7, updatedAt: 1700000500), _entry(2)],
        count: 2,
      );
      final service = lists(restart);
      final changed = Completer<void>();
      service.revision.addListener(() {
        if (!changed.isCompleted) changed.complete();
      });

      final shown = await service.all('anime');
      // The saved copy, without waiting for AniList.
      expect(shown.firstWhere((e) => e.id == 1).progress, 3);

      await changed.future;
      final fresh = await service.all('anime');
      expect(fresh.firstWhere((e) => e.id == 1).progress, 7);
      // One small request (the changes, the airing title's media, the count), no whole read.
      expect(restart.sent, hasLength(1));
      expect(restart.deltaReads, 1);
      expect(restart.fullReads, 0);
      expect(restart.sent.single, contains('id_in: [2]'));

      // The merged list is what the next start shows.
      await service.settled;
      final again = await lists(_FakeAnilist(entries: const [])).all('anime');
      expect(again.firstWhere((e) => e.id == 1).progress, 7);
    });

    test('an entry removed elsewhere (the count dropped) reads the whole list again', () async {
      final api = _FakeAnilist(entries: [_entry(1), _entry(2)]);
      final first = lists(api);
      await first.all('anime');
      await first.settled;

      now = now.add(const Duration(hours: 3));
      final restart = _FakeAnilist(entries: [_entry(1)], count: 1);
      final service = lists(restart);
      final changed = Completer<void>();
      service.revision.addListener(() {
        if (!changed.isCompleted) changed.complete();
      });
      await service.all('anime');
      await changed.future;
      expect(restart.deltaReads, 1);
      expect(restart.fullReads, 1);
      expect([for (final e in await service.all('anime')) e.id], [1]);
    });

    test('a pull to refresh reads the whole list and replaces the saved copy', () async {
      final api = _FakeAnilist(entries: [_entry(1)]);
      final service = lists(api);
      await service.all('anime');
      api.entries = [_entry(1), _entry(3)];
      await service.all('anime', force: true);
      expect(api.fullReads, 2);
      await service.settled;
      final restart = _FakeAnilist(entries: const []);
      expect([for (final e in await lists(restart).all('anime')) e.id], unorderedEquals([1, 3]));
      expect(restart.sent, isEmpty);
    });

    test('a write updates the saved copy', () async {
      final api = _FakeAnilist(entries: [_entry(1), _entry(2)]);
      final service = lists(api);
      final entries = await service.all('anime');
      final one = entries.firstWhere((e) => e.id == 1);
      service.put(one.copyWith(progress: 9));
      service.put(entries.firstWhere((e) => e.id == 2), removed: true);
      await service.settled;

      final restart = _FakeAnilist(entries: const []);
      final shown = await lists(restart).all('anime');
      expect([for (final e in shown) e.id], [1]);
      expect(shown.single.progress, 9);
      expect(restart.sent, isEmpty);
    });
  });

  group('answers on the device', () {
    test('a title page reopened after a restart within its max age sends nothing', () async {
      AnilistMediaDetailService detail(_FakeAnilist api) => AnilistMediaDetailService(
            client: api.client,
            signedIn: false,
            userScope: () => 'anon',
            adultScope: () => false,
            titleLang: () => 'romaji',
            clock: () => now,
            disk: disk,
          );
      final first = _FakeAnilist(entries: const []);
      final page = await detail(first).detail(1);
      expect(page?.id, 1);
      expect(first.sent, hasLength(1));
      await AnilistDiskCache.flush();

      now = now.add(const Duration(minutes: 20));
      final restart = _FakeAnilist(entries: const []);
      final service = detail(restart);
      final again = await service.detail(1);
      expect(again?.id, 1);
      expect(restart.sent, isEmpty);
      expect(service.requests, 0);

      // A pull to refresh asks AniList again.
      await service.detail(1, force: true);
      expect(restart.sent, hasLength(1));

      // Past the max age (30 minutes) the page is read again.
      now = now.add(const Duration(minutes: 31));
      final late = _FakeAnilist(entries: const []);
      await detail(late).detail(1);
      expect(late.sent, hasLength(1));
    });

    test('a home part is read back after a restart', () async {
      AnilistFeedsService feeds(_FakeAnilist api) {
        final discover = AnilistDiscoverService(
            client: api.client, signedIn: () => false, appAdult: () => false, titleLang: () => 'ro');
        return AnilistFeedsService(
          client: api.client,
          discover: discover,
          signedIn: () => false,
          titleLang: () => 'ro',
          adultHint: () => false,
          clock: () => now,
          disk: disk,
        );
      }

      String build(bool adult) => 'Page(perPage: 5) { media(type: ANIME) { id } }';
      final first = _FakeAnilist(entries: const []);
      final service = feeds(first);
      addTearDown(service.dispose);
      await service.homePart('trending', build);
      expect(first.sent, hasLength(1));
      await AnilistDiskCache.flush();

      now = now.add(const Duration(minutes: 10));
      final restart = _FakeAnilist(entries: const []);
      final again = feeds(restart);
      addTearDown(again.dispose);
      final feed = await again.homePart('trending', build);
      expect(feed.batch.data, isNotEmpty);
      expect(restart.sent, isEmpty);
    });
  });

  test('a calendar week is read back after a restart, and again after a pull to refresh', () async {
    AnilistCalendarSource source(_FakeAnilist api) => AnilistCalendarSource(
          client: api.client,
          discover: AnilistDiscoverService(
              client: api.client, signedIn: () => false, appAdult: () => false, titleLang: () => 'ro'),
          titleLang: () => 'ro',
          clock: () => now,
          disk: disk,
        );
    final week = [DateTime(2027, 1, 4)];
    final first = _FakeAnilist(entries: const []);
    final episodes = await source(first).weeks(week, mine: false, zone: TimezonePref.utc);
    expect(episodes.single.episode, 4);
    expect(first.sent, hasLength(1));
    await AnilistDiskCache.flush();

    now = now.add(const Duration(minutes: 5));
    final restart = _FakeAnilist(entries: const []);
    final again = source(restart);
    expect((await again.weeks(week, mine: false, zone: TimezonePref.utc)).single.media.id, 8);
    expect(restart.sent, isEmpty);

    now = now.add(const Duration(seconds: 1));
    again.clear();
    await again.weeks(week, mine: false, zone: TimezonePref.utc);
    expect(restart.sent, hasLength(1));
  });

  group('catalog', () {
    test('the SharedPreferences copy moves to the database once', () async {
      final saved = AnilistCatalogData(
        genres: const ['Action', 'Drama'],
        tags: const [],
        animeSources: const [],
        mangaSources: const [],
        fetchedAt: now.subtract(const Duration(hours: 2)),
      );
      SharedPreferences.setMockInitialValues({AnilistCatalog.legacyPrefsKey: jsonEncode(saved.toJson())});
      final api = _FakeAnilist(entries: const []);
      final catalog = AnilistCatalog(client: api.client, clock: () => now, disk: disk);
      final data = await catalog.load();
      expect(data.genres, ['Action', 'Drama']);
      expect(api.sent, isEmpty);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey(AnilistCatalog.legacyPrefsKey), isFalse);

      // The next start reads it from the database.
      final restart = _FakeAnilist(entries: const []);
      final again = await AnilistCatalog(client: restart.client, clock: () => now, disk: disk).load();
      expect(again.genres, ['Action', 'Drama']);
      expect(restart.sent, isEmpty);
    });
  });

  group('sign out', () {
    setUp(() => AppDatabase.setInstanceForTest(db));
    tearDown(() => AppDatabase.setInstanceForTest(null));

    Future<void> settle() async {
      for (var i = 0; i < 20; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    }

    Future<void> seed() async {
      await AnilistDiskCache.instance.write('list:me|anime', {'v': 1}, maxAge: const Duration(minutes: 1));
      await AnilistDiskCache.instance.write('detail:1|anon|0|romaji', {'media': {}}, maxAge: const Duration(minutes: 30));
      await QueryCache.instance.writeDiskRaw('mal:row', '{}', tracker: AccountType.myanimelist);
    }

    test('signing out of AniList deletes every AniList row, not the others', () async {
      await seed();
      expect(await rows(tracker: AccountType.anilist), 2);
      AnilistDiskCache.wipeAll();
      await settle();
      expect(await rows(tracker: AccountType.anilist), 0);
      expect(await rows(tracker: AccountType.myanimelist), 1);
    });

    test('switching the active tracker keeps the AniList rows (they are kept per account)', () async {
      await seed();
      // What the account bloc does when the user switches to another tracker.
      SessionScopedCaches.clearFor(AccountType.anilist, keepDisk: true);
      await settle();
      expect(await rows(tracker: AccountType.anilist), 2);
    });

    test('a read started before the sign out is not saved after it', () async {
      final api = _FakeAnilist(entries: [_entry(1)]);
      final gate = Completer<void>();
      final slow = AnilistGraphql(sender: (body, {required auth}) async {
        await gate.future;
        return _ok({
          'MediaListCollection': {
            'hasNextChunk': false,
            'lists': [
              {'entries': api.entries},
            ],
          },
        });
      });
      final service = AnilistListService(client: slow, owner: () => 'me', titleLang: () => 'ro');
      final read = service.all('anime');
      await settle();
      AnilistDiskCache.wipeAll();
      gate.complete();
      await read;
      await service.settled;
      await settle();
      expect(await rows(tracker: AccountType.anilist), 0);
    });
  });
}
