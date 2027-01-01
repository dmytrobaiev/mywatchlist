import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mywatchlist/services/api/SimKl/simkl_cdn.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_detail_service.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_title_language.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_user.dart';

import 'fakes.dart';

Map<String, dynamic> _settings(String lang) => {
      'user': {'name': 'me'},
      'account': {'id': 1},
      'anime_title_language': lang,
    };

void main() {
  tearDown(() {
    SimklTitlePreference.reset();
    SimklTitlePreference.now = DateTime.now;
  });

  group('S2 D3 title language', () {
    test('a second caller waits for the running settings request', () async {
      final hold = Completer<void>();
      final server = FakeSimklServer((r) async {
        await hold.future;
        return _settings('romaji');
      });
      final user = SimklUser(client: server.client);
      final home = SimklTitlePreference.ensureLoaded(user: user);
      var detailDone = false;
      final detail = SimklTitlePreference.ensureLoaded(user: user).then((_) => detailDone = true);
      await Future<void>.delayed(Duration.zero);
      expect(detailDone, isFalse, reason: 'the detail waits instead of reading English');
      hold.complete();
      await Future.wait([home, detail]);
      expect(SimklTitlePreference.language, SimklTitleLanguage.romaji);
      expect(server.count('/users/settings'), 1);
    });

    test('after a failure, opens do not wait again for a while', () async {
      var now = DateTime(2027, 1, 1, 12);
      SimklTitlePreference.now = () => now;
      final server = FakeSimklServer((r) => null, status: (_) => 500);
      final user = SimklUser(client: server.client);
      await SimklTitlePreference.ensureLoaded(user: user);
      await SimklTitlePreference.ensureLoaded(user: user);
      expect(server.count('/users/settings'), 1);
      now = now.add(SimklTitlePreference.retryAfter);
      await SimklTitlePreference.ensureLoaded(user: user);
      expect(server.count('/users/settings'), 2);
    });

    test('the kept record is per language', () async {
      final server = FakeSimklServer((r) => {
            'title': 'Frieren',
            'title_romaji': 'Sousou no Frieren',
            'ids': {'simkl': 7},
          });
      final service = SimklDetailService(client: server.client);
      expect((await service.title(7)).title, 'Frieren');
      SimklTitlePreference.language = SimklTitleLanguage.romaji;
      expect(service.peek(SimklDetailService.titleKey(7)), isNull);
      expect((await service.title(7)).title, 'Sousou no Frieren');
      SimklTitlePreference.language = SimklTitleLanguage.english;
      expect((await service.title(7)).title, 'Frieren');
      expect(server.count('/anime/7'), 2);
    });
  });

  group('B11 CDN retitle', () {
    test('a kept answer is retitled once per language', () async {
      final body = jsonEncode([
        {
          'title': 'Frieren',
          'title_romaji': 'Sousou no Frieren',
          'ids': {'simkl_id': 7},
        },
      ]);
      final cdn = SimklCdn(
        get: (uri, headers) async => http.Response.bytes(utf8.encode(body), 200),
        clientId: () => 'cid',
        appVersion: () async => '1.0.0',
      );
      SimklTitlePreference.language = SimklTitleLanguage.romaji;
      final a = await cdn.trending(SimklTrendingWindow.week);
      final b = await cdn.trending(SimklTrendingWindow.week);
      expect(a.single.title, 'Sousou no Frieren');
      expect(identical(a, b), isTrue);
      SimklTitlePreference.language = SimklTitleLanguage.english;
      expect((await cdn.trending(SimklTrendingWindow.week)).single.title, 'Frieren');
    });
  });
}
