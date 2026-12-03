import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mwl_commons/mwl_commons.dart' show PreferredServers, Servers;
import 'package:mywatchlist/cache/bookmarks.dart';
import 'package:mywatchlist/cache/cachemanager.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/services/api/MAL/mal_api.dart';
import 'package:mywatchlist/services/api/MAL/scrapper/mal_scrapper.dart';
import 'package:mywatchlist/services/api/MAL/web/friends_updates_api.dart';
import 'package:mywatchlist/services/api/mwl_api.dart';
import 'package:mywatchlist/services/upload/image_upload.dart';
import 'package:mywatchlist/user/MAL/mal_home_page_preferences.dart';
import 'package:mywatchlist/user/accounts/provider/account_manager_singleton.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/user/list_cache/list_status_sync.dart';
import 'package:mywatchlist/user/private_notes/private_notes_store.dart';
import 'package:mywatchlist/user/requests/requests_bloc.dart';
import 'package:mywatchlist/user/session_scoped_caches.dart';
import 'package:mywatchlist/widgets/home/home_sections.dart'
    show HomeSectionCache;
import 'package:shared_preferences/shared_preferences.dart';

class _FailingNotesStore extends PrivateNotesStore {
  @override
  Future<int> import(Map<String, dynamic> data, {bool replace = false}) =>
      throw StateError('simulated disk full');
}

class _FakeDioAdapter implements HttpClientAdapter {
  _FakeDioAdapter(this.body);

  final String body;
  RequestOptions? lastOptions;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastOptions = options;
    if (requestStream != null) {
      await requestStream.drain<void>();
    }
    return ResponseBody.fromString(body, 200, headers: {
      Headers.contentTypeHeader: ['text/plain'],
    });
  }

  @override
  void close({bool force = false}) {}
}

String _malListPage(int id, String status) => jsonEncode({
      'data': [
        {
          'node': {'id': id, 'title': 'Title $id'},
          'list_status': {
            'status': status,
            'score': 8,
            'num_episodes_watched': 1,
            'num_chapters_read': 1,
          },
        },
      ],
      'paging': <String, dynamic>{},
    });

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    CacheManager.pref = null;
    Bookmarks.store = BookmarkStore();
    ListStatusCache.instance.resetForTest();
    HomeSectionCache.clear();
    SessionScopedCaches.resetForTest();
    AccountManagerSingleton().selectedAcc = AccountType.none;
    MalApi.clientId = 'test-mal-client-id';
    MalApi.httpClient = null;
    FriendsUpdatesApi.resetTesting();
  });

  tearDown(() {
    MalApi.httpClient = null;
    MalApi.resetClientIdForTest();
    FriendsUpdatesApi.resetTesting();
    HomeSectionCache.clear();
    SessionScopedCaches.resetForTest();
  });

  group('F-55: MalApi, MwlApi, MalScraper, FriendsUpdatesApi, ImageUploader',
      () {
    test('MalApi.searchAnimeResult encodes &, %, and # in query', () async {
      Uri? capturedUri;
      MalApi.httpClient = MockClient((request) async {
        capturedUri = request.url;
        return http.Response(jsonEncode({'data': [], 'paging': {}}), 200);
      });

      const query = 'Fate/Zero & 100% #1';
      await MalApi().searchAnimeResult(query);

      expect(capturedUri, isNotNull);
      expect(capturedUri!.fragment, isEmpty,
          reason: '# must be percent-encoded, not treated as a URL fragment');
      expect(capturedUri!.queryParameters['q'], query);
      expect(capturedUri!.query, contains('%26'));
      expect(capturedUri!.query, contains('%25'));
      expect(capturedUri!.query, contains('%23'));
    });

    test('MalApi.searchMangaResult encodes &, %, and # in query', () async {
      Uri? capturedUri;
      MalApi.httpClient = MockClient((request) async {
        capturedUri = request.url;
        return http.Response(jsonEncode({'data': [], 'paging': {}}), 200);
      });

      const query = 'Mob Psycho 100% & #2';
      await MalApi().searchMangaResult(query);

      expect(capturedUri, isNotNull);
      expect(capturedUri!.fragment, isEmpty);
      expect(capturedUri!.queryParameters['q'], query);
    });

    test(
        'MwlApi.selectPreferredServer normalizes trailing slash without mutating preferredServers',
        () {
      final unmodifiable = List<PreferredServers>.unmodifiable([
        PreferredServers(url: 'https://slow.example.com', load: 80),
        PreferredServers(url: 'https://fast.example.com', load: 10),
      ]);

      final loadConfig = Servers(
        preferredServers: unmodifiable,
        strategy: 'load',
      );
      expect(
        MwlApi.selectPreferredServer(loadConfig),
        'https://fast.example.com/',
      );
      expect(unmodifiable.first.url, 'https://slow.example.com');

      final randomConfig = Servers(
        preferredServers: unmodifiable,
        strategy: 'random',
      );
      final picked = MwlApi.selectPreferredServer(randomConfig);
      expect(picked.endsWith('/'), isTrue);
      expect(unmodifiable.first.url, 'https://slow.example.com');

      expect(
        MwlApi.buildEndpointUrl('https://api.example.com', '/news?page=1'),
        'https://api.example.com/news?page=1',
      );
      expect(
        MwlApi.buildEndpointUrl('https://api.example.com///', 'news?page=1'),
        'https://api.example.com/news?page=1',
      );
    });

    test('MalScraper URL-encodes usernames in history, friends, and clubs URLs',
        () {
      const tricky = 'a/b?c#d&e%f';
      expect(
        MalScraper.userHistoryUrl(tricky),
        endsWith('/a%2Fb%3Fc%23d%26e%25f'),
      );
      expect(
        MalScraper.userFriendsUrl(tricky),
        endsWith('/a%2Fb%3Fc%23d%26e%25f/friends'),
      );
      expect(
        MalScraper.userClubsUrl(tricky),
        endsWith('/a%2Fb%3Fc%23d%26e%25f/clubs'),
      );
    });

    test('FriendsUpdatesApi.fetchAll enforces requestTimeout and retries once',
        () async {
      FriendsUpdatesApi.requestTimeout = const Duration(milliseconds: 30);
      FriendsUpdatesApi.retryDelay = Duration.zero;
      FriendsUpdatesApi.parseInline = true;

      var attempts = 0;
      FriendsUpdatesApi.publicGet = (uri, headers) {
        attempts++;
        if (attempts == 1) {
          return Completer<http.Response>().future;
        }
        return Future.value(
          http.Response(
            '<html><head><title>Anime Statistics - MyAnimeList.net</title></head><body></body></html>',
            200,
          ),
        );
      };

      final result = await FriendsUpdatesApi().fetchAll('anime', 5114);
      expect(attempts, 2);
      expect(result.updates, isEmpty);
    });

    test('FreeimageUploader refuses unexpected HTTPS host', () async {
      final adapter = _FakeDioAdapter(
        '{"status_code":200,"image":{"url":"https://evil.example/a.jpg"}}',
      );
      final dio = Dio()..httpClientAdapter = adapter;
      final uploader = FreeimageUploader(dio: dio);
      final image = UploadImage(
        name: 'test.jpg',
        read: () async => Uint8List.fromList([1, 2, 3]),
        length: () => 3,
      );

      await expectLater(
        uploader.upload(image),
        throwsA(isA<ImageUploadFailed>()
            .having((e) => e.reason, 'reason', ImageUploadError.refused)),
      );
    });

    test(
        'UploadImage.file streams file via MultipartFile.fromFile and sets connectTimeout',
        () async {
      final dir = await Directory.systemTemp.createTemp('mwl_upload_test_');
      try {
        final file = File('${dir.path}/pic.jpg');
        await file.writeAsBytes([0xFF, 0xD8, 0xFF, 0xD9]);
        final adapter = _FakeDioAdapter(
          '{"status_code":200,"image":{"url":"https://iili.io/ok123.jpg"}}',
        );
        final dio = Dio()..httpClientAdapter = adapter;
        var readCalled = false;
        final streamed = UploadImage(
          name: 'pic.jpg',
          path: file.path,
          read: () async {
            readCalled = true;
            return Uint8List(0);
          },
        );
        final uri = await FreeimageUploader(dio: dio).upload(streamed);
        expect(uri.toString(), 'https://iili.io/ok123.jpg');
        expect(readCalled, isFalse,
            reason: 'file uploads must stream via MultipartFile.fromFile');
        expect(
          adapter.lastOptions?.connectTimeout,
          FreeimageUploader.connectTimeout,
        );
      } finally {
        await dir.delete(recursive: true);
      }
    });
  });

  group('F-30: BackupService clean-device rollback atomicity', () {
    test('BackupService.restore rolls back settings on a clean device',
        () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final bundle = BackupBundle(
        version: 1,
        settings: const {'font_family': 'Lato', 'show_bg': true},
        notes: const {
          'version': 1,
          'notes': {'mal:anime:1': 'great'},
        },
      );

      await expectLater(
        BackupService.restore(
          bundle,
          prefs: prefs,
          notesStore: _FailingNotesStore(),
        ),
        throwsA(isA<StateError>()),
      );

      expect(prefs.containsKey('font_family'), isFalse,
          reason: 'clean-device rollback must remove newly written settings');
      expect(prefs.containsKey('show_bg'), isFalse);
    });

    test('BackupService.restore replace with empty settings clears device keys',
        () async {
      SharedPreferences.setMockInitialValues({
        'font_family': 'Roboto',
        'show_bg': false,
      });
      final prefs = await SharedPreferences.getInstance();
      const emptySettingsBundle = BackupBundle(version: 1, settings: {});

      await BackupService.restore(
        emptySettingsBundle,
        sections: {BackupSection.settings},
        replace: true,
        prefs: prefs,
      );

      expect(prefs.containsKey('font_family'), isFalse);
      expect(prefs.containsKey('show_bg'), isFalse);
    });
  });

  group('F-56: CacheManager, ListStatusCache, ListStatusSync, RequestsBloc',
      () {
    test(
        'dataCachePrefixes covers mydublist, mal-user-picture, anilist_catalog_v1',
        () {
      expect(CacheManager.isDataCacheKey('mydublist - 5114'), isTrue);
      expect(CacheManager.isDataCacheKey('mal-user-picture - alice'), isTrue);
      expect(CacheManager.isDataCacheKey('anilist_catalog_v1'), isTrue);
    });

    test('getValueForServiceAutoExpire returns null on corrupt JSON', () async {
      SharedPreferences.setMockInitialValues({
        'homepage - broken': '{not valid json',
      });
      CacheManager.pref = null;
      final value = await CacheManager.instance
          .getValueForServiceAutoExpire('homepage', 'broken');
      expect(value, isNull);
    });

    test('setValueForServiceAutoExpireIn removes key even when pref is null',
        () async {
      SharedPreferences.setMockInitialValues({
        'homepage - stale': '{"time":9999999999999,"value":"old"}',
      });
      CacheManager.pref = null;
      await CacheManager.instance
          .setValueForServiceAutoExpireIn('homepage', 'stale', null);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('homepage - stale'), isFalse);
    });

    test('ListStatusCache.clear() cancels pending flush and drops watchers',
        () async {
      final cache = ListStatusCache(
        saveDelay: const Duration(milliseconds: 50),
      );
      await cache.ensureLoaded();
      cache.put(42, const CachedListStatus(status: 'watching', score: 9));

      // Unused watcher (no listener attached)
      final unused = cache.watch(42);
      // Active watcher whose listener later detaches
      final active = cache.watch(99);
      void listener() {}
      active.addListener(listener);
      expect(cache.watcherCount, 2);

      // Clear before the delayed flush timer fires.
      await cache.clear(tracker: AccountType.myanimelist);
      expect(unused.value, isNull);
      expect(active.value, isNull);
      expect(cache.watcherCount, 1,
          reason: 'unused watcher is dropped on clear()');

      // Detaching the last listener evicts the remaining watcher automatically.
      active.removeListener(listener);
      expect(cache.watcherCount, 0);

      await Future<void>.delayed(const Duration(milliseconds: 100));
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString('list_status_cache_v1:myanimelist:anime'),
        isNull,
        reason: 'cancelled timer must not write cleared bucket back to disk',
      );
      cache.dispose();
    });

    test('RequestsBloc.rowCacheKey differs by user and nsfw', () {
      final aliceSfw = RequestsBloc.rowCacheKey(
        SectionType.suggested,
        15,
        owner: 'alice',
        nsfw: false,
      );
      final bobSfw = RequestsBloc.rowCacheKey(
        SectionType.suggested,
        15,
        owner: 'bob',
        nsfw: false,
      );
      final aliceNsfw = RequestsBloc.rowCacheKey(
        SectionType.suggested,
        15,
        owner: 'alice',
        nsfw: true,
      );
      final guestSfw = RequestsBloc.rowCacheKey(
        SectionType.suggested,
        15,
        owner: '',
        nsfw: false,
      );

      expect(aliceSfw, isNot(bobSfw));
      expect(aliceSfw, isNot(aliceNsfw));
      expect(aliceSfw, isNot(guestSfw));
      expect(bobSfw, isNot(aliceNsfw));
    });

    test('ListStatusSync does not skip sync when owner is null', () async {
      var calls = 0;
      final now = DateTime(2026, 11, 20, 8);
      final sync = ListStatusSync(
        signedIn: () => true,
        owner: () => null,
        clock: () => now,
        get: (url) async {
          calls++;
          return _malListPage(1, 'watching');
        },
      );

      await sync.syncIfDue();
      final first = calls;
      expect(first, greaterThan(0));

      // With unknown owner (null), cooldown must not treat null == null as sameOwner.
      await sync.syncIfDue();
      expect(calls, greaterThan(first));
    });
  });

  group('F-22c: SessionScopedCaches clears MAL caches & ListStatusSync cooldown',
      () {
    test(
        'SessionScopedCaches.clearFor(AccountType.myanimelist) resets ListStatusSync cooldown and clears mal: HomeSectionCache',
        () async {
      var calls = 0;
      final now = DateTime(2026, 11, 20, 8);
      final sync = ListStatusSync(
        signedIn: () => true,
        owner: () => 'alice',
        clock: () => now,
        get: (url) async {
          calls++;
          return _malListPage(1, 'watching');
        },
      );

      HomeSectionCache.put('mal:season:fall:2026', ['item']);
      HomeSectionCache.put('kitsu:trending', ['keep']);

      await sync.syncIfDue();
      final afterFirst = calls;
      expect(afterFirst, greaterThan(0));

      // Within cooldown: no network requests.
      await sync.syncIfDue();
      expect(calls, afterFirst);

      // Clearing another tracker leaves MAL cooldown and cache intact.
      SessionScopedCaches.clearFor(AccountType.anilist);
      await sync.syncIfDue();
      expect(calls, afterFirst);
      expect(
        HomeSectionCache.fresh<List>(
            'mal:season:fall:2026', const Duration(hours: 1)),
        isNotNull,
      );

      // Sign-out / switch clears MAL session caches and resets cooldown.
      SessionScopedCaches.clearFor(AccountType.myanimelist);

      expect(
        HomeSectionCache.fresh<List>(
            'mal:season:fall:2026', const Duration(hours: 1)),
        isNull,
      );
      expect(
        HomeSectionCache.fresh<List>(
            'kitsu:trending', const Duration(hours: 1)),
        isNotNull,
      );

      // Immediately due again without waiting 12h.
      await sync.syncIfDue();
      expect(calls, greaterThan(afterFirst));
    });
  });
}
