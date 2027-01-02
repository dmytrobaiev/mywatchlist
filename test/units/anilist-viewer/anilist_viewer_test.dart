import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/services/api/Anilist/anilist_discover_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_graphql.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_notifications_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_settings_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_social_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_viewer.dart';
import 'package:mywatchlist/user/session_scoped_caches.dart';

import '../../helpers/no_network.dart';

// Shape of AniList's `Viewer` (schema introspected anonymously); no account data.
const _viewer = {
  'id': 42,
  'name': 'Tester',
  'avatar': {'medium': 'https://x/a.png'},
  'unreadNotificationCount': 3,
  'options': {
    'titleLanguage': 'ENGLISH',
    'staffNameLanguage': 'NATIVE',
    'displayAdultContent': true,
    'airingNotifications': true,
    'timezone': '+01:00',
  },
  'mediaListOptions': {
    'scoreFormat': 'POINT_100',
    'rowOrder': 'score',
    'animeList': {'customLists': ['Rewatch'], 'sectionOrder': ['Watching']},
    'mangaList': {'customLists': <String>[]},
  },
};

class _Fake {
  final List<String> reads = [];
  final List<String> writes = [];

  /// Viewer reads only (the other requests are counted apart).
  int get viewerReads => reads.where((q) => q.contains('Viewer {')).length;

  late final AnilistGraphql client = AnilistGraphql(
    sender: (body, {required auth}) async {
      final query = (jsonDecode(body) as Map)['query'] as String;
      reads.add(query);
      return http.Response(jsonEncode({'data': {'Viewer': _viewer}}), 200);
    },
    mutationSender: (body, {required auth}) async {
      final query = (jsonDecode(body) as Map)['query'] as String;
      writes.add(query);
      return http.Response(jsonEncode({'data': {'UpdateUser': _viewer}}), 200);
    },
  );
}

void main() {
  setUpAll(forbidNetwork);

  late _Fake fake;
  late DateTime now;
  late AnilistViewer viewer;
  late AnilistViewer saved;

  setUp(() {
    fake = _Fake();
    now = DateTime(2027, 1, 1, 12);
    viewer = AnilistViewer(client: fake.client, clock: () => now, owner: () => 'Tester');
    saved = AnilistViewer.instance; // registers the session clear
    AnilistViewer.instance = viewer;
  });

  tearDown(() => AnilistViewer.instance = saved);

  AnilistDiscoverService discover() =>
      AnilistDiscoverService(client: fake.client, signedIn: () => true, appAdult: () => false, viewer: viewer);
  AnilistNotificationsService notifications() =>
      AnilistNotificationsService(client: fake.client, signedIn: true, viewer: viewer);
  AnilistSocialService social() => AnilistSocialService(client: fake.client, signedIn: true, viewer: viewer);

  test('a clear does not hand the read on the way to the next caller', () async {
    final first = viewer.get();
    viewer.clear();
    final second = viewer.get();
    expect(identical(first, second), isFalse);
    await Future.wait([first, second]);
    expect(fake.viewerReads, 2);
  });

  test('a cold start asking the bell, the adult option and the viewer id sends one Viewer read', () async {
    final results = await Future.wait<Object?>([
      notifications().unreadCount(),
      discover().adultAllowed(),
      social().viewerId(),
    ]);
    expect(results, [3, true, 42]);
    expect(fake.viewerReads, 1);
    expect(fake.reads.single, contains('unreadNotificationCount'));
    expect(fake.reads.single, contains('displayAdultContent'));
    expect(fake.reads.single, contains('mediaListOptions'));
  });

  test('a second ask within its max age sends nothing', () async {
    await discover().adultAllowed();
    now = now.add(const Duration(seconds: 30));
    expect(await notifications().unreadCount(), 3);
    expect(await discover().adultAllowed(), true);
    expect(await social().viewerId(), 42);
    final data = await viewer.get();
    expect(data.name, 'Tester');
    expect(data.titleLanguage, AnilistTitleLanguage.english);
    expect(data.listOptions(isAnime: true).customLists, ['Rewatch']);
    expect(fake.viewerReads, 1);
  });

  test('the unread count is read again after a minute, the options an hour', () async {
    await notifications().unreadCount();
    now = now.add(const Duration(seconds: 61));
    await discover().adultAllowed();
    expect(fake.viewerReads, 1);
    await notifications().unreadCount();
    expect(fake.viewerReads, 2);
    now = now.add(const Duration(hours: 1));
    await social().viewerId();
    expect(fake.viewerReads, 2);
    await discover().adultAllowed();
    expect(fake.viewerReads, 3);
  });

  test('the inbox read and the read mark update the kept count without a request', () async {
    await notifications().unreadCount();
    await notifications().markRead();
    expect(await notifications().unreadCount(), 0);
    expect(fake.viewerReads, 1);
  });

  test('sign-out clears it', () async {
    await discover().adultAllowed();
    SessionScopedCaches.clearFor(AccountType.anilist);
    expect(viewer.current(), isNull);
    await discover().adultAllowed();
    expect(fake.viewerReads, 2);
  });

  test('another account signed in does not reuse the kept viewer', () async {
    var owner = 'Tester';
    final v = AnilistViewer(client: fake.client, clock: () => now, owner: () => owner);
    await v.get();
    owner = 'Other';
    expect(v.current(), isNull);
    await v.get();
    expect(fake.viewerReads, 2);
  });

  test('a settings update invalidates it', () async {
    await discover().adultAllowed();
    final settings = AnilistSettingsService(client: fake.client, viewer: viewer);
    await settings.update(displayAdultContent: false);
    expect(fake.writes.single, contains('UpdateUser'));
    expect(viewer.current(), isNull);
    await discover().adultAllowed();
    expect(fake.viewerReads, 2);
  });

  test('a read answered after an invalidation is not kept', () async {
    final pending = viewer.get();
    viewer.invalidate();
    await pending;
    expect(viewer.current(), isNull);
  });
}
